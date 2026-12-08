# CLAUDE.md — Instructions for Claude Code sessions

## Project context

GROUPMATE+ is an India-first group workspace: expense ledger, settlements, bookings, tasks, polls, documents and reports for friends, families, roommates, office teams and event organizers. Tagline: *Plan Together. Manage Together. Settle Smart.*

Read before working: [PRD.md](PRD.md) (scope), [ARCHITECTURE.md](ARCHITECTURE.md) (structure), [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) (data + ledger math), [SECURITY.md](SECURITY.md), [API_DESIGN.md](API_DESIGN.md), [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md) (current phase).

**Current phase: Phase 0 complete, awaiting owner approval. Do not start Phase 1 work until the owner approves it in chat.**

## Technology stack

- Mobile: Flutter, Dart, Material 3, Riverpod, GoRouter, Drift (outbox/drafts only), freezed/json_serializable.
- Web: Next.js + TypeScript, static export, two separate apps (`apps/guest_web`, `apps/admin_web`).
- Backend: Firebase Auth, Firestore, Storage, Cloud Functions (2nd gen, TypeScript, Node LTS), FCM, App Check. Region `asia-south1`.
- Validation: `zod` in functions.
- Tests: `flutter_test`, `integration_test`, Jest/Vitest for functions (decide in Phase 1 ADR), `@firebase/rules-unit-testing`, Playwright (Phase 2).

## Non-negotiable rules

1. **Money is integer minor units** (`amountMinor`, paise). Never `double`/`float`/`Number` decimals for money. TS ledger math uses `BigInt` for intermediate products.
2. **Clients never write financial documents.** Expenses, refunds, settlements, balances, revisions, activity logs, invitations: Cloud Functions only. Rules must deny client writes.
3. **Ledger math lives in the pure `ledger/` module** (TS) and `domain` (Dart), with no Firebase imports. Any change to split/rounding behaviour must update `tests/contracts/ledger/` golden vectors and pass in **both** languages.
4. **Invariants:** Σ payers = Σ allocations = amount; Σ group net = 0. Assert them in the transaction.
5. **Idempotency:** every mutating callable requires `requestId`; write the idempotency record in the same transaction.
6. **No hard deletes of financial data.** Void/cancel/reverse with a reason; write revisions/events.
7. **A UPI link click is never proof of payment.** Only receiver confirmation changes balances.
8. **No secrets in code or Git.** No service-account JSON, no API keys, no `.env` with values. Firebase client config files are gitignored. Server secrets via Secret Manager (`defineSecret`).
9. **No PII in logs** (phone, email, names, UPI IDs, tokens, notes).
10. **Do not create or modify cloud resources** (Firebase projects, deploys) unless the owner explicitly asks in chat.
11. **Do not add dependencies without stating why** in the PR/commit description. Prefer the standard library and existing packages.
12. Do not build placeholder/fake production features. Unfinished work stays behind a flag or out of the build.

## Architecture rules

- Feature-based folders: `features/<name>/{data,domain,application,presentation}`.
- A feature may import `core/` and another feature's `domain/` only.
- Widgets → Riverpod providers → repositories (interfaces in `domain`, implementations in `data`).
- Functions handlers follow the pipeline in [API_DESIGN.md](API_DESIGN.md) §4: auth → validate → rate limit → transaction (idempotency → role → version → ledger → invariants → writes).
- Web apps call callables; they do not compute money and do not use the Admin SDK.

## Naming conventions

| Context | Convention |
|---|---|
| Dart files | `snake_case.dart` |
| Dart types / members | `PascalCase` / `camelCase` |
| TS files | `kebab-case.ts`; React components `PascalCase.tsx` |
| TS types / functions | `PascalCase` / `camelCase` |
| Firestore collections | `snake_case` plural (`activity_logs`) |
| Firestore fields | `camelCase`; money `*Minor`; timestamps `*At`; dates `*On`; ids `*Id`/`*Uid` |
| Enum values | `SCREAMING_SNAKE_CASE` strings |
| Callables | `verbNoun` (`createExpense`) |
| Error reasons | `SCREAMING_SNAKE_CASE` (`VERSION_CONFLICT`) |
| Branches | `feat/<short-desc>`, `fix/...`, `docs/...`, `chore/...`, `test/...` |

## Security rules for every change

Checklist when touching rules, functions, auth or storage:
- [ ] Rules still deny-by-default; new collection has explicit rules **and** rules tests (positive + negative).
- [ ] Callable checks auth, App Check, role (inside transaction), input (`zod.strict()`), rate limit.
- [ ] Financial callable: idempotency, `expectedVersion` where editing, invariants asserted, revision/event + activity log written.
- [ ] No PII in logs; no secrets; no new public Storage access.
- [ ] Guest access paths re-checked against expiry and revocation.

## Git conventions

- Default branch `main`. Work on feature branches.
- **Never commit, push, create branches on the remote, or change remotes without the owner's explicit approval.** Show the proposed changes (diff/summary) first.
- Conventional Commits: `feat(expenses): add percentage split`, `fix(rules): deny guest invitation reads`, `docs: ...`, `test: ...`, `chore: ...`.
- One logical change per commit. Never commit generated Firebase config, keystores, `.env` files or emulator data.
- PRs describe: what, why, tests run (actually run), security impact, new dependencies and why.

## Testing requirements

- Ledger: ≥ 95% line coverage; golden vectors in both languages; property-based invariants.
- Every Firestore/Storage rule: emulator tests including denial cases.
- Every callable: emulator integration tests for success, validation failure, permission failure, idempotent replay, and (financial) version conflict.
- UI: widget tests for money entry and display; `integration_test` for the core journey.
- **Never claim a test passed unless it was actually run in this session**, and report failures with their output.

## Instructions for future sessions

1. Start by reading this file and the current phase in [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md).
2. Inspect `git status` before editing. Do not overwrite user files without reading them.
3. Keep documentation consistent: if a change affects schema, API, security or architecture, update the corresponding document in the same change.
4. Record significant decisions as ADRs in `docs/adr/NNNN-title.md`.
5. When something is ambiguous and affects money, security or privacy, stop and ask the owner.
6. Stop at the end of each phase/milestone and wait for approval.
