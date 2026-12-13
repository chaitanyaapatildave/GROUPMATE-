# ADR 0001 — Phase 1 milestone numbering

| Field | Value |
|---|---|
| Status | Accepted |
| Date | 2026-12-13 |
| Decision | P11-D1 ([docs/phase-1.1/06-decisions.md](../phase-1.1/06-decisions.md)) |
| Approved by | Owner, in chat, 2026-12-13 |
| Changes | [DEVELOPMENT_ROADMAP.md](../../DEVELOPMENT_ROADMAP.md) Phase 1 and testing milestones; [CLAUDE.md](../../CLAUDE.md) current-phase line; `contracts/README.md`, `apps/mobile/README.md`; [docs/phase-1.1/README.md](../phase-1.1/README.md) naming note, [06](../phase-1.1/06-decisions.md) |

## Context

DEVELOPMENT_ROADMAP v0.2 numbered Phase 1 as 1.0 Tooling, 1.1 Ledger core, 1.2 Auth, 1.3 Expenses and 1.4 Offline. The owner started Phase 1 with a "Mobile UI foundation" that the roadmap did not list, then called the backend work "Phase 1.1 — Backend & Firebase Foundation". The roadmap calls the same work "1.0". Chat, plan documents and branch names used different numbers for the same work.

## Decision

The owner's numbering becomes the roadmap's numbering. Scope inside each milestone is unchanged.

| Before (roadmap v0.2) | After (roadmap v0.3) |
|---|---|
| (not listed) | **1.0 Mobile UI foundation** — done, commit `2635189` |
| 1.0 Tooling and environments | **1.1 Backend and Firebase foundation** (plan: [docs/phase-1.1/](../phase-1.1/README.md)) |
| 1.1 Ledger core | **1.2 Ledger core** |
| 1.2 Auth, profile, groups, members, invitations | **1.3 Auth, profile, groups, members, invitations** |
| 1.3 Expenses, balances, settlements | **1.4 Expenses, balances, settlements** |
| 1.4 Offline and hardening | **1.5 Offline and hardening** |

The ledger core (1.2) needs no Firebase. It may run in parallel with 1.1 steps 3–7 or straight after them.

## Consequences

- The roadmap's testing-milestone table moves with the milestones (T1 → 1.2, T3/T4 → 1.4, T5–T7 → 1.5). T2 (rules tests) spans 1.1–1.3 because rules land with their collections.
- The roadmap's 1.1 bullets now match the approved plan: configuration written by hand instead of `firebase init`, `demo-groupmate` for all local work (P11-D2), and only the `dev` project created in 1.1. Staging is created before the closed beta and prod before launch.
- `contracts/README.md`, `apps/mobile/README.md`, the plan's README naming note and 06 were updated with this ADR.
- **Old numbers remain in some places.** Read them with the table above:
  - The other [docs/phase-1.1/](../phase-1.1/README.md) documents: "1.2" for auth means **1.3**; "1.3"/"1.4" mean **1.4**/**1.5**. The plan's README says so.
  - Code comments in `apps/mobile/lib/` ("Phase 1.2" sign-in → **1.3**; "Phase 1.3" balances → **1.4**). They are left for the next code change, because this change touches no application code.
  - [PHASE_0_REVIEW.md](../../PHASE_0_REVIEW.md) is a historical record and is never renumbered.
