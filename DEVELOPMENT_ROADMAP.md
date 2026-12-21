# GROUPMATE+ — Development Roadmap

| Field | Value |
|---|---|
| Status | Draft v0.3 (Phase 1 milestones renumbered, ADR 0001) |
| Last updated | 2026-12-13 |
| Related | [PRD.md](PRD.md), [ARCHITECTURE.md](ARCHITECTURE.md), [docs/adr/](docs/adr/), [docs/phase-1.1/](docs/phase-1.1/README.md) |

Durations are not estimated yet; they depend on team size. Each phase ends with an **exit gate** that must pass before the next phase starts. Phases do not start without the owner's explicit approval.

---

## Phase 0 — Foundation (work complete; formal sign-off pending)

**Goal:** agree on product scope, architecture, data model, security model and working conventions before writing application code.

- [x] Inspect repository (empty, `main`, remote `origin` configured, no commits)
- [x] PRD with competitor analysis and validation assumptions
- [x] Architecture, database schema, security, API design
- [x] Roadmap, CLAUDE.md, README
- [x] `.gitignore`, `.gitattributes`, `.editorconfig`
- [x] Initial documentation commit (local `2404cac`, not pushed)
- [x] Architecture review — [PHASE_0_REVIEW.md](PHASE_0_REVIEW.md); documents updated
- [x] Owner decisions recorded (decision log D-01 … D-06 in PHASE_0_REVIEW.md): region approved, layered auth approved, Identity Platform deferred, India-first approved, 18+ approved (legal review pending), rotation tie-break approved
- [x] Allocation algorithm `allocate_v1` specified; shared vectors in `contracts/ledger-vectors/v1/` (verified against the spec only; no implementation yet)
- [ ] Owner final approval of Phase 0 — **not yet given formally.** Status 2026-12-13: the owner has approved Phase 1 work step by step in chat (milestone 1.0 Mobile UI foundation; the milestone 1.1 plan and decisions P11-D1…D14). None of these approvals is recorded here as Phase 0 sign-off
- [x] Commit review changes (`2963bd8`)
- [x] Project names and domains (Q6) — consciously deferred by the owner on 2026-12-13 to milestone 1.1 step 8 (P11-D3, P11-D4)

**Exit gate:** owner's explicit Phase 0 approval; Q6 answered or consciously deferred. Legal review items (age, placeholders of minors, incidental foreign users) are tracked into milestone 1.5.

## Phase 1 — MVP (mobile ledger)

Split into milestones so each can be reviewed independently. Numbering follows [ADR 0001](docs/adr/0001-phase-numbering.md); documents written before it may use the old numbers (mapping table in the ADR).

### 1.0 Mobile UI foundation (done)
- Flutter app in `apps/mobile` (Android and iOS only): splash, welcome, login, sign-up and home dashboard UI; Material 3 theme, reusable widgets, GoRouter, Riverpod. No Firebase and no fake backend; sign-in buttons are disabled until 1.3. Commit `2635189`.

### 1.1 Backend and Firebase foundation
Plan and decisions: [docs/phase-1.1/](docs/phase-1.1/README.md), ADRs 0001–0006. Steps 1–7 touch no cloud resources.
- ADRs for the approved Phase 1.1 decisions; Phase 0 documents updated where they change.
- Complete `contracts/` (`currencies.json`, `error-codes.json`; `ledger-vectors/v1/allocation-vectors.json` already exists) and build-time copy/generation into each app.
- `firebase.json` and `.firebaserc` written **by hand** (no `firebase init`); the default project is `demo-groupmate` for all emulator work and CI (P11-D2).
- Deny-all Firestore and Storage rules with a rules-test harness first; then Phase 1 rules per collection with positive and negative tests, and `firestore.indexes.json`. Tests use Vitest ([ADR 0004](docs/adr/0004-vitest-test-runner.md)).
- `functions/` skeleton: `setGlobalOptions({ region })` and a CI check that no function declares another region; error mapping from contracts; auth, App Check and onboarding guards; PII-redacting logger. Runtime: Node 24 if Cloud Functions supports it when this step is implemented, otherwise Node 22 with a dated upgrade task before its end of life (P11-D13).
- CI (GitHub Actions): lint, format check, unit tests, rules tests on the emulator; mobile checks against the committed emulator-only config with its two safeguards ([ADR 0002](docs/adr/0002-emulator-only-client-config.md)); Workload Identity Federation for deploys (no JSON keys).
- Owner creates the **`dev`** project only (manually): Blaze with a budget alert, Google Analytics off (P11-D14), Firestore `(default)`, Functions and the default Storage bucket all in `asia-south1`; verifies TTL, PITR, managed backups and App Check enforcement availability there first. Real project ids and display names are decided here together with PRD Q6 (P11-D3). Android and iOS use the **same lowercase, domain-based application id**, also decided here (P11-D4). Staging is created before the closed beta and prod before launch.
- Flutter flavors (`dev`, `staging`, `prod`); FlutterFire configuration per flavor (generated config files not committed); emulator wiring.
- App Check in dev with the debug provider, monitor mode only.
- ADRs: Riverpod codegen yes/no, Drift outbox design, rules helper conventions.

