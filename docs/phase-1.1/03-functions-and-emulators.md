# 03 — Cloud Functions structure, Emulator Suite, tests and CI

## 1. Runtime and language

| Item | Proposal | Reason |
|---|---|---|
| Generation | 2nd gen only | ARCHITECTURE §6. See §2.4 for the one Auth-trigger exception |
| Runtime | **Decided at step 6 (P11-D13, approved with modification):** Node.js 24 if Cloud Functions supports it then, otherwise Node.js 22 with a dated upgrade task before its end of life. `"engines"` and `firebase.json` name the chosen version | On 2026-12-13 the Functions docs listed Node 22 and 20 (18 deprecated). Local development uses the same version as the runtime (01 §1) |
| Language | TypeScript, `strict: true`, `noUncheckedIndexedAccess`, CommonJS output to `functions/lib/` (gitignored) | |
| Validation | `zod` with `.strict()` | CLAUDE.md |
| Region | `setGlobalOptions({ region: "asia-south1", maxInstances: <cap> })` in one module, imported first by `index.ts` | CLAUDE.md; CI check §5 |

## 2. Project structure

```
functions/
├── package.json            # engines.node = 22; scripts: build, lint, test, test:emulator
├── tsconfig.json           # strict
├── eslint.config.mjs
├── vitest.config.ts        # (if P11-D8 = Vitest)
└── src/
    ├── index.ts            # imports shared/options first, then re-exports handlers; no logic
    ├── shared/
    │   ├── options.ts      # setGlobalOptions — the ONLY place a region appears
    │   ├── errors.ts       # HttpsError factory; reasons typed from contracts/error-codes.json
    │   ├── guards.ts       # requireAuth, requireNonAnonymous, requireActiveAccount, App Check options
    │   ├── idempotency.ts  # requestHash (RFC 8785 JCS + SHA-256), record read/write inside tx
    │   ├── rate-limit.ts   # rate_limits counters (G-5a)
    │   ├── logger.ts       # structured logging with a PII redaction allowlist (no request.data dumps)
    │   ├── clock.ts        # injectable time for tests
    │   └── contracts.ts    # typed loader for currencies.json / error-codes.json
    ├── ledger/             # roadmap 1.1: pure math, no Firebase imports, ≥ 95% coverage
    └── modules/            # empty in Phase 1.1; groups/members/… arrive in 1.2/1.3
        └── <module>/{handlers.ts, service.ts, schema.ts}
```

### 2.1 Handler pipeline

As in API_DESIGN §4. Phase 1.1 delivers only the shared building blocks and their unit tests. **No placeholder callables** (CLAUDE.md rule 12).

### 2.2 Contracts at build time

`contracts/` sits outside `functions/`, and Firebase deploys `functions/` in isolation. A `prebuild` script copies `contracts/*.json` into `functions/src/generated/` (gitignored) and fails if the copy is stale in CI. The Flutter app gets the same files as assets later (1.1 ledger port).

### 2.3 Options defaults

`enforceAppCheck: true` on every callable via a shared `callable()` wrapper. `consumeAppCheckToken: true` for the three replay-protected callables (SECURITY §7). `maxInstances` is low in dev/staging (cost cap), set per environment through `defineInt` parameters, never through secrets.

### 2.4 Auth trigger `onUserDeleted` (gap G-2, decision P11-D9)

API_DESIGN §7.7 plans an Auth trigger. Current docs:
- The 2nd-gen `onUserCreated`/`onUserDeleted` (`firebase-functions/v2/identity`) are **Preview**. The page does not state whether they need Identity Platform.
- 1st-gen Auth triggers would need `.region()` on the function itself, which breaks the `setGlobalOptions`-only rule and its CI check.

Recommendation: **no Auth trigger in MVP.** Account deletion goes through `requestAccountDeletion` (already planned), which performs the pseudonymisation and then deletes the Auth user itself. The two orphan cases that remain are covered by the scheduled jobs in §2.5.

Record this in an ADR and update API_DESIGN §7.7.

### 2.5 Account clean-up jobs (single definition; 02 §1.2 and 05 §2 refer here)

An account can be orphaned in two opposite directions. Each direction gets its own job, because the safe action differs:

| | `cleanupStaleOnboarding` | `sweepOrphanProfiles` |
|---|---|---|
| Finds | Auth users **without** a `users/{uid}` profile document whose Auth `creationTime` is more than 7 days ago | `users/{uid}` profile documents whose Auth user **no longer exists** (for example, deleted in the console) |
| Source of truth | SECURITY §2: a missing profile means the account is still `ONBOARDING` (02 §1.2) | `requestAccountDeletion` is the normal path, so this catches only out-of-band deletions |
| How | Pages through Auth with Admin SDK `listUsers`, then checks each uid's profile doc | Pages through `users`, then batch-looks-up uids with Admin SDK `getUsers` |
| Action | Deletes the Auth user only. No Firestore data can exist: an `ONBOARDING` account cannot create or join a group | Runs the **same** pseudonymisation routine as `requestAccountDeletion` (shared function, not a copy): member docs → "Former member", profile data deleted. Financial records are kept (DATABASE_SCHEMA §6) |
| Never touches | Users with a profile doc; anonymous guest users (Phase 2 has its own guest sweep, SECURITY §6) | Profiles whose Auth user exists, even if disabled; suspension is not deletion |
| Schedule (proposal) | Daily | Daily |
| Idempotent | Yes: deleting an already-deleted user is a no-op | Yes: pseudonymisation is a set-to-final-state write |
| Logs | Counts only; no uids or emails in log messages | Counts only |

