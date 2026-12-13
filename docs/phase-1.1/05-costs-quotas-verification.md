# 05 — Costs, quotas, regional availability, verification list

Sources: official Firebase pages read on 2026-12-13 (listed in §5), plus Phase 0 figures checked on 2026-12-08 (PHASE_0_REVIEW A-3).

- **Verified** = stated on an official page on that date.
- **To verify** = not stated, stated ambiguously, or depends on the console.
- Prices change. Re-check all of them before the owner enables billing.

## 1. What requires the Blaze plan

| Service | Blaze needed? | Status |
|---|---|---|
| Cloud Functions (deploy) | Yes (no Spark allowance) | Verified (pricing page) |
| Cloud Storage for Firebase, **including the default bucket** | Yes; Spark projects get 402/403 errors | Verified (Storage FAQ, Sept 2024 changes) |
| Phone OTP SMS | Yes | Phase 0 (A-3) |
| Firestore PITR | Billing required; no free tier | Verified |
| Firestore scheduled backups | Yes | Verified |
| Emulator Suite | **No** — free, local | Verified |

Phase 1.1 as proposed (steps 1–7) needs **no billing at all**.

## 2. Free allowances on Blaze and where they do not apply

| Item | No-cost allowance (Blaze) | Note for GROUPMATE+ | Status |
|---|---|---|---|
| Functions | 2M invocations, 400K GB-s, 200K CPU-s, 5 GB egress per month | Dev/staging stay well inside | Verified |
| Firestore (Standard) | 50K reads, 20K writes, 20K deletes per **day**; 1 GiB stored; 10 GiB egress/month; quotas are **project-level** | Rules `get()` lookups count as reads; TTL deletes count as deletes | Verified (TTL billing: verified) |
| Storage | Free quota **only** for buckets in `us-central1`, `us-west1`, `us-east1` | Our `asia-south1` bucket gets **no** free tier, so every GB and operation is billed (tiny at dev scale) | Verified (regions); per-GB `asia-south1` rates: to verify |
| PITR | None | prod only | Verified |
| Backups | Storage of each backup + restore by size | prod only | Verified |
| Cloud Scheduler (scheduled functions) | Small number of free jobs per **billing account** | `reconcileBalances`, `expireInvitations`, `cleanupStaleOnboarding`, `sweepOrphanProfiles` (03 §2.5) ≈ 4 jobs × 3 envs exceed the free count → small monthly charge per job | To verify (Cloud Scheduler pricing) |
| Artifact Registry / Cloud Build (2nd-gen deploys build container images) | Small free storage | Set an image clean-up policy at first deploy | To verify |
| Cloud Logging | Free ingestion allowance per project | Keep logs lean; no request payload logging | To verify |
| reCAPTCHA Enterprise (web App Check) | 10,000 assessments/month | Phase 2 | Verified |
| Play Integrity (App Check) | 10,000 calls/day standard tier | Request a tier increase before beta if needed | Verified |
| Hosting | Free storage/transfer allowance | Needed in 1.2 for email links | To verify |

## 3. Regional availability (`asia-south1`)

| Feature | Status |
|---|---|
| Firestore location `asia-south1` (Mumbai); `asia-south2` (Delhi) also listed | **Verified** (Firestore locations page). Location is permanent once created |
| Firestore TTL in `asia-south1` | No location restriction stated → to verify in console |
| PITR in `asia-south1` | Not stated per location → to verify in console |
| Scheduled backups in `asia-south1` | Not stated per location → to verify. **Backups reside in the source database's location** (verified), so the planned "copy in `asia-south2`" (DATABASE_SCHEMA §3.9, SECURITY §10) is **not** a backup setting (gap G-1) |
| Cloud Functions 2nd gen in `asia-south1` | To verify (Cloud Run locations list) |
| Storage bucket in `asia-south1` | Supported as a bucket location; billed without a free tier (above) |
| App Check enforcement | Not location-specific (project-level) → to verify |

**Gap G-1 options (decision P11-D11).**
- (a) Daily `gcloud firestore export` to a Cloud Storage bucket in `asia-south2`, run by a scheduled job. Costs: export reads, cross-region egress, bucket storage. It also needs a restore runbook.
- (b) Same-region backups only, 35-day retention, and drop the second-region copy.

Recommendation: (a) for prod only, decided before launch, not in Phase 1.1. Update the docs to say "export copy" instead of "backup copy".

## 4. Estimated monthly cost (rough estimates, not quotes)

| Environment | Expected usage | Estimate | Suggested budget alert |
|---|---|---|---|
| local | Emulators | **$0** | — |
| dev (Phase 1.2–1.4) | Team testing; test phone numbers (no SMS); a few hundred MB stored | **≈ $0–5/month**: Storage in `asia-south1`, Scheduler jobs, build image storage | $10 |
| staging (closed beta, ~10 groups) | Real OTP SMS for testers | ≈ $5–15/month + SMS (≈ $0.07 per Indian SMS, Phase 0) | $25 |
| prod | Phase 0 A-3 table: SMS dominates (≈ $105/month at 1,500 SMS; ≈ $1,400 at 20,000) | Plus PITR, backups, export copy, Functions above the free tier | Several thresholds, decided at launch |

One-time or annual account costs outside Firebase:
- Google Play developer account (one-time fee).
- Apple Developer Program (annual fee).
- A domain (Q6).

Check the current amounts at signup.

**Budget alerts do not stop spending.** A hard cap needs a Pub/Sub budget notification plus a function that disables billing. That is risky: it can take the app down. Not recommended for MVP; noted only.

## 5. Verification checklist (owner or engineer, before step 8)

1. Cloud Functions 2nd gen and Cloud Scheduler are available in `asia-south1`.
2. TTL, PITR and scheduled backups are offered for a `asia-south1` database (console shows options at creation).
3. Whether App Check for Firebase Authentication works on the standard tier, and its status (Preview / GA) (G-10).
4. Node.js runtime support schedule (Cloud Functions runtime-support page), to confirm whether Node 24 is supported (preferred, P11-D13) and, if Node 22 is used instead, its decommission date for the dated upgrade task.
5. Storage `asia-south1` per-GB and per-operation prices; Scheduler per-job price; Artifact Registry free storage.
6. Indian SMS price (pricing page) and that standard Auth's 3,000 SMS/day cap still applies.
7. Email-link flow on Android with Auth SDK ≥ 23.2.0 on at least three OEM devices (Samsung, Xiaomi, OnePlus/Vivo).
8. Whether the 2nd-gen `onUserDeleted` trigger requires Identity Platform (only relevant if P11-D9 is rejected).

Official pages read on 2026-12-13:
- functions/auth-events
- functions/version-comparison
- functions/manage-functions
- storage/faqs-storage-changes-announced-sept-2024
- auth/android/email-link-auth
- support/dynamic-links-faq
- firestore/backups
- firestore/pitr
- firestore/ttl
- firestore/locations
- emulator-suite/install_and_configure
- auth/android/phone-auth
- auth/flutter/phone-auth
- pricing
- app-check
- app-check/ios/app-attest-provider
- app-check/android/play-integrity-provider

All pages are under `firebase.google.com/docs/`, except `pricing` and `support/dynamic-links-faq`, which are under `firebase.google.com/`.
