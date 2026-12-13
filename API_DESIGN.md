# GROUPMATE+ — API Design (Cloud Functions)

| Field | Value |
|---|---|
| Status | Draft v0.3 (amended by ADRs 0003 and 0005) |
| Last updated | 2026-12-13 |
| Related | [ARCHITECTURE.md](ARCHITECTURE.md), [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md), [SECURITY.md](SECURITY.md) |

---

## 1. Overview

- **Style:** Firebase **Callable** functions (HTTPS, 2nd gen) for every client-initiated mutation. Callables carry the Firebase ID token and App Check token automatically and map errors to typed codes on all SDKs.
- **Region:** `asia-south1`.
- **Runtime:** Node.js LTS: Node 24 if Cloud Functions supports it when the functions skeleton is built, otherwise Node 22 with a dated upgrade task before its end of life (P11-D13). TypeScript strict mode.
- **Validation:** `zod` schemas, one per callable, in `functions/src/modules/<module>/schema.ts`.
- **Naming:** `verbNoun` in camelCase (`createExpense`). Callables are versioned by adding a new name (`createExpenseV2`) only if a breaking change is unavoidable; additive optional fields are non-breaking.
- **No REST/HTTP endpoints** in MVP except webhooks in later phases (store notifications), which verify provider signatures.

## 2. Common request contract

Every mutating callable accepts:

```ts
{
  requestId: string;   // UUID v4, generated once by the client per user intent, reused on retries
  groupId?: string;    // for group-scoped operations
  // ...operation-specific fields
}
```

Every successful response:

```ts
{
  ok: true;
  data: { ... };       // operation-specific
  replayed: boolean;   // true when served from the idempotency record
}
```

Money in requests and responses is **always** `{ amountMinor: number (integer), currency: "INR" }`-style fields; never decimals.

## 3. Authentication requirements

| Requirement | Applies to |
|---|---|
| Signed-in Firebase user (`request.auth` present) | All callables |
| Non-anonymous user | All except `getInvitationPreview`, `redeemInvitation` (guest), and guest-permitted operations |
| Valid App Check token | All callables (`enforceAppCheck: true`). App Check is not enforced on the Firebase Auth API itself on standard Auth (decision D-03) |
| App Check replay protection | `createInvitation`, `redeemInvitation`, `requestAccountDeletion` |
| Group role check (inside transaction) | All group-scoped callables, per matrix in [SECURITY.md](SECURITY.md) §3.1 |
| `platformRole` claim + recent auth (`auth_time` < 15 min) | Admin callables (Phase 4) |
| Account status `ACTIVE` (onboarding completed: 18+ declaration, terms) | All callables except `completeOnboarding`, `getInvitationPreview`, `requestAccountDeletion` |

## 4. Handler pipeline

```
1. requireAuth(request)                → UNAUTHENTICATED
2. App Check (framework-enforced)      → UNAUTHENTICATED
3. schema.parse(request.data)          → INVALID_ARGUMENT  (details.fieldErrors)
4. rate limit (per uid / per op)       → RESOURCE_EXHAUSTED
5. db.runTransaction:
   a. read idempotency_keys/{uid}_{requestId}
        exists & same requestHash      → return stored result, replayed: true
        exists & different hash        → FAILED_PRECONDITION IDEMPOTENCY_KEY_REUSED
   b. read group (status ACTIVE, role) and balances/current (reconciliationStatus OK, lastSeq, lastEntryHash)
   c. read affected entities (+ expectedVersion check; for edits/voids, read the current ledger entry's stored effect)
   d. on create: allocationSeq = balances.lastAllocationSeq + 1 (edits reuse the stored value);
      compute via ledger/ (pure, allocate_v1)
   e. assert invariants (Σ payers|receivers = Σ allocations = amount; entry lines Σ = 0; refund caps;
      every resulting netMinor is a safe integer)
   f. transaction.create(ledger_entries/{deterministic id}) with seq = lastSeq + 1 and chained hash
      (fails if the id exists → the same effect can never be applied twice)
   g. write entity, revision/event, balances/current (netMinor, lastSeq, lastEntryHash, lastAllocationSeq),
      activity_log, idempotency record
   h. never write the group document here (lastActivityAt is updated by a throttled trigger)
6. return result
```

