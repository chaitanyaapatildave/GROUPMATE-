# 06 — Decisions and approvals

**Status (2026-12-13): decided.** The owner reviewed P11-D1…D14 in chat on 2026-12-13 and approved them, four with modifications, deferring two. None of them changes a Phase 0 decision (D-01 … D-06). Where a decision amends a Phase 0 *document*, the change is made in that document and, for the significant ones, recorded in an ADR in [`docs/adr/`](../adr/).

Milestone numbers in this plan predate [ADR 0001](../adr/0001-phase-numbering.md): "1.2" for auth here means milestone **1.3**.

## 1. Decisions

| ID | Question | Outcome (owner, 2026-12-13) | Recorded in |
|---|---|---|---|
| P11-D1 | Phase naming | **Approved.** The owner's numbering becomes the roadmap's: 1.0 Mobile UI foundation (done), 1.1 Backend and Firebase foundation, 1.2 Ledger core, 1.3 Auth/profile/groups, 1.4 Expenses/balances/settlements, 1.5 Offline and hardening | [ADR 0001](../adr/0001-phase-numbering.md); DEVELOPMENT_ROADMAP, CLAUDE.md |
| P11-D2 | Local project id | **Approved.** `demo-groupmate` for all emulator work and CI; `.firebaserc` default alias → demo | ADR 0002; DEVELOPMENT_ROADMAP 1.1, ARCHITECTURE environments |
| P11-D3 | Real project ids and display names | **Deferred** to step 8, decided together with PRD Q6 | ARCHITECTURE environments, PRD Q6, DEVELOPMENT_ROADMAP 1.1 |
| P11-D4 | Final app identifiers | **Approved with modification (rule now, value deferred).** Android `applicationId` and iOS bundle id are the **same lowercase, domain-based identifier**, with `.dev`/`.staging` suffixes. The actual identifier is decided at step 8, before any Firebase app registration. (Today's template ids differ: `com.groupmateplus.groupmate_plus` on Android, `com.groupmateplus.groupmatePlus` on iOS) | ARCHITECTURE §4.3 flavors row, DEVELOPMENT_ROADMAP 1.1 |
| P11-D5 | Firebase client config in CI | **Approved.** Committed, hand-written, emulator-only `lib/app/firebase/local_emulator_options.dart` + `main_local.dart`; CI fails on a non-`demo-` project id and on any tracked real config file (01 §4.4) | [ADR 0002](../adr/0002-emulator-only-client-config.md); SECURITY §8, CLAUDE.md rule 8 |
| P11-D6 | Profile writes | **Approved.** Server-only `users/{uid}`; `completeOnboarding` creates it, `updateProfile` changes it and its member copies and logs UPI ID changes. Profile editing requires connectivity | [ADR 0003](../adr/0003-server-written-profiles-and-avatars.md); ARCHITECTURE, DATABASE_SCHEMA, API_DESIGN, SECURITY |
| P11-D7 | Avatars in MVP | **Approved with modification.** No uploaded avatars in the MVP; initials only. `avatarUrl` stays in the schema as optional and reserved. Uploaded photos deferred to Phase 2 | [ADR 0003](../adr/0003-server-written-profiles-and-avatars.md); PRD §4, ARCHITECTURE, DATABASE_SCHEMA, SECURITY; 02 §3 |
| P11-D8 | Test runner | **Approved.** Vitest for functions and rules tests | [ADR 0004](../adr/0004-vitest-test-runner.md); CLAUDE.md |
| P11-D9 | Auth `onUserDeleted` trigger | **Approved.** No Auth trigger; `cleanupStaleOnboarding` and `sweepOrphanProfiles` (03 §2.5) | [ADR 0005](../adr/0005-account-deletion-and-cleanup-jobs.md); API_DESIGN §7.7, SECURITY §9 |
| P11-D10 | Email-link sign-in | **Approved.** Firebase Hosting-based email-link flow; Hosting enabled in each project in milestone 1.3; email + password stays the documented fallback | SECURITY §2, DEVELOPMENT_ROADMAP 1.3 |
| P11-D11 | Second-region copy | **Approved with modification.** Wording corrected now (managed backups stay in `asia-south1`; a second-region copy is an *export copy*). The export mechanism is deferred to the pre-launch checklist. Any export must follow the 35-day retention promise | [ADR 0006](../adr/0006-backup-and-second-region-export.md); ARCHITECTURE §6, DATABASE_SCHEMA §3.9/§6, SECURITY §9/§10, DEVELOPMENT_ROADMAP Phase 5 |
| P11-D12 | New collections | **Approved.** `rate_limits` and `processed_events` schemas defined | DATABASE_SCHEMA §2.20, §2.21; API_DESIGN §10; SECURITY §4.1 |
| P11-D13 | Functions runtime | **Approved with modification.** Node 22 is not assumed. When the functions skeleton is built, verify Cloud Functions support for Node 24 and prefer it; otherwise use Node 22 with a dated upgrade task before its end of life | ARCHITECTURE §6, API_DESIGN §1, DEVELOPMENT_ROADMAP 1.1 |
| P11-D14 | Google Analytics | **Approved.** Off in dev and staging; prod decided with a privacy review | DEVELOPMENT_ROADMAP 1.1 (dev project creation) |
| P11-D15 | Guests in `memberUids` | **Approved** (owner, in chat, 2026-12-13, raised in the step 5 review). `memberUids` holds OWNER, ADMIN and MEMBER uids only; guests never appear in it and cannot list groups. Guest records, `memberRoles`/`guestAccess` and the invitation-token flow are unchanged | ADR 0007; DATABASE_SCHEMA §2.0, §2.2; SECURITY §4.1, §6; ARCHITECTURE §7.4 |

### 1.1 Open proposals (not approved)

| ID | Proposal | Needed by |
|---|---|---|
| OP-1 | `rate_limits` document id format `{scope}_{subjectId}_{windowStart}` and the scope names in DATABASE_SCHEMA §2.20. 02 G-5a sketched a similar id in the plan; P11-D12 approved the collection and its fields, not the id format | Before the first rate-limited callable (milestone 1.3) |

## 2. Actions that need the owner's explicit approval

| # | Action | When | Status |
|---|---|---|---|
| A1 | Approve this plan and the decisions above (or amend) | Now | **Done** (owner, in chat, 2026-12-13): plan approved; decisions approved, four with modifications and two deferred, as recorded in §1. OP-1 is still open. Each implementation step still needs its own approval |
| A2 | Commit these planning documents on `docs/phase-1.1-firebase-foundation` | Now (after review) | **Done** (approved by owner): commit `9dc7c71` on `docs/phase-1.1-firebase-foundation`. Review fixes on this branch need a new approval before they are committed |
| A3 | Push the branch / open a PR to `develop` | After A2 | **Done** (approved by owner): branch pushed; PR [#2](https://github.com/chaitanyaapatildave/GROUPMATE-/pull/2) into `develop`, merged by the owner (`57ae361`) |
| A4 | Add dependencies listed in 03 §6 (`functions/`, `firebase/tests/`) | Implementation steps 4–6 | Pending |
| A5 | Add a GitHub Actions workflow | Step 7 | Pending |
| A6 | Create the `dev` Firebase project, enable Blaze, set budgets (owner performs) | Step 8 | Pending |
| A7 | Create Firestore and Storage in `asia-south1` (permanent location) | Step 8 | Pending |
| A8 | Run `flutterfire configure` (registers apps in the project) | Step 9 | Pending |
| A9 | Add Firebase packages to the Flutter app | Step 9 | Pending |
| A10 | Any deploy (rules, indexes, functions) to dev | After step 8 | Pending |
| A11 | Enabling any auth provider or SMS region policy | Milestone 1.3 | Pending |
| A12 | Play Console / Apple Developer account sign-ups (fees) | Before App Check on real devices / iOS work | Pending |
| A13 | Staging and prod projects | Before closed beta / launch | Pending |

## 3. ADRs

Written in step 1 after approval. The numbering differs from the earlier proposal in this file: D1 got its own ADR, D4's rule is recorded in ARCHITECTURE instead, and D6/D7 share one ADR.

| ADR | Decision(s) |
|---|---|
| [0001-phase-numbering.md](../adr/0001-phase-numbering.md) | P11-D1 |
| [0002-emulator-only-client-config.md](../adr/0002-emulator-only-client-config.md) | P11-D5, with P11-D2 |
| [0003-server-written-profiles-and-avatars.md](../adr/0003-server-written-profiles-and-avatars.md) | P11-D6, P11-D7 |
| [0004-vitest-test-runner.md](../adr/0004-vitest-test-runner.md) | P11-D8 |
| [0005-account-deletion-and-cleanup-jobs.md](../adr/0005-account-deletion-and-cleanup-jobs.md) | P11-D9 |
| [0006-backup-and-second-region-export.md](../adr/0006-backup-and-second-region-export.md) | P11-D11 |
| [0007-memberuids-excludes-guests.md](../adr/0007-memberuids-excludes-guests.md) | P11-D15 |
