# ADR 0003 — Server-written profiles; no uploaded avatars in MVP

| Field | Value |
|---|---|
| Status | Accepted |
| Date | 2026-12-13 |
| Decisions | P11-D6 and P11-D7, D7 as modified by the owner ([docs/phase-1.1/06-decisions.md](../phase-1.1/06-decisions.md)) |
| Approved by | Owner, in chat, 2026-12-13 |
| Changes | [PRD.md](../../PRD.md) §4; [ARCHITECTURE.md](../../ARCHITECTURE.md) §1, §6, §8, §9; [DATABASE_SCHEMA.md](../../DATABASE_SCHEMA.md) §2.0, §2.1, §2.3, §2.8, §6; [API_DESIGN.md](../../API_DESIGN.md) §7.5; [SECURITY.md](../../SECURITY.md) §4.1, §5, §9; [DEVELOPMENT_ROADMAP.md](../../DEVELOPMENT_ROADMAP.md) 1.3; [docs/phase-1.1/02](../phase-1.1/02-firestore-storage-rules.md) §1, §2.2, §3 |

## Context

Phase 0 let clients write limited fields of `users/{uid}` directly (display name, avatar, locale, currency, UPI ID). Two problems:

- **Copies drift.** `displayName`, `avatarUrl` and the opted-in `upiId` are copied onto the user's member document in every group. Clients may not write member documents (CLAUDE.md rule 2), so a client-side profile edit cannot update those copies.
- **UPI ID changes are payment-relevant.** A silently changed UPI ID is a fraud vector, and SECURITY T15 requires "UPI ID changed" to be logged. A direct client write cannot write that activity log.

For avatars, ARCHITECTURE §6 requires server-side image re-encoding for Storage images. That pipeline (`onDocumentUploaded`) arrives in Phase 2. Accepting raw images in Phase 1 would bypass it: EXIF location data and malformed-file payloads would be stored as uploaded.

## Decision

**Profiles (P11-D6)**
1. Clients never write `users/{uid}`. Firestore rules deny all client writes to it in Phase 1.
2. `completeOnboarding` creates the profile document.
3. A new callable `updateProfile` changes `displayName`, `locale`, `defaultCurrency`, `upiId` and `shareUpiIdWithGroups`. In one transaction it updates the user's member documents in all their groups and writes a `UPI_ID_CHANGED` activity log (without the UPI ID itself) in each group the UPI ID is shared with when it changes. Like every mutating callable it takes a `requestId` and writes its idempotency record in the same transaction.
4. Profile editing requires connectivity. Callables do not queue offline, and profiles change rarely, so profile edits are not added to the outbox.

**Avatars (P11-D7, modified)**
1. No uploaded avatars in the MVP. The app shows initials.
2. `avatarUrl` stays in the schema (`users/{uid}` and `members`) as an **optional, reserved** field: never set in the MVP, so no migration is needed when uploads arrive.
3. Uploaded profile photos are deferred to Phase 2, after the server-side re-encoding pipeline exists. The Storage path `users/{uid}/avatar/{file}` is kept for Phase 2 and gets no rules until then (deny-all).

## Consequences

- One validated write path for profiles; member copies stay consistent; UPI ID changes are audited.
- Phase 1 rules contain no client writes at all, which makes them simpler and easier to test.
- Profile fan-out costs about 1 + (number of groups) writes per edit. The number of groups per user is bounded; the callable caps or batches it.
- No user images are stored in Phase 1, so there is less personal data to protect and delete.
- The PRD's Phase 1 profile scope changes from "avatar" to "initials; uploaded photo in Phase 2".
