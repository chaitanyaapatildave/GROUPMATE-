# GROUPMATE+ — Development Roadmap

| Field | Value |
|---|---|
| Status | Draft v0.2 (Phase 0, revised after architecture review) |
| Last updated | 2026-12-08 |
| Related | [PRD.md](PRD.md), [ARCHITECTURE.md](ARCHITECTURE.md) |

Durations are not estimated yet; they depend on team size. Each phase ends with an **exit gate** that must pass before the next phase starts. Phases do not start without the owner's explicit approval.

---

## Phase 0 — Foundation (current)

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
- [ ] Owner final approval of Phase 0
- [ ] Commit review changes (only after explicit approval)
- [ ] Project names and domains (Q6) — answer or consciously defer

**Exit gate:** owner's explicit Phase 0 approval; Q6 answered or consciously deferred. Legal review items (age, placeholders of minors, incidental foreign users) are tracked into Phase 1.4.

## Phase 1 — MVP (mobile ledger)

Split into milestones so each can be reviewed independently.

### 1.0 Tooling and environments
- Owner creates Firebase projects `dev` / `staging` / `prod` (manually) with Firestore `(default)`, Functions and the default Storage bucket all in the confirmed region; verifies TTL, PITR, managed backups and App Check enforcement availability there first.
- Standard Firebase Authentication (Identity Platform deferred, D-03; no paid upgrade without approval). Configure SMS region policy in allowlist mode with `IN` only, `config/auth`, budget alerts, and monitoring of SMS volume and the verified/sent success ratio.
- `setGlobalOptions({ region })` in functions and a CI check that no function declares another region.
- Complete `contracts/` (`currencies.json`, `error-codes.json`; `ledger-vectors/v1/allocation-vectors.json` already exists) and build-time copy/generation into each app.
- `firebase init` for Firestore, Functions (TypeScript), Storage, Emulators; `firebase.json` at root.
- `flutter create` in `apps/mobile` with flavors; FlutterFire configuration per flavor (generated config files not committed).
- CI (GitHub Actions): lint, format check, unit tests, rules tests on emulator; Workload Identity Federation for deploys (no JSON keys).
- ADRs: Riverpod codegen yes/no, Drift outbox design, rules helper conventions.

### 1.1 Ledger core (no UI)
- `functions/src/ledger`: money, currency table, allocation primitive `allocate_v1` with allocation-sequence rotation, four split types, multi-payer, refund allocation (proportional to original), journal line generation, hash chain, simplification.
- Dart port in `apps/mobile/lib/core/money` + `features/expenses/domain`.
- Golden vectors in `contracts/ledger-vectors/v1/` (31 cases already written), run by **both** test suites, each case twice and with reversed input order.
- Property-based tests: Σ shares = total, every entry Σ lines = 0, determinism under input reordering, edit = reverse(stored) + apply(new).

### 1.2 Auth, profile, groups, members, invitations
- Sign-in per D-02 (Google, Apple, email; phone OTP for allowlisted countries, India only); account linking; onboarding gate with neutral 18+ declaration and `completeOnboarding` (D-05); scheduled clean-up of stale `ONBOARDING` and anonymous accounts. Profile screen.
- `createGroup` (with `timeZone`, `dataRegion`), members, placeholder members, `MEMBER`/`CLAIM` invitations, `mergeMembers`, roles.
- Verify fragment delivery through App Links / Universal Links.
- Firestore rules + rules tests for users, groups, members, invitations.

### 1.3 Expenses, balances, settlements
- `createExpense` / `updateExpense` / `voidExpense` and refunds with ledger journal entries, revisions, idempotency, versions.
- Balances screen, settlement plan, settlement record/confirm/reject/cancel/reverse.
- UPI intent launch with fallback "copy UPI ID and amount"; test matrix across major UPI apps (PRD A4).
- Activity feed. `reconcileBalances` job (journal + source integrity), freeze UX, recovery runbook written and rehearsed on the emulator.
- Load test on staging: 5 concurrent writers, 3 writes/s per group for 60 s, zero permanent failures.

### 1.4 Offline and hardening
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
- Public launch.

**Exit gate:** launch checklist signed off.

## Testing milestones

| Milestone | Phase | Requirement |
|---|---|---|
| T0 | 0 | Testing strategy documented (this file, CLAUDE.md). No code, so no tests run in Phase 0 |
| T1 | 1.1 | Ledger unit tests ≥ 95% line coverage (TS and Dart); golden vectors pass in both; property-based invariants pass; currency table consumed identically by both |
| T2 | 1.2 | Rules tests for every collection and role, including negative cases; run in CI on the emulator |
| T3 | 1.3 | Functions integration tests on the emulator: idempotent replay, key reuse, version conflict, concurrent edits, duplicate journal id rejected, `seq` contiguity, invariant violations abort the transaction, refund caps and original-void block, reconciliation detects injected corruption (checks A and B); staging load test |
| T4 | 1.3 | Flutter widget tests for expense entry and settlement flows; golden UI tests for money formatting (₹1,23,456.78) |
| T5 | 1.4 | Offline tests: outbox survives app kill; retry produces no duplicates; permanent failure surfaces to user |
| T6 | 1.4 | Flutter `integration_test` on emulator/simulator against Firebase emulators for the core journey (sign in → group → expense → settle) |
| T7 | 1.4 | UPI intent manual test matrix on real devices |
| T8 | 2 | Guest portal E2E tests (Playwright) incl. expired/revoked links, session supersession, no auto-redeem on load, fragment removed before any other script; CSP verified by evaluator in CI (no `'unsafe-inline'`) |
| T9 | 2 | Storage rules tests; file-type spoofing tests |
| T10 | 3 | AI suggestion tests: never writes without confirmation; benchmark set |
| T11 | 4 | Admin audit tests: every admin callable writes `admin_audit_logs` |
| T12 | 5 | External pen test; full-scale load test of financial callables on staging; restore-from-backup drill (PITR and managed backup) |
