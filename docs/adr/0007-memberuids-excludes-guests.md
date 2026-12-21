# ADR 0007 — `memberUids` excludes guests

| Field | Value |
|---|---|
| Status | Accepted |
| Date | 2026-12-13 |
| Decisions | P11-D15 ([docs/phase-1.1/06-decisions.md](../phase-1.1/06-decisions.md)) |
| Approved by | Owner, in chat, 2026-12-13 |
| Changes | [DATABASE_SCHEMA.md](../../DATABASE_SCHEMA.md) §2.0, §2.2; [SECURITY.md](../../SECURITY.md) §4.1, §6 (revocation); [ARCHITECTURE.md](../../ARCHITECTURE.md) §7.4; [docs/phase-1.1/02](../phase-1.1/02-firestore-storage-rules.md) §1.1; `firebase/firestore.rules`; `firebase/tests/firestore/` |

## Context

`groups/{g}` carries two denormalised membership fields: `memberRoles` (uid → role), which rules use for every read, and `memberUids` (array), which exists only for the "my groups" query `memberUids array-contains <uid>`.

Phase 0 defined `memberUids` as active members *including unexpired guests*. Firestore list rules are not filters: a list rule must be provable from the query alone, so it cannot also check `memberRoles`, and `memberRoles` is exempt from indexing, so the query cannot filter on it either. With guests in `memberUids`, any query that a member may run, a guest could run too, and see the root document of its group.

Milestone 1.1 step 5 added a non-anonymous check to the list rule, which blocks guests because the guest portal signs in with Anonymous Auth (SECURITY §2). It could not block a `GUEST` role held by a non-anonymous account. No documented flow creates one, but the rules could not exclude it.

## Decision

1. `memberUids` contains only the uids of active `OWNER`, `ADMIN` and `MEMBER` members. A guest uid **never** appears in it.
2. Invariant, asserted by the server in every transaction that changes membership or roles: `memberUids` equals the set of uids whose `memberRoles` value is `OWNER`, `ADMIN` or `MEMBER`.
3. Guests are unchanged in every other respect:
   - Their member slot (`members/{m}`, `kind: GUEST`) and their entries in `memberRoles` (`GUEST`) and `guestAccess` (expiry, invitation id, permissions) stay as designed.
   - Guest portal access stays a separate, server-verified and revocable flow: personal invitation token → `redeemInvitation` → `memberRoles[uid] = GUEST` and `guestAccess[uid]` → direct reads checked by `isActiveGuest()` against the live expiry (Phase 2, SECURITY §4.3). Revocation, supersession and expiry remove the uid from `memberRoles` and `guestAccess`.
   - Guests never list groups. The guest portal knows its group from the redeemed invitation and reads it by id.
4. The Firestore list rule keeps both checks: `uid() in resource.data.memberUids` (now sufficient on its own) and the non-anonymous check (defence in depth if a server bug ever put an anonymous uid into `memberUids`).

## Consequences

- Guests cannot list groups whatever sign-in provider they use. Rules tests cover an anonymous guest, a non-anonymous guest and, as defence in depth, an anonymous uid wrongly present in `memberUids`.
- Direct reads are keyed on `memberRoles` only, never on `memberUids`, so the Phase 2 guest read path does not depend on this field. A rules test pins this.
- The list rule now relies on the server invariant. A server bug that put a *non-anonymous* guest uid into `memberUids` would let that guest list the group's root document (not its subcollections, which check `memberRoles`). The membership callables (milestone 1.3) must assert the invariant inside their transactions, with integration tests.
- Revocation writes one field fewer. Phase 0 documents that described revocation removing guests from `memberUids` are corrected; [PHASE_0_REVIEW.md](../../PHASE_0_REVIEW.md) is a historical record and is not edited.
- No index change: the "my groups" indexes on `memberUids` are unchanged.
