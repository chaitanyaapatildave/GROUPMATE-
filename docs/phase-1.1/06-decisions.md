# 06 — Decisions and approvals required

None of these change a Phase 0 decision (D-01 … D-06). Items marked **ADR** amend Phase 0 *documents* and get an ADR in `docs/adr/` once approved.

## 1. Decisions

| ID | Question | Recommendation | Changes Phase 0 docs? |
|---|---|---|---|
| P11-D1 | Phase naming: keep the roadmap (1.0 tooling, 1.1 ledger) or rename to the owner's numbering? | Rename in DEVELOPMENT_ROADMAP: **1.1 = Backend & Firebase foundation (this plan)**, **1.2 = ledger core**, then auth/groups, expenses, offline. Ledger work may still run in parallel | Roadmap only |
| P11-D2 | Local project id | `demo-groupmate` for all emulator work and CI; `.firebaserc` default alias → demo | No |
| P11-D3 | Real project ids and display names | Choose with Q6, e.g. `groupmate-plus-dev` / `-staging` / `-prod` (availability unknown until creation) | ARCHITECTURE env table |
| P11-D4 | Final app identifiers (Android `applicationId` = iOS bundle id, flavor suffixes `.dev`/`.staging`) | Reverse of a domain the owner controls; must be decided **before** any Firebase app registration | Yes (ARCHITECTURE; **ADR**) |
| P11-D5 | Firebase client config in CI | Option A: committed, hand-written, emulator-only `lib/app/firebase/local_emulator_options.dart` + `main_local.dart`. The name is chosen so the existing `firebase_options*.dart` ignore rule needs no exception (01 §4.4). Real files are generated locally and injected in release CI | **ADR** (refines SECURITY §8) |
| P11-D6 | Profile writes | Server-written `users/{uid}`; `completeOnboarding` creates it; new `updateProfile` callable propagates to member docs and logs UPI ID changes; rules: no client writes in Phase 1 | Yes (ARCHITECTURE §9, DATABASE_SCHEMA §2.1, API_DESIGN §7.5, SECURITY §4.1; **ADR**) |
| P11-D7 | Avatars in MVP | No uploaded avatars (initials only) until the image-sanitisation pipeline exists (Phase 2) | Yes (DATABASE_SCHEMA §2.1 note) |
| P11-D8 | Test runner for functions and rules tests | Vitest | ADR (CLAUDE.md defers this to an ADR) |
| P11-D9 | Auth `onUserDeleted` trigger | Drop it: deletion via `requestAccountDeletion`; orphans handled by `cleanupStaleOnboarding` and `sweepOrphanProfiles` (03 §2.5) | Yes (API_DESIGN §7.7; **ADR**) |
| P11-D10 | Email-link sign-in | Use the Hosting-based flow (SDK minimums), enable Hosting in each project in 1.2; keep email+password as documented fallback | SECURITY §2 wording |
| P11-D11 | Second-region copy | Prod-only scheduled export to an `asia-south2` bucket, decided before launch; fix wording "backup copy" → "export copy" | Yes (DATABASE_SCHEMA §3.9, SECURITY §10, ARCHITECTURE §6) |
| P11-D12 | New collections | Add `rate_limits` and specify `processed_events` fields (02 §1.2) | DATABASE_SCHEMA |
| P11-D13 | Functions runtime | Node 22; developers install Node 22 locally | No (matches ARCHITECTURE) |
| P11-D14 | Google Analytics | Off in dev/staging; prod decided with privacy review | No |

## 2. Actions that need the owner's explicit approval

| # | Action | When | Status |
|---|---|---|---|
| A1 | Approve this plan and the decisions above (or amend) | Now | **Pending.** The plan and all decisions above are proposals |
| A2 | Commit these planning documents on `docs/phase-1.1-firebase-foundation` | Now (after review) | **Done** (approved by owner): commit `9dc7c71` on `docs/phase-1.1-firebase-foundation`. Review fixes on this branch need a new approval before they are committed |
| A3 | Push the branch / open a PR to `develop` | After A2 | **Done** (approved by owner): branch pushed; PR [#2](https://github.com/chaitanyaapatildave/GROUPMATE-/pull/2) open, base `develop`. **Not merged**; merging needs separate approval |
| A4 | Add dependencies listed in 03 §6 (`functions/`, `firebase/tests/`) | Implementation steps 4–6 | Pending |
| A5 | Add a GitHub Actions workflow | Step 7 | Pending |
| A6 | Create the `dev` Firebase project, enable Blaze, set budgets (owner performs) | Step 8 | Pending |
| A7 | Create Firestore and Storage in `asia-south1` (permanent location) | Step 8 | Pending |
| A8 | Run `flutterfire configure` (registers apps in the project) | Step 9 | Pending |
| A9 | Add Firebase packages to the Flutter app | Step 9 | Pending |
| A10 | Any deploy (rules, indexes, functions) to dev | After step 8 | Pending |
| A11 | Enabling any auth provider or SMS region policy | Phase 1.2 | Pending |
| A12 | Play Console / Apple Developer account sign-ups (fees) | Before App Check on real devices / iOS work | Pending |
| A13 | Staging and prod projects | Before closed beta / launch | Pending |

## 3. Proposed ADRs (written in step 1 after approval)

- `0001-test-runner.md` (P11-D8)
- `0002-application-identifiers-and-flavors.md` (P11-D4)
- `0003-firebase-client-config-handling.md` (P11-D5)
- `0004-server-written-user-profile.md` (P11-D6, with P11-D7)
- `0005-account-deletion-without-auth-trigger.md` (P11-D9)
- `0006-second-region-export.md` (P11-D11), which may wait until before launch