### 1.2 Ledger core (no UI)
May run in parallel with 1.1 steps 3–7 or straight after them; it needs no Firebase.
- `functions/src/ledger`: money, currency table, allocation primitive `allocate_v1` with allocation-sequence rotation, four split types, multi-payer, refund allocation (proportional to original), journal line generation, hash chain, simplification.
- Dart port in `apps/mobile/lib/core/money` + `features/expenses/domain`.
- Golden vectors in `contracts/ledger-vectors/v1/` (31 cases already written), run by **both** test suites, each case twice and with reversed input order.
- Property-based tests: Σ shares = total, every entry Σ lines = 0, determinism under input reordering, edit = reverse(stored) + apply(new).

### 1.3 Auth, profile, groups, members, invitations
- Standard Firebase Authentication (Identity Platform deferred, D-03; no paid upgrade without approval). Configure SMS region policy in allowlist mode with `IN` only **before** enabling phone auth, `config/auth`, and monitoring of SMS volume and the verified/sent success ratio.
- Sign-in per D-02 (Google, Apple, email; phone OTP for allowlisted countries, India only); account linking; onboarding gate with neutral 18+ declaration and `completeOnboarding` (D-05). Email-link sign-in uses the Firebase Hosting-based flow, so Hosting is enabled in each project here (P11-D10).
- Account clean-up jobs `cleanupStaleOnboarding` and `sweepOrphanProfiles`; no Auth deletion trigger ([ADR 0005](docs/adr/0005-account-deletion-and-cleanup-jobs.md)).
- Profile screen: profile changes go through the `updateProfile` callable and need connectivity; initials instead of uploaded avatars ([ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)).
- `createGroup` (with `timeZone`, `dataRegion`), members, placeholder members, `MEMBER`/`CLAIM` invitations, `mergeMembers`, roles.
- Verify fragment delivery through App Links / Universal Links.
- Firestore rules + rules tests for users, groups, members, invitations.

### 1.4 Expenses, balances, settlements
- `createExpense` / `updateExpense` / `voidExpense` and refunds with ledger journal entries, revisions, idempotency, versions.
- Balances screen, settlement plan, settlement record/confirm/reject/cancel/reverse.
- UPI intent launch with fallback "copy UPI ID and amount"; test matrix across major UPI apps (PRD A4).
- Activity feed. `reconcileBalances` job (journal + source integrity), freeze UX, recovery runbook written and rehearsed on the emulator.
- Load test on staging: 5 concurrent writers, 3 writes/s per group for 60 s, zero permanent failures.

### 1.5 Offline and hardening
- Drift outbox and drafts; sync status UI; conflict UI for `VERSION_CONFLICT`.
- App Check enforced in staging; Crashlytics; performance budgets.
- Account deletion: in-app flow **and** a web deletion-request page (Google Play requirement); ownership transfer; disclosures.
- Privacy notice, data inventory and DPDP review with counsel (before beta with external users), including the age self-declaration, placeholders who may be minors, and incidental non-Indian users (D-04, D-05).
- Internal alpha on test devices (dev project), then closed beta (staging).

**Exit gate:** all Phase 1 testing milestones pass (below); closed beta with ≥ 10 real groups for ≥ 2 weeks; zero reconciliation mismatches; security checklist complete.

## Phase 2 — Collaboration

