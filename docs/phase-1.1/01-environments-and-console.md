# 01 — Environments, project configuration, FlutterFire, console steps

## 1. Current tooling (inspected 2026-12-13, read-only)

| Tool | Found | Assessment |
|---|---|---|
| Firebase CLI | 15.37.0 | Current major; supports the Emulator Suite and `demo-` projects |
| FlutterFire CLI | 1.5.0, installed via `dart pub global`. Pub cache is relocated: user variable `PUB_CACHE=D:\Pub\Cache`, and `D:\Pub\Cache\bin` is on the user `PATH`. `flutterfire --version` resolves to `D:\Pub\Cache\bin\flutterfire.bat` (re-checked 2026-12-13) | Ready. Shells opened before the `PATH` change (including some IDE terminals) may not see it until restarted. A stale default cache also exists at `%LOCALAPPDATA%\Pub\Cache\bin`; it is not on `PATH` and is not used. Fallback: `dart pub global run flutterfire_cli:flutterfire` |
| Node.js / npm | 24.14.0 / 11.19.1 | Functions runtime per P11-D13 (03 §1): Node 24 if Cloud Functions supports it when the skeleton is built, which matches this machine; otherwise Node 22, installed side by side (e.g. `fnm`/`nvm-windows`) so the emulator runs the deployed runtime version |
| Java | 21.0.10 LTS on `PATH`; Flutter's Android builds use Android Studio's bundled JDK 21.0.9 | Meets both needs: Firebase CLI 15.37.0 requires Java 21+ for the emulators (`MIN_SUPPORTED_JAVA_MAJOR_VERSION = 21`, re-checked 2026-12-13), and the Android build needs JDK 17+ (the app targets Java 17 bytecode) |
| gcloud SDK | 582.0.0 | **Default project is set to an unrelated project.** Every `gcloud`/`firebase` command in this project must pass `--project` explicitly; never rely on the default |
| Flutter / Dart | 3.41.5 / 3.11.3 | Matches `apps/mobile` |
| Firebase login | Signed in (account not recorded here) | Read-only `firebase projects:list` shows **no GROUPMATE+ project**; the two listed projects belong to other work and must never be targeted |
| Emulator binaries | Only `cloud-firestore-emulator-v1.22.0.jar` cached | Other emulators download on first start (needs network once) |
| macOS / Xcode | None (Windows host) | iOS build, App Attest, APNs and Apple sign-in cannot be built or tested here (gap G-9) |
| Repo Firebase files | None (`firebase.json`, `.firebaserc`, `functions/`, `firebase/` absent) | Greenfield |

## 2. Environment strategy

| Env | Firebase project | Billing | Purpose | Data | App Check |
|---|---|---|---|---|---|
| **local** | `demo-groupmate` (emulators only; the `demo-` prefix means no real resources can ever be reached) | None | Daily development, all automated tests, CI | Synthetic seed data only | Not enforced (emulators); debug provider |
| **dev** | e.g. `groupmate-plus-dev` (id TBD, Q6) | Blaze with tight budget alert | Shared integration on test devices; first real auth providers | Synthetic + team test accounts | Monitor-only, debug tokens |
| **staging** | e.g. `groupmate-plus-staging` | Blaze, budget alert | Release candidates; closed beta (roadmap 1.4) | Beta testers' real data | **Enforced** |
| **prod** | e.g. `groupmate-plus-prod` | Blaze, budget alerts at several thresholds | Production | Real data; PITR + backups | Enforced |

Principles:
- **One Firebase project per environment.** Nothing is shared across environments: separate Auth user pools, databases, buckets and API keys.
- **Same region everywhere** (`asia-south1`, D-01), so dev behaves like prod. The Firestore and Storage location is permanent.
- **Create late.** Only `dev` is needed for Phase 1.2 (auth). Staging is needed before the closed beta, prod before public release. Nothing is needed for Phase 1.1 itself.
- **Project ids are permanent and globally unique.** Pick them together with Q6 (product name/domain). Display names can change later.
- **Google Analytics:** off for `dev`/`staging` when creating them. For prod, decide with the privacy review (SECURITY §9: no advertising id, consent mode). It can be enabled later.
- **Default alias = demo.** `.firebaserc` maps `default` → `demo-groupmate`, so a bare `firebase deploy` can only ever target the demo project and fails. Real projects get explicit aliases (`dev`, `staging`, `prod`) that must be named on every command.
- **Deploys:** nobody deploys to staging or prod from a laptop. CI deploys through Workload Identity Federation (SECURITY §8), set up later and only with approval. Dev deploys from a laptop are allowed only with an explicit `--project dev`.

