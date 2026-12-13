# 02 — Collections review, Firestore rules, Storage rules, rules tests

## 1. Collection review against DATABASE_SCHEMA.md

### 1.1 Phase 1 collections and their access

`S` = server only (Admin SDK in Functions bypasses rules). The client column is what **rules** allow.

| Path | Phase | Client read | Client write | Notes for rules |
|---|---|---|---|---|
| `users/{uid}` | 1 | Own doc only | **None.** Server-written via `completeOnboarding` and `updateProfile` (P11-D6 approved, [ADR 0003](../adr/0003-server-written-profiles-and-avatars.md)) | `avatarUrl` is reserved and never set in the MVP (P11-D7) |
| `groups/{g}` | 1 | `get` if member; `list` only with `where memberUids array-contains uid` | None | `allow list` checks `request.auth.uid in resource.data.memberUids` and that the caller is not an anonymous (guest) user; `get` checks `memberRoles[uid]`. `memberUids` holds OWNER, ADMIN and MEMBER uids only, never guests ([ADR 0007](../adr/0007-memberuids-excludes-guests.md)); the server keeps it equal to those `memberRoles` entries (invariant) |
| `groups/{g}/members/{m}` | 1 | Member | None | |
| `groups/{g}/expenses/{e}` | 1 | Member | None | |
| `…/expenses/{e}/revisions/{n}` | 1 | Member | None | |
| `groups/{g}/ledger_entries/{id}` | 1 | Member | None | Readable per SECURITY §4.1 |
| `groups/{g}/balances/current` | 1 | Member | None | |
| `groups/{g}/settlements/{s}` (+ `events`) | 1 | Member | None | |
| `groups/{g}/activity_logs/{l}` | 1 | Member | None | |
| `invitations/{hash}` (+ `redemptions`) | 1 | **None** | None | Preview only via callable |
| `idempotency_keys/*`, `processed_events/*`, `rate_limits/*` | 1 | None | None | |
| `config/auth` | 1 | **Anyone** (incl. unauthenticated; App Check still applies) | None | |
| `config/app`, `config/flags` | 1 | Signed-in | None | |
| Everything else (tasks, polls, bookings, documents, notifications, devices, subscriptions, admin_audit_logs) | 2+ | None | None | Stays denied until its phase adds rules + tests |

"Member" = `memberRoles[uid] in ['OWNER','ADMIN','MEMBER']`. `GUEST` roles do not exist until Phase 2. The `isActiveGuest()` helper is written then, with its expiry tests (SECURITY §4.3).

**Onboarding gate in rules.** SECURITY §2 says rules deny group access to `ONBOARDING` users. A user only becomes a member through callables, which already require status `ACTIVE`, so membership implies onboarding is complete. Reading `users/{uid}.status` in every rule would add a billed document read to every evaluation. Proposal: rely on membership, and state this reasoning in SECURITY §2 (doc update with P11-D6).

### 1.2 Gaps in the schema

| # | Gap | Proposal |
|---|---|---|
| G-4 | Nothing says who creates `users/{uid}`, or how profile changes reach `members/*` (`displayName`, `avatarUrl`, `upiId`). SECURITY T15 requires "UPI ID changed" activity entries and a 48 h warning; a direct client write cannot produce them atomically | **P11-D6:** profile is server-written. `completeOnboarding` creates `users/{uid}`. A new `updateProfile` callable validates the input, updates the user doc and fans out to member docs (batched; ≤ groups per user), and logs UPI ID changes. Rules: `users/{uid}` read-own, write none. This changes ARCHITECTURE §9 ("profile: direct writes") and needs an ADR |
| G-5a | The rate-limit counters (API_DESIGN §10) have no collection | `rate_limits` with `{ count: int, windowStart: timestamp, expiresAt: timestamp }`, server-only, TTL on `expiresAt` (P11-D12 approved; DATABASE_SCHEMA §2.20). The document id `{scope}_{subjectId}_{windowStart}` is still an **open proposal** (06 OP-1) |
| G-5b | `processed_events/{eventId}` has no fields | `{ eventType: string, processedAt: timestamp, expiresAt: timestamp }` (TTL 7 days, longer than the trigger retry window) |
| — | `users/{uid}.status` absent before onboarding | Absence of the document = `ONBOARDING`. Orphan accounts in both directions are handled by the two jobs defined in 03 §2.5: `cleanupStaleOnboarding` (Auth user, no profile, > 7 days) and `sweepOrphanProfiles` (profile, no Auth user) |
| — | Index list in DATABASE_SCHEMA §4 | Transcribe into `firebase/firestore.indexes.json` (`indexes` + `fieldOverrides` for the exemptions). Phase 2 indexes (tasks, polls) are added in Phase 2, not now |

## 2. Firestore rules plan (deny by default)

### 2.1 Structure

