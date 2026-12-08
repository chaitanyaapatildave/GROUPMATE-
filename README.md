# GROUPMATE+

> **Plan Together. Manage Together. Settle Smart.**

GROUPMATE+ is an India-first group management platform. Friends, families, roommates, office teams and event organizers manage shared expenses, settlements, bookings and deposits, tasks, polls and documents in one group workspace, ending with a clear final group report.

**Status:** Phase 0 (foundation). This repository currently contains documentation and repository configuration only. No application code exists yet.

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
├── firebase.json        # created in Phase 1
└── *.md                 # project documentation
```

Folders are created in Phase 1 by their toolchains. Rationale for deviations from the original proposal is in [ARCHITECTURE.md](ARCHITECTURE.md) §3.

## Setup (Phase 1 onward)

Nothing is runnable yet. When Phase 1 starts, a developer will need:

| Tool | Version |
|---|---|
| Git | recent |
| Flutter SDK (stable) | pinned in Phase 1 |
| Node.js | LTS (22 at time of writing) |
| Firebase CLI | latest |
| FlutterFire CLI | latest |
| Java JDK 17 | for Firebase emulators and Android builds |
| Android Studio / Xcode | for device builds (Xcode requires macOS) |

Expected commands (documented now, **not yet run**):

```powershell
npm install -g firebase-tools
```

```powershell
dart pub global activate flutterfire_cli
```

```powershell
firebase login
```

```powershell
firebase emulators:start
```

Firebase projects are created manually by the project owner. Never commit service account keys, `.env` files, `google-services.json`, `GoogleService-Info.plist` or generated `firebase_options*.dart`.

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
| [PHASE_0_REVIEW.md](PHASE_0_REVIEW.md) | Architecture review: findings, priorities, decisions pending owner approval |

## License

Not yet decided. All rights reserved until a license is chosen.