## 3. Firebase project configuration (to be applied by the owner per project)

| Setting | Value | Reversible? |
|---|---|---|
| Plan | Blaze (required for Functions, Storage, SMS, backups; see 05) | Can downgrade, but this breaks Functions and Storage |
| Budget alerts | Per project, at 50/90/100% of a small monthly budget (amounts in 05 §4). Alerts notify only and **do not cap spending** | Yes |
| Firestore | `(default)` database, **Native mode, Standard edition, `asia-south1`** | **Location: no** |
| Firestore TTL policies | `idempotency_keys.expiresAt`, `processed_events.expiresAt`, `rate_limits.expiresAt` (G-5), later `notifications.expiresAt` | Yes |
| PITR | prod only (7 days) | Yes |
| Scheduled backups | prod: daily, retention 35 days (max 14 weeks). Copy to `asia-south2` needs a separate export job (gap G-1) | Yes |
| Storage | Default bucket in **`asia-south1`** (Blaze required; this region is outside the no-cost regions, 05 §2) | **Location: no** |
| Functions | 2nd gen, region from `setGlobalOptions` only, Node 24 or 22 (P11-D13) | Yes |
| Authentication | Providers enabled in Phase 1.2 (04 §3). SMS region policy: **allowlist, `IN` only** before phone auth is enabled | Yes |
| Authorized domains | Default `PROJECT_ID.firebaseapp.com`/`web.app` only until a custom domain exists | Yes |
| Hosting | Needed in Phase 1.2 for email-link sign-in (04 §3), and later for guest and admin sites | Yes |
| App Check | Register each app; providers per 04 §1; enforcement per environment table above | Yes |
| API keys (Cloud Console) | Restrict each auto-created key: Android key to package name + SHA-256, iOS key to bundle id, and to the Firebase APIs actually used. Phone-auth reCAPTCHA fallback needs the key usable for `PROJECT_ID.firebaseapp.com` (04 §3) | Yes |
| IAM | Owner is the only Owner. No service-account keys. CI uses Workload Identity Federation later | Yes |

## 4. FlutterFire configuration plan (Android + iOS)

### 4.1 Final application identifiers (decision P11-D4)

Today the Android `applicationId` is `com.groupmateplus.groupmate_plus` (template TODO) and the iOS bundle id is `com.groupmateplus.groupmatePlus`. Store ids are **permanent** once published, and Firebase app registrations and OAuth clients are tied to them. Recommendation: one reverse-domain id based on a domain the owner controls (Q6). For example, with a hypothetical domain:

| Flavor | Android `applicationId` | iOS bundle id | Firebase project |
|---|---|---|---|
| dev | `<base>.dev` | `<base>.dev` | dev |
| staging | `<base>.staging` | `<base>.staging` | staging |
| prod | `<base>` | `<base>` | prod |

Distinct ids per flavor let all three install side by side on one device.

### 4.2 Flutter flavors

- Android: `productFlavors { dev; staging; prod }` with `applicationIdSuffix`, plus per-flavor `google-services.json` under `android/app/src/<flavor>/`.
- iOS: build configurations `Debug-dev`/`Release-dev`/…, one scheme per flavor, and a build phase that copies `ios/config/<flavor>/GoogleService-Info.plist`. This needs macOS (G-9).
- Dart entry points `lib/main_dev.dart`, `main_staging.dart`, `main_prod.dart` → a shared `bootstrap(Flavor)`. Each entry point imports its flavor's `firebase_options_<flavor>.dart`.
- Run: `flutter run --flavor dev -t lib/main_dev.dart`.

### 4.3 Commands (run by the owner after the project exists; verify flags with `flutterfire configure --help` first)

```
flutterfire configure --project=<dev-project-id> --platforms=android,ios \
  --android-package-name=<base>.dev --ios-bundle-id=<base>.dev \
  --out=lib/app/firebase/firebase_options_dev.dart \
  --android-out=android/app/src/dev/google-services.json \
  --ios-out=ios/config/dev/GoogleService-Info.plist
```

`flutterfire configure` **registers apps in the Firebase project**, which is a cloud change, so it runs only with approval. It also edits Gradle files to add the `google-services` plugin, and those edits are reviewed before commit. It never runs against `demo-groupmate`.

### 4.4 Generated config and CI (decision P11-D5)

