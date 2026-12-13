# GROUPMATE+

> **Plan Together. Manage Together. Settle Smart.**

GROUPMATE+ is an India-first group management platform. Friends, families, roommates, office teams and event organizers manage shared expenses, settlements, bookings and deposits, tasks, polls and documents in one group workspace, ending with a clear final group report.

**Status:** Phase 1 ([DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md); numbering per [ADR 0001](docs/adr/0001-phase-numbering.md)).

- **Milestone 1.0, Mobile UI foundation — done.** The Flutter app in [`apps/mobile`](apps/mobile/README.md) (Android and iOS) has the splash, welcome, login, sign-up and home dashboard screens. It runs on a device or emulator, but it has no backend: sign-in buttons are disabled, forms only validate input locally, nothing is sent or stored, and the dashboard shows empty states.
- **Milestone 1.1, Backend and Firebase foundation — in progress, local only.** The plan is in [docs/phase-1.1/](docs/phase-1.1/README.md) and the decisions in [docs/adr/](docs/adr/). Done so far: shared contracts (`contracts/`), the emulator-only `firebase.json` and `.firebaserc` (`demo-groupmate`), and Firestore and Storage security rules with emulator tests (`firebase/`). There is no `functions/` folder yet, no Firebase integration in the app, and no Firebase project or other cloud resource has been created.
- The guest web portal and admin panel do not exist yet (Phases 2 and 4).

## Platforms

| Platform | Purpose | Location (Phase 1+) |
|---|---|---|
| Android & iOS app | Main app for group members | `apps/mobile` |
| Guest Web Portal | Link-based access for people without the app | `apps/guest_web` |
| Admin Web Panel | Internal support and operations | `apps/admin_web` |
| Cloud Functions | All financial and privileged server logic | `functions` |

## Technology stack

- **Mobile:** Flutter, Dart, Material Design 3, Riverpod, GoRouter, Drift (SQLite) for the offline outbox.
- **Web:** Next.js, TypeScript (static export on Firebase Hosting).
- **Backend:** Firebase Authentication, Cloud Firestore, Cloud Storage, Cloud Functions (TypeScript), Cloud Messaging, App Check. Region `asia-south1`.
- **Tooling:** Git, GitHub, Visual Studio Code, Claude Code, Firebase Emulator Suite.

Architecture: modular monolith, feature-based modules, server-authoritative ledger with integer minor-unit money. See [ARCHITECTURE.md](ARCHITECTURE.md).

## Repository structure (target)

```
GROUPMATE-PLUS/
├── apps/
│   ├── mobile/          # Flutter app
│   ├── guest_web/       # Next.js guest portal
│   └── admin_web/       # Next.js admin panel
├── functions/           # Cloud Functions (TypeScript); src/ledger is pure money math
├── firebase/            # firestore.rules, storage.rules, indexes, rules tests
├── contracts/           # currencies.json, error-codes.json, ledger-vectors/ (shared by all apps)
├── tests/
│   └── e2e/
├── scripts/             # dev tooling only
├── docs/                # ADRs and diagrams
├── firebase.json        # written by hand in milestone 1.1 (not yet)
└── *.md                 # project documentation
```

Only `apps/mobile/`, `contracts/` and `docs/` exist today; the other folders are created by their milestones. Rationale for deviations from the original proposal is in [ARCHITECTURE.md](ARCHITECTURE.md) §3.

## Setup

### Mobile app (runs today)

| Tool | Version |
|---|---|
| Git | recent |
| Flutter SDK (stable) | 3.41.5 used so far (Dart SDK constraint `^3.11.3` in `apps/mobile/pubspec.yaml`) |
| Android Studio with the Android SDK | for Android builds; Flutter uses its bundled JDK unless `flutter config --jdk-dir` is set |
| JDK | 17 or newer for Android builds (see Java below) |
| Xcode | for iOS builds (requires macOS) |

From `apps/mobile` (details in [apps/mobile/README.md](apps/mobile/README.md)):

