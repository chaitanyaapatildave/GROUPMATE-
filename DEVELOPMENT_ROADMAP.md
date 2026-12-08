# GROUPMATE+ — Development Roadmap

| Field | Value |
|---|---|
| Status | Draft v0.1 (Phase 0) |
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
- [ ] Owner review and approval of all documents
- [ ] Initial commit (only after approval)
- [ ] Resolve blocking open questions: region (PRD Q1), project names, domains

**Exit gate:** documents approved; open questions Q1 and Q6 answered or consciously deferred.

## Phase 1 — MVP (mobile ledger)

Split into milestones so each can be reviewed independently.

### 1.0 Tooling and environments
- Owner creates Firebase projects `dev` / `staging` / `prod` (manually) and confirms region.
- `firebase init` for Firestore, Functions (TypeScript), Storage, Emulators; `firebase.json` at root.
- `flutter create` in `apps/mobile` with flavors; FlutterFire configuration per flavor (generated config files not committed).
- CI (GitHub Actions): lint, format check, unit tests, rules tests on emulator; Workload Identity Federation for deploys (no JSON keys).
- ADRs: Riverpod codegen yes/no, Drift outbox design, rules helper conventions.

### 1.1 Ledger core (no UI)
- `functions/src/ledger`: money, allocation primitive, four split types, multi-payer, refund sign, simplification.
- Dart port in `apps/mobile/lib/core/money` + `features/expenses/domain`.
- Golden vectors in `tests/contracts/ledger/`, run by **both** test suites.
- Property-based tests: Σ shares = total, Σ net = 0, determinism under input reordering.

### 1.2 Auth, profile, groups, members, invitations
- Phone OTP (+91), Google, Apple (iOS). Profile screen.
- `createGroup`, members, placeholder members, `MEMBER`/`CLAIM` invitations, roles.
- Firestore rules + rules tests for users, groups, members, invitations.

### 1.3 Expenses, balances, settlements
- `createExpense` / `updateExpense` / `voidExpense` with revisions, idempotency, versions.
- Balances screen, settlement plan, settlement record/confirm/reject/cancel/reverse.
- UPI intent launch with fallback "copy UPI ID and amount"; test matrix across major UPI apps (PRD A4).
- Activity feed. `reconcileBalances` job.

### 1.4 Offline and hardening
- Drift outbox and drafts; sync status UI; conflict UI for `VERSION_CONFLICT`.
- App Check enforced in staging; Crashlytics; performance budgets.
- Account deletion flow.
- Internal alpha on test devices (dev project), then closed beta (staging).

**Exit gate:** all Phase 1 testing milestones pass (below); closed beta with ≥ 10 real groups for ≥ 2 weeks; zero reconciliation mismatches; security checklist complete.

## Phase 2 — Collaboration

- Multi-currency expenses (manual locked rate) — UI enabling schema already in place.
- Guest Web Portal (Next.js): `GUEST` invitations, anonymous auth binding, view balances, record/confirm own settlements.
- Tasks, polls, bookings (deposits, refundable amounts, linked expenses/refunds).
- Documents and receipt attachments (Storage rules, magic-byte check).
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
| T1 | 1.1 | Ledger unit tests ≥ 95% line coverage (TS and Dart); golden vectors pass in both; property-based invariants pass |
| T2 | 1.2 | Rules tests for every collection and role, including negative cases; run in CI on the emulator |
| T3 | 1.3 | Functions integration tests on the emulator: idempotent replay, key reuse, version conflict, concurrent edits, invariant violations abort the transaction |
| T4 | 1.3 | Flutter widget tests for expense entry and settlement flows; golden UI tests for money formatting (₹1,23,456.78) |
| T5 | 1.4 | Offline tests: outbox survives app kill; retry produces no duplicates; permanent failure surfaces to user |
| T6 | 1.4 | Flutter `integration_test` on emulator/simulator against Firebase emulators for the core journey (sign in → group → expense → settle) |
| T7 | 1.4 | UPI intent manual test matrix on real devices |
| T8 | 2 | Guest portal E2E tests (Playwright) incl. expired/revoked links; CSP verified |
| T9 | 2 | Storage rules tests; file-type spoofing tests |
| T10 | 3 | AI suggestion tests: never writes without confirmation; benchmark set |
| T11 | 4 | Admin audit tests: every admin callable writes `admin_audit_logs` |
| T12 | 5 | External pen test; load test of financial callables on staging; restore-from-backup drill |
