# 04 — App Check, authentication prerequisites and limitations

## 1. App Check

### 1.1 Providers and prerequisites

| Platform | Provider | Prerequisites | Limits (official docs, read 2026-12-13) |
|---|---|---|---|
| Android | Play Integrity | App in Play Console linked to the Cloud project; SHA-256 registered. Sideloaded/debug builds do **not** pass → debug provider in local/dev | Standard tier **10,000 calls/day** per project. Each App Check token is cached for its TTL, so calls scale with active devices × refreshes, not with requests. Request a higher tier before beta if needed |
| iOS | App Attest (DeviceCheck fallback for old OS) | Apple Developer Program; App Attest capability with **production** environment. App Check "doesn't accept tokens generated in the App Attest sandbox" | Subject to Apple's quotas; Apple recommends gradual onboarding for large user bases |
| Web (Phase 2) | reCAPTCHA Enterprise | Cloud project with reCAPTCHA Enterprise | **10,000 assessments/month at no cost**, billed beyond that. Each limited-use token costs one assessment (SECURITY §7) |
| Local/dev/CI | Debug provider | Debug tokens registered in the console per developer device | Debug tokens are **secrets**: never committed, revoked when a device leaves the team |

### 1.2 Enforcement plan

| Service | local | dev | staging | prod |
|---|---|---|---|---|
| Callables (`enforceAppCheck: true` in code) | n/a (emulator) | enforced (debug tokens) | enforced | enforced |
| Firestore | n/a | monitor only | **enforced** | enforced |
| Storage | n/a | monitor only | enforced | enforced |

- Before switching any service to enforced, check the App Check metrics page for unverified traffic.
- Enforcement is per project and immediate. It rejects old app versions that do not send tokens, so App Check ships in the app **before** enforcement is turned on.
- Admin SDK traffic (Functions) bypasses App Check and rules; Functions code enforces authorization itself.

### 1.3 Limitations relevant to authentication

- **Phase 0 (D-03) position:** App Check enforcement for the Firebase Authentication API needs Identity Platform, so it is not used. Compensating controls: SMS region allowlist, Firebase Auth's IP quotas, 3,000 SMS/day cap, budget alerts.
- **New finding (G-10):** the current App Check overview lists "Firebase Authentication (Preview)" as a supported service, and the provider pages mention Authentication in their enforcement sections. They do not say whether this works on the standard tier. **To verify** in the console of the dev project (Authentication → Settings, or App Check → APIs) before Phase 1.2.
  - If it works on standard Auth and is stable, it strengthens SMS-pumping protection without Identity Platform, so D-03 stays unchanged.
  - If it is Identity Platform-only, nothing changes.
  - Preview features are not relied on for production security in either case.
- App Check is **not authentication**. It reduces abuse from non-genuine clients; every authorization check stays (SECURITY §7).
- Anonymous Auth (guest web, Phase 2) can mint uids freely. App Check on Functions is the main brake there (SECURITY §6).

## 2. Phone OTP prerequisites (India only, D-02)

- **Order matters:** set the SMS region policy to **allowlist `IN`** before enabling the phone provider. New projects default to no regions; keep it that way until then.
- Android: SHA-1 **and** SHA-256 of every signing key (debug, upload, Play app signing) registered. Play Integrity is used for app verification (Auth SDK ≥ 21.2.0). It runs on a Google-owned project and does not consume our Play Integrity quota. Fallback is a reCAPTCHA flow, which needs the API key usable for `PROJECT_ID.firebaseapp.com` and an Activity.
- iOS: APNs authentication key uploaded to Firebase, push notifications and background modes (remote notifications) enabled. Phone sign-in works only on **real devices**. Needs macOS + Apple Developer (G-9).
- Test phone numbers (console "phone numbers for testing") for dev. They never send SMS and cost nothing. Use fictional numbers only.

## 3. Email-link (passwordless) prerequisites — gap G-3

Official docs (read 2026-12-13):
- The Dynamic Links-based flow is being retired. The current Dynamic Links FAQ gives **2027-01-11** as the shutdown date (the older auth guide says 2025-08-25; the FAQ is newer).
- The new flow "uses Firebase Hosting domains when creating and sending a link", with Android Auth SDK **≥ 23.2.0** and iOS SDK **≥ 11.8.0**.
- `ActionCodeSettings.linkDomain` picks a custom Hosting link domain. Otherwise the default domain is used (`PROJECT_ID.firebaseapp.com`). `dynamicLinkDomain` is deprecated.

Consequences for Phase 1.2:
- Firebase Hosting must be set up in each project (default site is enough), so Hosting moves from Phase 2 to a 1.2 dependency.
- App Links / Universal Links must verify on that Hosting domain. Firebase serves the association files for its Hosting domains; whether a custom domain is needed for branding is decided with Q6.
- Keep the email + password fallback noted in SECURITY §2 as plan B if link delivery proves unreliable on Indian OEM Android builds (test on several brands).
- SECURITY §2's "verify the mobile email-link flow after the Dynamic Links shutdown" can be updated with these facts (doc update with P11-D10).

## 4. Google and Apple sign-in prerequisites

| Provider | Needs |
|---|---|
| Google | SHA-1/SHA-256 per signing key; OAuth consent screen (app name, support email, privacy policy URL before production publishing) |
| Apple | Apple Developer Program; Services ID, key and team id entered in Firebase; required on iOS if Google sign-in is offered (App Store rule); optional on Android (web flow). Needs macOS for iOS testing |

## 5. What Phase 1.1 does about auth

Nothing is connected (owner restriction). Phase 1.1 delivers only the server-side guards (`requireAuth`, `requireNonAnonymous`, `requireActiveAccount`) with unit tests against fake auth contexts. Provider setup happens in Phase 1.2 after M9/M10 (01 §5).