```powershell
flutter pub get
```

```powershell
flutter run
```

```powershell
flutter analyze
```

```powershell
flutter test
```

### Backend tooling (milestone 1.1; not needed yet)

| Tool | Version |
|---|---|
| Node.js | LTS: 24 if Cloud Functions supports it when the functions skeleton is built, otherwise 22 (P11-D13) |
| Firebase CLI | latest (15.37.0 checked) |
| FlutterFire CLI | latest (1.5.0 checked) |
| JDK | 21 or newer for the Firebase Emulator Suite (see Java below) |

```powershell
npm install -g firebase-tools
```

```powershell
dart pub global activate flutterfire_cli
```

Once milestone 1.1 adds `firebase.json`, the emulators run against the demo project, which needs no sign-in and never contacts real services: `firebase emulators:start --project demo-groupmate`. `firebase login` and `flutterfire configure` are needed only after the owner creates the real `dev` project (milestone 1.1 step 8).

### Java

| Where | Requirement | Why |
|---|---|---|
| Android builds (local) | JDK **17 or newer** to run Gradle; the app compiles to Java 17 bytecode | `apps/mobile/android/app/build.gradle.kts` sets `sourceCompatibility`, `targetCompatibility` and `jvmTarget` to 17; Android Gradle Plugin 8.11.1 with Gradle 8.14 needs JDK 17+ |
| Firebase Emulator Suite (local) | JDK **21 or newer** | Firebase CLI 15.37.0 refuses to start the emulators on Java below 21 |
| CI (planned, [docs/phase-1.1/03](docs/phase-1.1/03-functions-and-emulators.md) §5) | JDK **21** for the rules-test job; none for the Flutter analyze/test job | Rules tests run on the emulators. `flutter analyze` and `flutter test` do not use Java. A future Android build job can use the same JDK 21 |

One JDK 21 therefore covers everything; the Java 17 setting in the Android project is a bytecode target and is not changed.

Firebase projects are created manually by the project owner. Never commit service account keys, `.env` files, `google-services.json`, `GoogleService-Info.plist` or generated `firebase_options*.dart`. The only committed Firebase client config will be the hand-written, emulator-only `local_emulator_options.dart` ([ADR 0002](docs/adr/0002-emulator-only-client-config.md)).

## Development workflow

1. Read [CLAUDE.md](CLAUDE.md) and the current phase in [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md).
2. Create a branch: `feat/<short-description>`.
3. Develop against the Firebase Emulator Suite, never against production.
4. Run tests locally (ledger, rules, functions, Flutter).
5. Open a PR using Conventional Commit titles; include tests run and security impact.
6. CI must pass; at least one review for rules/functions/ledger changes.

## Documentation index

| Document | Contents |
|---|---|
| [PRD.md](PRD.md) | Product vision, audience, features, MVP scope, NFRs, metrics, competitor analysis, assumptions |
| [ARCHITECTURE.md](ARCHITECTURE.md) | System, Flutter, Next.js and Firebase architecture; data flow; offline strategy; modules |
| [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) | Firestore collections, fields, relationships, ledger arithmetic, indexes, examples |
| [SECURITY.md](SECURITY.md) | Auth, RBAC, rules strategy, storage, guest tokens, App Check, privacy, threat model |
| [API_DESIGN.md](API_DESIGN.md) | Callable functions, validation, errors, idempotency, examples |
| [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md) | Phases 0–5 and testing milestones |
| [CLAUDE.md](CLAUDE.md) | Rules and conventions for Claude Code sessions and contributors |
| [PHASE_0_REVIEW.md](PHASE_0_REVIEW.md) | Architecture review: findings, priorities and the owner decision log D-01 … D-06 |
| [docs/phase-1.1/](docs/phase-1.1/README.md) | Milestone 1.1 plan: environments, rules, functions, emulators, App Check, costs, decisions |
| [docs/adr/](docs/adr/) | Architecture decision records (0001–0006) |

## License

Not yet decided. All rights reserved until a license is chosen.
