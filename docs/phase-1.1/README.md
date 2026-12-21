# Phase 1.1 — Backend & Firebase Foundation (plan)

| Field | Value |
|---|---|
| Status | **Approved by the owner on 2026-12-13** (decisions and outcomes in [06](06-decisions.md); ADRs 0001–0006). Nothing here is implemented yet; no Firebase resource exists or was created |
| Date | 2026-12-13 |
| Branch | `docs/phase-1.1-firebase-foundation` (from `develop` @ `2635189`); PR [#2](https://github.com/chaitanyaapatildave/GROUPMATE-/pull/2) into `develop`, merged (`57ae361`) |
| Inputs | PRD, ARCHITECTURE, DATABASE_SCHEMA, SECURITY, API_DESIGN, DEVELOPMENT_ROADMAP, PHASE_0_REVIEW, CLAUDE.md, `apps/mobile` |

**Naming note.** Since [ADR 0001](../adr/0001-phase-numbering.md) (P11-D1) the roadmap uses the owner's numbering: this work is milestone **1.1 Backend and Firebase foundation**, and the ledger core is 1.2. Elsewhere in these documents, written before the ADR, "1.2" for auth means milestone **1.3**, and "1.3"/"1.4" mean **1.4**/**1.5**.

## Documents

| # | Document | Covers (owner's task numbers) |
|---|---|---|
| 1 | [01-environments-and-console.md](01-environments-and-console.md) | Tooling review (1), environments (2), project configuration (3), FlutterFire (4), console settings and manual steps (12) |
| 2 | [02-firestore-storage-rules.md](02-firestore-storage-rules.md) | Collection review against DATABASE_SCHEMA (5), Firestore rules (6), Storage rules (7), rules tests (10) |
| 3 | [03-functions-and-emulators.md](03-functions-and-emulators.md) | Functions structure (8), Emulator Suite (9), CI |
| 4 | [04-app-check-and-auth.md](04-app-check-and-auth.md) | App Check and its authentication limits (11), auth provider prerequisites |
| 5 | [05-costs-quotas-verification.md](05-costs-quotas-verification.md) | Costs, quotas, regional availability, dependencies to verify (13) |
| 6 | [06-decisions.md](06-decisions.md) | Decisions and approvals required, proposed ADRs |

## Summary

**What exists today**
- Flutter UI shell only (`apps/mobile`): no Firebase packages, no flavors.
- No `firebase.json`, `.firebaserc`, `functions/` or `firebase/`.
- `contracts/` has only the ledger vectors; `currencies.json` and `error-codes.json` are still missing.
- No Firebase project for GROUPMATE+ exists on the signed-in account.

**Approach**
- All of Phase 1.1 is built and tested **against the Emulator Suite only**, using a `demo-` project id. Firebase never contacts real cloud resources for a `demo-` project.
- Real projects, billing and FlutterFire configuration come last, as owner-run manual steps after approval.

**Architecture gaps found** (detail in each document; all need owner decisions before they change Phase 0 documents):

| # | Gap | Where |
|---|---|---|
| G-1 | Managed Firestore backups live **in the database's own location**, so the planned "copy in `asia-south2`" needs a separate scheduled export to a bucket in `asia-south2` | 05 §3 |
| G-2 | The Auth `onUserDeleted` trigger in API_DESIGN §7.7: the 2nd-gen trigger is a **Preview** feature. The 1st-gen trigger would need a per-function region, which conflicts with CLAUDE.md's `setGlobalOptions`-only rule | 03 §2.4 |
| G-3 | Email-link sign-in now runs through **Firebase Hosting** domains (`linkDomain`), not Dynamic Links (shutdown 2027-01-11 per the current FAQ). Hosting therefore becomes a Phase 1.2 auth dependency, with minimum Auth SDK versions | 04 §3 |
| G-4 | Unspecified: who creates `users/{uid}`, and how profile changes (name, UPI ID) reach member documents. SECURITY T15 also requires "UPI ID changed" to be logged, which a direct client write cannot do | 02 §1.2 |
| G-5 | Unnamed collections: the rate-limit counter collection (API_DESIGN §10) has no name; `processed_events` has no field specification | 02 §1.2 |
| G-6 | Avatar uploads have no sanitisation design; EXIF and GPS data in selfies is a privacy risk. Receipts have a design; avatars do not | 02 §3 |
| G-7 | App identifiers: Android `com.groupmateplus.groupmate_plus` (template TODO) differs from iOS `com.groupmateplus.groupmatePlus`. These must be final before Firebase apps are registered, and they depend on Q6 (names/domains) | 01 §4 |
| G-8 | Firebase client config files are gitignored, but the flavor entry points import them, so CI and `flutter analyze` need a strategy | 01 §4.4 |
| G-9 | iOS: this machine runs Windows. iOS builds, App Attest, APNs (phone OTP) and Sign in with Apple testing need macOS and an Apple Developer account | 01 §1, 04 |
| G-10 | App Check docs now list "Firebase Authentication (Preview)" as a supported service. Phase 0 recorded it as Identity Platform-only. Needs re-verification; D-03 is unchanged either way | 04 §1.3 |
| G-11 | Runtime mismatch: local Node is 24, but the docs list Node 22 and 20 as supported for Functions (22 planned) | 03 §1 |
| G-12 | Undecided: test runner (Jest or Vitest, which CLAUDE.md defers to an ADR) and where the rules-test package lives | 03 §4 |
| G-13 | Scheduled functions create Cloud Scheduler jobs, and only a few jobs per billing account are free. Three environments × several jobs will be billed (small amount) | 05 §2 |
| G-14 | The local `gcloud` default project is an **unrelated** project. Every command must name its project explicitly | 01 §1 |

## Proposed implementation sequence (after approval)

Every step is a separate reviewable change on a feature branch. Steps 1–7 touch **no cloud resources**.

| Step | Work | Output | Cloud? |
|---|---|---|---|
| 1 | ADRs for the decisions in [06](06-decisions.md); Phase 0 documents updated where decisions change them | `docs/adr/0001…` | No |
| 2 | `contracts/currencies.json`, `contracts/error-codes.json` | Shared runtime contracts | No |
| 3 | `firebase.json` and `.firebaserc` written **by hand** (no `firebase init`), `demo-groupmate` as the default project; emulator configuration | Emulators start locally | No |
| 4 | `firebase/firestore.rules` and `storage.rules` as deny-all, with a rules-test harness and deny-all tests | Test-first rules base | No |
| 5 | Phase 1 Firestore rules per collection, with positive and negative tests; `firestore.indexes.json` with composite indexes, field overrides (exemptions) | Rules and indexes | No |
| 6 | `functions/` skeleton: `setGlobalOptions`, error mapping from contracts, auth/App Check/onboarding guards, logger with PII redaction, region-check script, unit tests. No business callables yet; those come with Phase 1.2/1.3 | Functions compile and load in the emulator | No |
| 7 | CI workflow (lint, unit tests, rules tests on emulators) | `.github/workflows/ci.yml` (pushing needs approval) | GitHub only |
| 8 | **Owner, manual:** create `dev` project → Blaze + budget alert → Firestore/Storage in `asia-south1` → register Android/iOS apps with final ids | Real dev project | **Yes** |
| 9 | Flutter flavors, `firebase_core` bootstrap, emulator wiring, FlutterFire config per flavor (generated files not committed) | App talks to emulators/dev | Dev only |
| 10 | App Check: debug provider in dev, monitor mode; Play Integrity once the app is in Play Console | Metrics only | Dev |
| 11 | Repeat step 8 for staging and prod when needed (prod before beta, not now) | | Yes |

The roadmap's ledger core (pure `functions/src/ledger` and the Dart port with golden vectors) needs no Firebase. It can run in parallel with steps 3–7 or straight after them (see P11-D1).