`firebase_options*.dart`, `google-services.json` and `GoogleService-Info.plist` are gitignored (root `.gitignore`). They are identifiers, not secrets, but they are kept out of Git per SECURITY §8. Consequence: the flavor entry points do not compile in CI unless the files exist. Options:

| Option | Pros | Cons |
|---|---|---|
| **A (recommended).** Commit a hand-written `lib/app/firebase/local_emulator_options.dart` containing only **emulator demo values** (`projectId: demo-groupmate`, placeholder app ids). CI and tests use `main_local.dart`. Real flavor files are generated on developer machines and in release CI from repository secrets | No real identifiers in Git; CI analyzes and tests everything; emulator-first | Release CI needs the real files injected later |
| B. Commit the real generated files | Simplest | Reverses a Phase 0 decision (ADR needed); dev/staging/prod ids in Git |
| C. Exclude flavor entry points from analysis in CI | No new files | Blind spot in CI |

The emulator demo values in option A are not real Firebase configuration: the emulators accept any value for a `demo-` project. Nothing is invented for real projects.

**Why the file is not named `firebase_options_local.dart`.** The root `.gitignore` ignores `firebase_options*.dart` (checked with `git check-ignore`), so a file with that name could never be committed. Two ways to fix that:
- (a) Add a `.gitignore` exception for one file.
- (b) Use a name outside the pattern.

Option (b) is proposed: `local_emulator_options.dart` is not matched by any ignore rule (checked), and the `firebase_options*.dart` rule that protects the generated real configs stays exactly as it is, with no exceptions.

Safeguards, implemented with step 9:
- The file is hand-written, never generated by `flutterfire configure`.
- A CI check fails if its `projectId` does not start with `demo-`.
- A second CI check fails if any `firebase_options*.dart`, `google-services.json` or `GoogleService-Info.plist` is ever tracked.

### 4.5 Emulator connection from a physical Android device

The owner tests on a physical device (SM A546E). A physical device cannot reach `localhost` on the PC. Use `adb reverse tcp:<port> tcp:<port>` for each emulator port, then connect to `127.0.0.1`. Android emulators use `10.0.2.2`. Emulator use is switched on with `--dart-define=USE_EMULATORS=true` and **only in local/dev builds**; release builds assert it is off. Android blocks cleartext HTTP by default, so a **debug-only** `network_security_config` allowing `127.0.0.1`/`10.0.2.2` is needed for the emulators.

## 5. Manual console steps (owner only, in order; none happen in Phase 1.1 without approval)

| # | Step | Needed for | Prerequisites |
|---|---|---|---|
| M1 | Decide product/project names and domain (Q6) and final app ids (P11-D4) | Everything below | — |
| M2 | Create Firebase project `dev`; Google Analytics off | 1.2 | Google account |
| M3 | Upgrade `dev` to Blaze; create budget + alerts | Functions, Storage | Billing account (card) |
| M4 | Create Firestore `(default)` in `asia-south1`, Native, Standard edition, **production mode** (deny-all rules) | Data | M3 |
| M5 | Create default Storage bucket in `asia-south1` | Storage | M3 |
| M6 | Register Android app (dev id) + add debug SHA-1 and SHA-256; register iOS app (dev id) | FlutterFire, Google/phone sign-in | M1 |
| M7 | Restrict API keys (Cloud Console) | Hardening | M6 |
| M8 | App Check: register apps, add debug tokens (never committed), keep monitor mode | 04 | M6 |
| M9 | Authentication (Phase 1.2): SMS region policy allowlist `IN` **first**, then providers (Google; email link; phone; Apple once an Apple Developer account exists) | 1.2 | M6, Hosting (M10), Apple account |
| M10 | Enable Hosting (default site) for the email-link domain | 1.2 email link | M2 |
| M11 | TTL policies on the collections listed in §3. The three Phase 1 policies are declared in `firebase/firestore.indexes.json` (`"ttl": true` field overrides) and are applied by the first `firebase deploy --only firestore:indexes` to a real project; no console step. `notifications.expiresAt` is added with Phase 2. Confirm TTL is offered in `asia-south1` first (05 §3, §5) | Cost/cleanup | M4; first deploy of functions that write them |
| M12 | Play Console app + Play Integrity linking | App Check (Android, non-debug) | Play developer account (one-time fee) |
| M13 | Apple Developer Program, App Attest capability, APNs key uploaded to Firebase | iOS App Check, phone OTP, Apple sign-in | Apple account (annual fee), macOS |
| M14 | Staging/prod: repeat M2–M13; prod adds PITR, scheduled backups, export job to `asia-south2` | Beta/launch | Later phases |