```
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    // helpers: isSignedIn(), uid(), isNonAnonymous(), groupData(g), roleIn(g), isMember(g), isGroupAdmin(g)
    match /{document=**} { allow read, write: if false; }   // explicit deny-all base

    match /config/auth            { allow get: if true; }
    match /config/{doc}           { allow get: if isSignedIn() && doc in ['app', 'flags']; }
    match /users/{userId}         { allow get: if isSignedIn() && uid() == userId; }
    match /groups/{g} {
      allow get:  if isMember(g);
      allow list: if isSignedIn() && isNonAnonymous() && uid() in resource.data.memberUids;

      // One explicit match per Phase 1 subcollection. No recursive wildcard.
      match /members/{memberId}            { allow read: if isMember(g); }
      match /expenses/{expenseId} {
        allow read: if isMember(g);
        match /revisions/{revisionNo}      { allow read: if isMember(g); }
      }
      match /ledger_entries/{entryId}      { allow read: if isMember(g); }
      match /balances/{balanceId}          { allow get:  if isMember(g) && balanceId == 'current'; }
      match /settlements/{settlementId} {
        allow read: if isMember(g);
        match /events/{eventId}            { allow read: if isMember(g); }
      }
      match /activity_logs/{logId}         { allow read: if isMember(g); }
    }
  }
}
```

Rules:
- **No `write` anywhere in Phase 1** (P11-D6 approved). All writes go through callables.
- **No recursive wildcard under `groups/{g}`.** Each subcollection has its own `match` block. Any other path, such as a future `tasks` collection or a mistyped name, falls through to the deny-all base. A new subcollection becomes readable only when its phase adds an explicit `match` and the tests for it.
- `read` (= `get` + `list`) is used only where members legitimately list the collection. `balances` allows `get` on the single `current` document only.
- No collection-group rules and no collection-group queries. Every client query is scoped to one `groups/{g}` path.
- `isMember(g)` uses one `get()` of `groups/{g}`. That counts as a billed document read per evaluation, cached per request (05 §2).

### 2.2 Rules tests (`firebase/tests/firestore/`)

Tool: `@firebase/rules-unit-testing` against the Firestore emulator, project `demo-groupmate`. Seed data is written with `withSecurityRulesDisabled`.

| Personas | unauthenticated · signed-in non-member · `ONBOARDING` user (no profile) · MEMBER · ADMIN · OWNER · removed member (uid no longer in `memberRoles`) · member of *another* group |
|---|---|

| Per collection, assert | |
|---|---|
| `get` | allowed for exactly the intended personas, denied for all others |
| `list` | `groups` query with `array-contains uid` allowed; the same query without the filter, or with another uid, denied |
| `create`/`update`/`delete` | denied for **every** persona on every Phase 1 path, including the owner. This proves "clients never write financial documents" |
| `users/{uid}` | own-doc `get` allowed; another user's doc denied; `create`/`update`/`delete` of the own doc denied (P11-D6) |
| Unknown paths | a random top-level path is denied; for a MEMBER, an unlisted subcollection under their own group (e.g. `groups/{g}/tasks/t1`, `groups/{g}/members/m1/private/x`) is denied for both `get` and `list` |
| `balances` | MEMBER `get` of `balances/current` allowed; `get` of any other id and `list` of `balances` denied |
| Nested history | `revisions` and settlement `events` readable by MEMBER, denied to a non-member and to a member of another group |
| `config/auth` | readable unauthenticated; not writable |

Coverage target: every `match` block has at least one allow test and one deny test (CLAUDE.md). CI fails if a rules file changes without a test file change (simple path check).

## 3. Storage rules plan

Phase 1 needs **no Storage access at all**: the MVP shows initials instead of uploaded avatars (P11-D7 approved with modification, [ADR 0003](../adr/0003-server-written-profiles-and-avatars.md)). Uploaded profile photos and receipts are Phase 2.

| Path | Phase | Rule |
|---|---|---|
| everything | 1 | `allow read, write: if false;` base |
| `users/{uid}/avatar/{file}` | 2 | Phase 1: covered by the deny-all base. Phase 2: uploads go through the same server-side re-encoding pipeline as receipts (SECURITY §5); only the server-written sanitised copy is readable. Rules are designed and tested with that pipeline |
| `groups/{g}/documents/{d}/{file}` | 2 | SECURITY §5 as written (cross-service `firestore.get`, sanitisation trigger) |

**Gap G-6, avatars — resolved.** Selfies carry EXIF/GPS, and SECURITY §5 only designed sanitisation for receipts. The owner approved option (a) with a modification: no uploaded avatars in the MVP (initials only), `avatarUrl` kept in the schema as optional and reserved, and uploaded photos deferred to Phase 2 behind the re-encoding pipeline.

Cross-service rules (`firestore.get` in Storage rules) need an IAM grant to the Storage service agent. The CLI asks for it on first deploy; this is a manual approval step (Phase 2).

Storage tests (`firebase/tests/storage/`): deny-all for every persona in Phase 1, including an upload to the user's own `users/{uid}/avatar/` path. Avatar size, type and owner tests arrive with the Phase 2 pipeline.