Both jobs process a bounded page per run and resume on the next run, so they stay within the function timeout as the user base grows.

## 3. Emulator Suite

`firebase.json` (root, hand-written; **no `firebase init`**):

| Emulator | Port | Used for |
|---|---|---|
| Auth | 9099 | Sign-in flows with fake users |
| Functions | 5001 | Callables, triggers |
| Firestore | 8080 | Data + rules |
| Storage | 9199 | Storage rules |
| Emulator UI | 4000 | Inspection |
| Hub / logging | 4400 / 4500 | — |

- `"singleProjectMode": true`. Always run with `--project demo-groupmate`, so the emulators refuse to reach any real resource.
- `firebase.json` also points `firestore.rules`/`indexes` and `storage.rules` at `firebase/`, and `functions.source` at `functions/` with `"runtime"` set to the version chosen under P11-D13 (`nodejs24` or `nodejs22`).
- Seed: `scripts/seed-emulator.ts` writes **synthetic** data only (names like "Asha (test)"). It refuses to run unless `FIRESTORE_EMULATOR_HOST` is set and the project id starts with `demo-`.
- Emulator export data (`emulator-data/`) is gitignored (already in `.gitignore`).
- App Check is not verified by the Emulator Suite in a way that matches production (not stated in the docs; to verify). App Check behaviour is therefore tested in dev with debug tokens, not in CI.

## 4. Automated tests

| Suite | Location | Runner | Needs | CI |
|---|---|---|---|---|
| Ledger unit + golden vectors + property tests | `functions/src/ledger/**/*.test.ts` | P11-D8 | Nothing | Yes |
| Shared helpers unit tests | `functions/src/shared/**/*.test.ts` | P11-D8 | Nothing | Yes |
| Firestore rules tests | `firebase/tests/firestore/` | P11-D8 + `@firebase/rules-unit-testing` | Firestore emulator | Yes |
| Storage rules tests | `firebase/tests/storage/` | same | Storage + Firestore emulators | Yes |
| Callable integration tests (from 1.2) | `functions/test/integration/` | same + Admin SDK against emulators | Auth, Functions, Firestore emulators | Yes |
| Flutter unit/widget | `apps/mobile/test/` | `flutter_test` | Nothing | Yes |

**P11-D8 test runner.** Recommendation: **Vitest**. It has native TypeScript and ESM support, needs no `ts-jest` transform layer, and its API is Jest-compatible. `@firebase/rules-unit-testing` is runner-agnostic. Jest is the more established alternative.

`firebase/tests/` is its own small npm package (own `package.json`), so the rules-test dependencies are never part of the deployed `functions/` bundle.

Run locally:

```
firebase emulators:exec --project demo-groupmate --only firestore,storage "npm --prefix firebase/tests test"
```

## 5. CI (GitHub Actions; workflow file needs approval before push)

Jobs, all without cloud credentials:
1. `functions`: `npm ci`, lint, typecheck, unit tests, contracts copy check.
2. `region-check`: a script fails if `region` appears in any `functions/src/**` file except `shared/options.ts`.
3. `rules`: Java 21 + the Node version chosen under P11-D13, `firebase emulators:exec --project demo-groupmate …` runs both rules suites.
4. `mobile`: `flutter analyze`, `flutter test` (uses `main_local.dart` + `local_emulator_options.dart`, P11-D5 option A), plus the two config checks from 01 §4.4. The demo-only `projectId` check applies to `local_emulator_options.dart`; the second check fails if a real Firebase config file is tracked.

No deploy job until Workload Identity Federation is approved (later milestone).

## 6. Dependencies to add (with reasons; versions pinned at implementation time)

| Package | Where | Why |
|---|---|---|
| `firebase-functions` | functions | Functions SDK (required) |
| `firebase-admin` | functions | Privileged Firestore/Auth access (required) |
| `zod` | functions | Input validation (CLAUDE.md stack) |
| `canonicalize` (RFC 8785) | functions | JCS for idempotency hashes and the ledger hash chain. Alternative: own implementation + test vectors; to be decided in the ledger ADR |
| `typescript`, `eslint`, `typescript-eslint` | functions (dev) | Build and lint |
| `vitest` (or `jest`) | functions, firebase/tests (dev) | Tests (P11-D8) |
| `@firebase/rules-unit-testing`, `firebase` | firebase/tests (dev) | Rules tests need the client SDK |
| `firebase-tools` | none (global CLI) | Emulators; not added as a dependency |
| `firebase_core` and later `firebase_auth`, `cloud_firestore`, `cloud_functions`, `firebase_app_check` | apps/mobile | Only from step 9, each when first used |