Side effects that must not be retried with the transaction (push notifications, booking aggregates, `lastActivityAt`) run in Firestore triggers on the written documents, never inside the transaction. Event triggers are delivered **at least once**, so every handler is idempotent: it records `processed_events/{eventId}` (TTL) or writes deterministic document ids, and aggregates are recomputed from source documents, never incremented.

## 5. Error handling

Errors use `HttpsError(code, message, details)`. `message` is safe to display generically; `details.reason` is a stable machine-readable code for client logic and localisation.

| HTTPS code | `details.reason` | Meaning |
|---|---|---|
| `unauthenticated` | `AUTH_REQUIRED` | No/invalid ID token or App Check token |
| `permission-denied` | `NOT_A_MEMBER`, `ROLE_FORBIDDEN`, `GUEST_FORBIDDEN`, `NOT_RECEIVER`, `ONBOARDING_REQUIRED`, `NOT_ELIGIBLE` | Authorisation failure |
| `invalid-argument` | `VALIDATION_FAILED` (+ `fieldErrors`), `SPLIT_SUM_MISMATCH`, `PAYER_SUM_MISMATCH`, `PERCENT_SUM_INVALID`, `AMOUNT_OUT_OF_RANGE`, `UNKNOWN_MEMBER`, `CURRENCY_NOT_ALLOWED`, `REFUND_CURRENCY_MISMATCH`, `REFUND_EXCEEDS_ORIGINAL`, `FX_RATE_INVALID` | Bad input |
| `not-found` | `GROUP_NOT_FOUND`, `EXPENSE_NOT_FOUND`, `SETTLEMENT_NOT_FOUND`, `INVITATION_INVALID` | Missing entity (`INVITATION_INVALID` also covers expired/revoked — no enumeration) |
| `failed-precondition` | `VERSION_CONFLICT`, `GROUP_ARCHIVED`, `GROUP_LEDGER_FROZEN`, `INVALID_STATE_TRANSITION`, `MEMBER_HAS_BALANCE`, `BASE_CURRENCY_LOCKED`, `IDEMPOTENCY_KEY_REUSED`, `GROUP_FULL`, `HAS_ACTIVE_REFUNDS`, `ORIGINAL_NOT_ACTIVE` | Valid input, wrong state |
| `resource-exhausted` | `RATE_LIMITED` | Too many requests |
| `internal` | `INTERNAL` | Unexpected; logged with `requestId`, no internals leaked |

Example error:

```json
{
  "error": {
    "status": "INVALID_ARGUMENT",
    "message": "The split does not add up to the expense amount.",
    "details": {
      "reason": "SPLIT_SUM_MISMATCH",
      "expectedMinor": 100000,
      "actualMinor": 99900
    }
  }
}
```

