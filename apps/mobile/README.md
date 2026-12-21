# GROUPMATE+ Mobile

Flutter app (Android and iOS) for GROUPMATE+, an India-first group workspace for shared expenses, settlements and planning.
*Plan Together. Manage Together. Settle Smart.*

See the root [README](../../README.md), [PRD](../../PRD.md) and [ARCHITECTURE](../../ARCHITECTURE.md) (§4 covers this app).

## Status: milestone 1.0, UI foundation

- Screens: splash, welcome/onboarding, login, sign-up and home dashboard.
- **Firebase is not connected yet.** Sign-in (Google, Apple, email link, phone OTP for India +91) arrives in milestone 1.3 ([ADR 0001](../../docs/adr/0001-phase-numbering.md); comments in `lib/` still say "Phase 1.2" for this). The login and sign-up forms only check input locally and then say that sign-in is unavailable. Nothing is sent or stored.
- The dashboard has no data layer and shows empty states only. Debug builds offer a "Preview dashboard" link on the login screen; release builds redirect `/home` to the welcome screen.

## Tech stack

- Flutter, Dart (SDK `^3.11.3`), Material 3 (light and dark themes from one colour seed)
- Navigation: `go_router`
- State: `flutter_riverpod`
- Lints: `flutter_lints`

## Project layout

```
lib/
├── main.dart          # entry point (ProviderScope)
├── app/               # MaterialApp.router, routes, flags, theme and design tokens
├── core/widgets/      # shared widgets (brand mark, text field, empty state, animations)
└── features/
    ├── onboarding/    # splash, welcome
    ├── auth/          # login, sign-up, input validators (domain)
    └── home/          # dashboard shell and tabs
test/                  # widget and unit tests
```

Features follow `data/ domain/ application/ presentation/`; a feature imports only `core/` and other features' `domain/`.

## Setup

Requires the Flutter stable SDK and, for Android, the Android SDK. From `apps/mobile`:

```
flutter pub get
```

## Run

```
flutter devices
flutter run                 # default device
flutter run -d <device-id>  # a specific device
```

## Test and analyze

```
flutter analyze
flutter test
```

## Not in Git

`android/local.properties`, `.gradle/`, `build/`, `.dart_tool/`, generated plugin registrants, signing keys (`key.properties`, `*.jks`, `*.keystore`) and, when added, generated Firebase config files (`google-services.json`, `GoogleService-Info.plist`, `firebase_options*.dart`). The hand-written, emulator-only `lib/app/firebase/local_emulator_options.dart` (demo values only) will be committed when Firebase is added ([ADR 0002](../../docs/adr/0002-emulator-only-client-config.md)).