- Multi-currency expenses (manual locked rate) — UI enabling schema already in place; settlements in another currency with locked rate (GL-3).
- Guest Web Portal (Next.js): personal `GUEST` invitations with session supersession, anonymous auth binding, view balances, record/confirm own settlements; build-time hash-based CSP; memory-only Firestore cache.
- Tasks, polls, bookings (deposits, refundable amounts, linked expenses/refunds).
- Documents and receipt attachments (images only; Storage rules, magic-byte check, server-side re-encoding). PDFs only after malware scanning.
- Push notifications (FCM) and in-app notifications.
- Final group report (in-app + shareable via guest portal).
- Data export (`exportMyData`).

**Exit gate:** guest portal security review passed; rules tests for all new collections; Phase 2 module usage measured to start validating PRD A1/A5.

## Phase 3 — AI features

All AI output is a **suggestion**; the user confirms before any financial write, and the write goes through the normal validated callables.

- Receipt OCR → prefilled expense draft.
- Natural-language entry ("Asha paid 1200 for cab, split with Bilal and Chetan").
- Category suggestions.
- Trip/event summary in the final report.
- Provider choice, data-processing terms, and PII minimisation reviewed (no phone numbers/UPI IDs sent; receipts only with user consent). Keys in Secret Manager.

**Exit gate:** accuracy benchmarks on an Indian receipt test set; privacy review; cost per use within budget.

## Phase 4 — Advanced management

- Admin Web Panel: staff auth + MFA, user lookup, abuse handling, invitation revocation, reconciliation dashboard, audited access.
- Recurring expenses (rent, utilities) for roommate groups.
- Budgets per group/category; spending insights.
- CSV/PDF exports; import from other apps (if PRD A7 validated).
- Additional languages (Hindi first).

**Exit gate:** admin actions fully audited; admin panel penetration-tested.

## Phase 5 — Monetization and launch

- Pricing validated (PRD A6); premium entitlements via Google Play Billing / App Store; server-side receipt verification; `subscriptions` collection.
- External penetration test; DPDP compliance review with counsel; privacy policy and terms.
- Store listings, support process, incident response runbook, status communication.
- Production App Check enforcement, budget alerts, on-call basics.
- Decide and, if approved, build the prod-only second-region **export copy** (scheduled Firestore export to `asia-south2`), deleted within the same 35-day limit as backups ([ADR 0006](docs/adr/0006-backup-and-second-region-export.md)).
- Public launch.

**Exit gate:** launch checklist signed off.

## Testing milestones

| Milestone | Phase | Requirement |
|---|---|---|
| T0 | 0 | Testing strategy documented (this file, CLAUDE.md). No code, so no tests run in Phase 0 |
| T1 | 1.2 | Ledger unit tests ≥ 95% line coverage (TS and Dart); golden vectors pass in both; property-based invariants pass; currency table consumed identically by both |
| T2 | 1.1–1.3 | Rules tests for every collection and role, including negative cases; run in CI on the emulator (written with each collection's rules) |
| T3 | 1.4 | Functions integration tests on the emulator: idempotent replay, key reuse, version conflict, concurrent edits, duplicate journal id rejected, `seq` contiguity, invariant violations abort the transaction, refund caps and original-void block, reconciliation detects injected corruption (checks A and B); staging load test |
| T4 | 1.4 | Flutter widget tests for expense entry and settlement flows; golden UI tests for money formatting (₹1,23,456.78) |
| T5 | 1.5 | Offline tests: outbox survives app kill; retry produces no duplicates; permanent failure surfaces to user |
| T6 | 1.5 | Flutter `integration_test` on emulator/simulator against Firebase emulators for the core journey (sign in → group → expense → settle) |
| T7 | 1.5 | UPI intent manual test matrix on real devices |
| T8 | 2 | Guest portal E2E tests (Playwright) incl. expired/revoked links, session supersession, no auto-redeem on load, fragment removed before any other script; CSP verified by evaluator in CI (no `'unsafe-inline'`) |
| T9 | 2 | Storage rules tests; file-type spoofing tests |
| T10 | 3 | AI suggestion tests: never writes without confirmation; benchmark set |
| T11 | 4 | Admin audit tests: every admin callable writes `admin_audit_logs` |
| T12 | 5 | External pen test; full-scale load test of financial callables on staging; restore-from-backup drill (PITR and managed backup) |