Client rules: retry only `unavailable`, `deadline-exceeded`, `aborted`, `resource-exhausted` and `internal` (jittered exponential backoff, **same** `requestId`); never auto-retry `invalid-argument`, `permission-denied`, `failed-precondition`. Exception: `GROUP_LEDGER_FROZEN` keeps the command queued until the group is unfrozen. The full handling of failures and corrections is in [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3.9.

Error reason codes are defined once in `contracts/error-codes.json` and consumed by functions, the Flutter app and both web apps.

## 6. Idempotency for financial operations

- **Mandatory** `requestId` on every mutating callable; financial callables reject requests without it.
- Key = `idempotency_keys/{uid}_{requestId}` (scoped per user so one user cannot collide with or probe another's keys).
- `requestHash` = SHA-256 of the RFC 8785 (JSON Canonicalization Scheme) form of the **validated** input excluding `requestId`.
- Concurrency check: two simultaneous requests with the same key both read "missing"; one commits, the other's transaction conflicts on the key document, retries, finds the record and replays. No duplicate is possible.
- The mobile outbox is partitioned **per uid**: commands queued by one account are never sent while another account is signed in; they are shown again to the same account on next sign-in.
- A command that failed permanently and is then edited by the user is sent with a **new** `requestId` (no idempotency record exists for the failed attempt, and reusing the key for different content would be ambiguous).
- The ledger journal's deterministic entry ids (`EXP_{id}_v{n}`, `STL_{id}_CONFIRMED`) are a second, independent guard: even a bug that bypassed the idempotency record could not apply the same effect twice.
- The idempotency record is written **in the same transaction** as the financial change, so either both exist or neither does.
- Same key + same hash → stored response, `replayed: true`. Same key + different hash → `IDEMPOTENCY_KEY_REUSED`.
- TTL 30 days. The mobile outbox discards commands older than 7 days (user is asked to re-submit), so a replay is always within the TTL window.
- Optimistic concurrency (`expectedVersion`) is separate from idempotency: idempotency prevents duplicates; versions prevent lost updates.

## 7. Callable catalogue

### 7.1 Groups and members (Phase 1)

| Callable | Role | Purpose |
|---|---|---|
| `createGroup` | any user | Create group; caller becomes OWNER and first member |
| `updateGroup` | OWNER/ADMIN | Name, description, type, settings; `baseCurrency` only before first expense |
| `archiveGroup` | OWNER | Read-only afterwards |
| `addPlaceholderMember` | OWNER/ADMIN | Add a named member without an account |
| `removeMember` | OWNER/ADMIN | Fails with `MEMBER_HAS_BALANCE` unless balance is zero; otherwise status `REMOVED` |
| `leaveGroup` | self | Same balance rule |
| `changeMemberRole` | OWNER (ADMIN for ADMIN↔MEMBER) | |
| `transferOwnership` | OWNER | |
| `mergeMembers` | OWNER/ADMIN | Merge a duplicate slot into another member: ledger entry `MRG_{sourceMemberId}` moves the source's net balance (zero-sum); source becomes `MERGED`. Also performed automatically when an existing member redeems a `CLAIM` link |

### 7.2 Invitations

| Callable | Role | Phase |
|---|---|---|
| `createInvitation` | OWNER/ADMIN | 1 (`MEMBER`, `CLAIM`), 2 (`GUEST`) |
| `listInvitations` | OWNER/ADMIN | 1 |
| `revokeInvitation` | OWNER/ADMIN | 1 |
| `getInvitationPreview` | signed-in (incl. anonymous) | 1 — returns group name, inviter display name, member count; nothing else |
| `redeemInvitation` | signed-in (anonymous allowed for `GUEST`) | 1 |

### 7.3 Expenses (Phase 1)

| Callable | Role | Purpose |
|---|---|---|
| `createExpense` | member (guest if permitted) | Create `EXPENSE` or `REFUND` |
| `updateExpense` | creator or OWNER/ADMIN | New version + revision; requires `expectedVersion` |
| `voidExpense` | creator or OWNER/ADMIN | Status `VOIDED`, reverses balance effect; requires `reason` |
| `previewSplit` | member | Optional: server-computed allocation without writing (used by web, and by mobile to double-check edge cases) |

### 7.4 Settlements (Phase 1)

| Callable | Role | Transition |
|---|---|---|
| `recordSettlement` | payer member (or admin recording for a placeholder payer) | → `PENDING_CONFIRMATION` |
| `confirmSettlement` | receiver (or admin on behalf of placeholder receiver, if allowed) | `PENDING_CONFIRMATION` → `CONFIRMED` (applies balance) |
| `rejectSettlement` | receiver | `PENDING_CONFIRMATION` → `REJECTED` |
| `cancelSettlement` | recorder | `PENDING_CONFIRMATION` → `CANCELLED` |
| `reverseSettlement` | receiver or OWNER/ADMIN | `CONFIRMED` → `REVERSED` (applies opposite delta); requires `reason` |
| `getSettlementPlan` | member/guest | Simplified transfers from current balances (read-only) |

### 7.5 Account

| Callable | Phase |
|---|---|
| `completeOnboarding` | 1 — `{ requestId, ageConfirmedAdult: true, termsVersion, privacyPolicyVersion }`. Creates `users/{uid}` (ADR 0003) and sets status `ACTIVE`. `ageConfirmedAdult: false` → account deleted, `NOT_ELIGIBLE`. A phone-verified number from a country not in `config/auth.phoneOtpCountries` → account deleted, `NOT_ELIGIBLE`. Versions must match `config/auth` |
| `updateProfile` | 1 — `{ requestId, displayName?, locale?, defaultCurrency?, upiId?, shareUpiIdWithGroups? }` (at least one field). The only write path for `users/{uid}` after onboarding ([ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)). In one transaction: updates the profile, updates `displayName` and the opted-in `upiId` on the user's member documents, and writes `UPI_ID_CHANGED` to the activity log of each group the UPI ID is shared with. No avatar field in the MVP. Requires connectivity (not queued offline) |
| `requestAccountDeletion` | 1 |
| `exportMyData` | 2 |

### 7.6 Later phases

`generateGroupReport` (2), `createPollResults` for anonymous polls (later), `parseReceipt` / `parseExpenseText` / `summarizeGroup` (3, suggestions only — never write financial data), `admin*` callables (4), store webhooks `onPlayNotification` / `onAppStoreNotification` (5).

### 7.7 Triggers and scheduled jobs

| Function | Type | Purpose | Phase |
|---|---|---|---|
| `reconcileBalances` | scheduled (incremental every 15 min for groups with `lastSeq > reconciledSeq` and ≥ 10 min quiet; full sweep weekly) | Journal and source integrity checks ([DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3.8) | 1 |
| `onLedgerEntryCreated` | Firestore trigger | Update `groups.lastActivityAt` at most once per 60 s (idempotent) | 1 |
| `expireInvitations` | scheduled (hourly) | Mark expired invitations; remove expired guest uids from group maps; revoke and delete their anonymous users (housekeeping only — rules already deny expired guests) | 1 |
| `cleanupStaleOnboarding` | scheduled (daily, bounded page per run) | Delete Auth users with no `users/{uid}` profile created more than 7 days ago (stale `ONBOARDING`). Never touches users with a profile or anonymous guests. Logs counts only ([ADR 0005](docs/adr/0005-account-deletion-and-cleanup-jobs.md)) | 1 |
| `sweepOrphanProfiles` | scheduled (daily, bounded page per run) | Profiles whose Auth user no longer exists (e.g. deleted in the console): run the same pseudonymisation as `requestAccountDeletion`. Logs counts only (ADR 0005) | 1 |
| `onSettlementWritten` | Firestore trigger | Notify receiver/payer | 2 |
| `onExpenseWritten` | Firestore trigger | Notify participants; update booking aggregates | 2 |
| `onDocumentUploaded` | Storage trigger | Magic-byte check, mark verified | 2 |

## 8. Request and response examples

### 8.1 `createExpense` — equal split

Request:

```json
{
  "requestId": "4f1c2b9e-1d3a-4c55-9a51-2f0e6c0a7d11",
  "groupId": "g_7Hk2",
  "kind": "EXPENSE",
  "title": "Dinner at beach shack",
  "category": "FOOD",
  "occurredOn": "2026-12-05",
  "currency": "INR",
  "amountMinor": 100000,
  "payers": [ { "memberId": "m_a", "amountMinor": 100000 } ],
  "split": {
    "type": "EQUAL",
    "entries": [ { "memberId": "m_a", "value": 1 }, { "memberId": "m_b", "value": 1 }, { "memberId": "m_c", "value": 1 } ]
  },
  "notes": null
}
```

Response:

```json
{
  "ok": true,
  "replayed": false,
  "data": {
    "expenseId": "e_91",
    "version": 1,
    "baseAmountMinor": 100000,
    "allocations": [
      { "memberId": "m_a", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 },
      { "memberId": "m_b", "shareMinor": 33334, "baseShareMinor": 33334, "roundingAdjustmentMinor": 1 },
      { "memberId": "m_c", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 }
    ],
    "algorithmVersion": 1,
    "allocationSeq": 1,
    "ledgerEntry": { "id": "EXP_e_91_v1", "seq": 1,
                     "lines": { "m_a": 66667, "m_b": -33334, "m_c": -33333 } }
  }
}
```

The server assigns `allocationSeq` (here 1, the group's first expense) inside the transaction; with three equal remainders the rotation gives the leftover paisa to `m_b` ([DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3.2). A client preview computed offline may have picked a different member; the server result replaces it.

### 8.2 `createExpense` — percentage split, two payers

```json
{
  "requestId": "0b7a...", "groupId": "g_7Hk2", "kind": "EXPENSE",
  "title": "Villa booking", "category": "STAY", "occurredOn": "2026-12-02",
  "currency": "INR", "amountMinor": 4500000,
  "payers": [ { "memberId": "m_a", "amountMinor": 3000000 }, { "memberId": "m_b", "amountMinor": 1500000 } ],
  "split": { "type": "PERCENTAGE", "entries": [
    { "memberId": "m_a", "value": 4000 }, { "memberId": "m_b", "value": 3000 }, { "memberId": "m_c", "value": 3000 } ] }
}
```

### 8.3 `createExpense` — refund

```json
{
  "requestId": "9c2d...", "groupId": "g_7Hk2", "kind": "REFUND",
  "refundOf": { "type": "EXPENSE", "id": "e_91", "expectedVersion": 1 },
  "title": "Overcharge refund", "category": "FOOD",
  "occurredOn": "2026-12-06", "currency": "INR", "amountMinor": 30000,
  "receivers": [ { "memberId": "m_a", "amountMinor": 30000 } ],
  "allocationMode": "PROPORTIONAL_TO_ORIGINAL"
}
```

Refunds are never negative expenses: amounts are positive, `receivers` (not `payers`) lists who received the money, and the sign is applied only when the server builds the journal lines (`share − received`).

Validation:
- `refundOf` is required. The original must be `ACTIVE`, in the same group, at `expectedVersion` (else `VERSION_CONFLICT`), and `kind: EXPENSE` (`ORIGINAL_NOT_ACTIVE` otherwise).
- Refund currency must equal the original's currency (`REFUND_CURRENCY_MISMATCH`).
- Original `refundedMinor` + this amount ≤ original `amountMinor` (`REFUND_EXCEEDS_ORIGINAL`).
- `allocationMode: PROPORTIONAL_TO_ORIGINAL` (default): `split` must be omitted; the server allocates by the original's current `baseShareMinor`. `CUSTOM`: `split` plus `customAllocationReason` required.
- The transaction also updates the original's `refundedMinor` / `activeRefundIds`, and the refund's ledger entry lists the original's current entry in `relatedEntryIds`.
- Voiding an original with active refunds fails with `HAS_ACTIVE_REFUNDS`; editing it below `refundedMinor` fails with `REFUND_EXCEEDS_ORIGINAL`.

### 8.4 `updateExpense`

```json
{
  "requestId": "d41e...", "groupId": "g_7Hk2", "expenseId": "e_91", "expectedVersion": 1,
  "changes": { "amountMinor": 120000, "payers": [ { "memberId": "m_a", "amountMinor": 120000 } ] },
  "reason": "Forgot the dessert"
}
```

The edit reuses the expense's stored `allocationSeq` (1), so recomputation is repeatable. Response includes the new `version`, new `allocations` and the ledger entry `EXP_e_91_v2`, whose lines are `effect(v2) − storedEffect(v1)`. The v1 effect is read from ledger entry `EXP_e_91_v1`, **never recomputed** with current code. If the stored version ≠ `expectedVersion` → `failed-precondition / VERSION_CONFLICT` with `details.currentVersion`.

### 8.5 `voidExpense`

```json
{ "requestId": "77aa...", "groupId": "g_7Hk2", "expenseId": "e_91", "expectedVersion": 2, "reason": "Duplicate entry" }
```

### 8.6 `recordSettlement` → `confirmSettlement`

```json
{ "requestId": "a0e6...", "groupId": "g_7Hk2", "fromMemberId": "m_b", "toMemberId": "m_a",
  "amountMinor": 23334, "currency": "INR", "method": "UPI",
  "externalReference": "UTR 6345XXXXXX12", "note": "Goa dinner" }
```

```json
{ "ok": true, "replayed": false,
  "data": { "settlementId": "s_15", "status": "PENDING_CONFIRMATION", "version": 1,
            "upiIntent": { "available": true, "payeeVpaPresent": true } } }
```

The client builds the `upi://pay?...` intent locally from the receiver's opted-in UPI ID, and only when the settlement currency is INR; other regions use bank transfer, cash or other methods with a free-text reference. The server never treats launching it as payment. Receiver then:

```json
{ "requestId": "c3f9...", "groupId": "g_7Hk2", "settlementId": "s_15", "expectedVersion": 1 }
```

```json
{ "ok": true, "replayed": false,
  "data": { "settlementId": "s_15", "status": "CONFIRMED", "version": 2,
            "ledgerEntry": { "id": "STL_s_15_CONFIRMED", "seq": 3,
                             "lines": { "m_b": 23334, "m_a": -23334 } } } }
```

### 8.7 `createInvitation` / `redeemInvitation`

```json
{ "requestId": "5e1b...", "groupId": "g_7Hk2", "type": "GUEST",
  "maxUses": 5, "expiresInDays": 7, "guestAccessDays": 14,
  "guestPermissions": { "canAddExpenses": false, "canRecordSettlements": true }, "targetMemberId": "m_c" }
```

```json
{ "ok": true, "replayed": false,
  "data": { "invitationDisplayId": "Qm9vLXNo", "url": "https://<guest-host>/join#t=<43-char-token>",
            "expiresAt": "2026-12-15T10:00:00Z" } }
```

The raw token appears **only** in this one response; on idempotent replay the server cannot return it again (it stores only the hash), so replay returns `{ tokenUnavailable: true }` and the client keeps the URL from the first response or creates a new invitation.

`GUEST` invitations always name `targetMemberId`. Each redemption **supersedes** the previous guest session for that member slot: the previous anonymous uid is removed from the group maps, its refresh tokens are revoked, its anonymous account is deleted, and `GUEST_DEVICE_CHANGED` is logged (organizer notified in Phase 2). A guest who loses browser storage re-opens the same link; a leaked link yields one visible, active session at a time, bounded by `maxUses`.

The Join screen also requires the 18+ confirmation (`ageConfirmedAdult: true` in the request; recorded on the redemption). Redemption is triggered only by an explicit "Join" tap on the `/join` page, never on page load, so link-preview crawlers cannot consume uses. `CLAIM` redemption by a user who is already a member of the group performs `mergeMembers` instead.

```json
{ "requestId": "8f20...", "token": "<43-char-token>" }
```

```json
{ "ok": true, "replayed": false,
  "data": { "groupId": "g_7Hk2", "memberId": "m_c", "role": "GUEST", "accessExpiresAt": "2026-12-22T10:00:00Z" } }
```

## 9. Input validation rules (selected)

| Field | Rule |
|---|---|
| `requestId` | UUID v4 string |
| `groupId`, `memberId`, `expenseId` | 1–40 chars `[A-Za-z0-9_-]` |
| `title` | trimmed, 1–100 chars, no control characters |
| `notes` | ≤ 1000 chars |
| `currency` | enabled ISO 4217 code in `contracts/currencies.json`; = group base currency unless `allowForeignCurrency` (Phase 2) |
| `amountMinor` | integer, `1 ≤ x ≤ maxAmountMinor` of the currency (all ≤ 10¹³; INR 10¹¹); converted `baseAmountMinor` also ≤ base currency max |
| `fx.rate` (Phase 2) | decimal string, > 0, ≤ 15 significant digits, ≤ 12 fractional digits, direction `BASE_PER_SOURCE` (`FX_RATE_INVALID`) |
| `occurredOn` | valid `YYYY-MM-DD`, ≤ today's date in UTC+14 (the earliest calendar date anywhere), ≥ 2000-01-01 |
| `timeZone` | valid IANA time-zone id |
| `payers` (`EXPENSE`) / `receivers` (`REFUND`) | exactly one present for the kind; 1–50 entries, unique active members, amounts ≥ 1 integer, Σ = `amountMinor` |
| `split.entries` | 1–50 unique active members; values per type ([DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3.3) |
| `fromMemberId` ≠ `toMemberId` | both active members of the group |
| `reason` | required for void/reverse, 3–200 chars |
| Unknown fields | rejected (`zod` `.strict()`) |

## 10. Rate limits (initial)

| Scope | Limit |
|---|---|
| Financial mutations per user | 60 / minute, 2 000 / day |
| `createInvitation` per group | 50 / day |
| `redeemInvitation` per uid | 10 / hour |
| `redeemInvitation` per invitation | `maxUses` total; 20 attempts / day |
| `getInvitationPreview` per uid | 30 / hour |

Implemented with counter documents (TTL) in Firestore for MVP, in the `rate_limits` collection ([DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §2.20); revisit if cost or contention appears. **No per-IP counters are stored**: client IP derivation behind Google's front end is error-prone and IP addresses are personal data. Because anonymous uids are free to create, uid limits are backed by App Check enforcement on Functions (not available for the Auth API without Identity Platform, deferred), Firebase Auth's own quotas (100 new accounts per IP per hour), server-side deletion of guest anonymous users (on supersession, revocation and expiry, plus a 30-day sweep), function `maxInstances` caps and budget alerts. A load balancer with Cloud Armor is added only if abuse is observed.
