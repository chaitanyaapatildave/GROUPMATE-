# ADR 0005 — Account deletion without an Auth trigger; two clean-up jobs

| Field | Value |
|---|---|
| Status | Accepted |
| Date | 2026-12-13 |
| Decision | P11-D9 ([docs/phase-1.1/06-decisions.md](../phase-1.1/06-decisions.md)); job design in [docs/phase-1.1/03-functions-and-emulators.md](../phase-1.1/03-functions-and-emulators.md) §2.5 |
| Approved by | Owner, in chat, 2026-12-13 |
| Changes | [API_DESIGN.md](../../API_DESIGN.md) §7.7; [SECURITY.md](../../SECURITY.md) §9; [DEVELOPMENT_ROADMAP.md](../../DEVELOPMENT_ROADMAP.md) 1.3 |

## Context

API_DESIGN §7.7 planned an `onUserDeleted` Auth trigger to pseudonymise member documents and delete profile data. The 2nd-gen Auth triggers are still Preview (verified from Firebase documentation on 2026-12-13). A privacy obligation should not depend on a Preview feature. Phase 0 also plans a clean-up of stale `ONBOARDING` accounts (SECURITY §2, roadmap 1.3). That job runs in the opposite direction to the deletion case.

## Decision

1. **No Auth trigger in the MVP.** Account deletion goes through `requestAccountDeletion`, which pseudonymises the user's data and then deletes the Auth user itself.
2. Two scheduled jobs cover the cases where Auth and Firestore disagree:

| | `cleanupStaleOnboarding` | `sweepOrphanProfiles` |
|---|---|---|
| Finds | Auth users with **no** `users/{uid}` profile, created more than 7 days ago | `users/{uid}` profiles whose Auth user **no longer exists** (e.g. deleted in the console) |
| Action | Deletes the Auth user only. No Firestore data can exist: an `ONBOARDING` account cannot create or join a group | Runs the **same** pseudonymisation routine as `requestAccountDeletion` (shared code, not a copy). Financial records are kept (DATABASE_SCHEMA §6) |
| Never touches | Users with a profile; anonymous guest users (Phase 2 guest sweep) | Profiles whose Auth user exists, even if disabled |
| Schedule | Daily, bounded page per run | Daily, bounded page per run |
| Idempotent | Yes | Yes |
| Logs | Counts only; no uids or emails | Counts only |

## Consequences

- One deletion code path, testable on the emulator, with no Preview dependency.
- An Auth user deleted outside the app (console) is pseudonymised up to a day later instead of immediately. This is well within the 30-day completion promise (SECURITY §9).
- Two more Cloud Scheduler jobs per environment (cost noted in docs/phase-1.1/05).
- If the user base grows large, `sweepOrphanProfiles` can run weekly; it pages through `users` either way.
