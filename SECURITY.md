# GROUPMATE+ — Security

| Field | Value |
|---|---|
| Status | Draft v0.3 (amended by ADRs 0002, 0003, 0005, 0006 and Phase 1.1 decisions P11-D10, P11-D12) |
| Last updated | 2026-12-13 |
| Related | [ARCHITECTURE.md](ARCHITECTURE.md), [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md), [API_DESIGN.md](API_DESIGN.md) |

---

## 1. Security principles

1. **Single privileged runtime.** Only Cloud Functions use the Admin SDK. No client (mobile, guest web, admin web) ever holds service account credentials or secrets.
2. **Deny by default.** Firestore and Storage rules start from `allow read, write: if false;` and open only what a documented use case needs.
3. **Clients never write money.** Expenses, refunds, settlements, balances, revisions, activity logs and invitations are server-written only.
4. **Defence in depth.** Authentication + App Check + rules + server-side authorisation + validation + audit.
5. **Data minimisation.** Collect only what a feature needs; keep identifiers (phone, email) out of shared documents.
6. **Everything financial is auditable**, and audit records are immutable.

## 2. Authentication

| Surface | Methods | Notes |
|---|---|---|
| Mobile (India + global) | **Approved layered strategy (decision D-02):** Google Sign-In (all countries); Sign in with Apple (all countries; required on iOS, optional on Android); email sign-in (passwordless email link preferred, all countries); phone OTP for an **allowlist of countries** — India (+91) only at launch, others added one at a time after cost, fraud and market review. Google and email are presented first (an Indian OTP SMS costs about $0.07) | Phone is never mandatory. Email links use the Firebase Hosting-based flow (`linkDomain`), not Dynamic Links (shut down 2027-01-11), so Hosting is enabled in each project in milestone 1.3 (P11-D10); email + password stays the documented fallback if the flow proves unsuitable on devices. WhatsApp OTP and passkeys to be evaluated in Phase 4 |
| Guest web | Firebase Anonymous Auth, bound to a redeemed invitation | Anonymous identity is worthless without a valid invitation; rules grant nothing on auth alone |
| Admin web (Phase 4) | Google sign-in restricted to the company Google Workspace domain, with **2-Step Verification enforced by Workspace policy**, plus `platformRole` claim and recent-sign-in check | Staff accounts are provisioned manually. Firebase-native MFA needs Identity Platform (deferred, D-03); re-decided in Phase 4 |

**Tier: standard Firebase Authentication for the MVP** (Identity Platform deferred, decision D-03; analysis in [PHASE_0_REVIEW.md](PHASE_0_REVIEW.md) A-3). Consequences:
- SMS region policy **is** available and is used.
- MFA, blocking functions, **App Check enforcement for the Authentication API** and automatic anonymous-user clean-up are **not** available; the compensating controls are listed below.
- Standard Auth caps verification SMS at 3,000 per day, which also acts as a cost ceiling.
- No paid upgrade happens without owner approval. The upgrade triggers are listed in A-3.

**Onboarding gate (replaces a blocking function).** A new account starts in `ONBOARDING`. Until the `completeOnboarding` callable records the 18+ declaration, the accepted terms and the allowlist check (§9.1), every callable rejects the user (`ONBOARDING_REQUIRED`) and rules deny all group reads and writes. Accounts still in `ONBOARDING` after 7 days are deleted by a scheduled job.

How the rules enforce the gate without reading the profile: Firestore rules grant group access only through membership (`memberRoles` on the group document), and memberships are created and changed only by server callables. Rules deny every client write to `groups/*`, `memberRoles`, `memberUids` and `members` (§4.1). Those callables require account status `ACTIVE` (API_DESIGN §3), so a user still in `ONBOARDING` can never hold a membership, and rules need no extra `users/{uid}.status` read, which would add a billed document read to every evaluation ([docs/phase-1.1/02](docs/phase-1.1/02-firestore-storage-rules.md) §1.1). The rules tests prove that no client, including a group's OWNER, can create a membership or change a role (`firebase/tests/firestore/`).

Identity model:

- The Firebase `uid` is the identity. Phone and email are linkable sign-in methods only; they are never keys in our data and are **not copied into Firestore**.
- "One account per email"; the account-exists-with-different-credential case is handled with an explicit linking flow.
- Phone numbers are handled in E.164 format, parsed and validated with a libphonenumber-based package (chosen by Phase 1 ADR); no assumption of 10-digit numbers; country picker defaults from the device locale.

Controls:

- **SMS fraud (toll fraud / SMS pumping) and cost:**
  - Firebase SMS region policy in **allowlist mode** (`IN` only at launch; new projects default to no regions); `config/auth` and the onboarding server check enforce the same list ([DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §2.18).
  - Firebase's own quotas: 150 verification requests per IP per hour; 100 new accounts per IP per hour; 3,000 SMS per day on standard Auth.
  - Monitoring: OTP volume and the verified/sent success ratio per country (Google treats 70–85% as healthy and under 50% as a sign of pumping), with budget alerts.
  - Client-side resend cooldown.
  - App Check for the Auth API is **not** available without Identity Platform. Sustained abuse is an upgrade trigger (D-03).
- **Account linking:** a user may link phone + Google/Apple to one account; linking requires a fresh sign-in.
- **Session:** Firebase ID tokens (1 h) with refresh tokens; on account disable/delete, refresh tokens are revoked server-side (`revokeRefreshTokens`) and functions check `auth.token.auth_time` for sensitive operations.
- **Account enumeration:** sign-in and invitation errors are generic ("This link is not valid or has expired").

## 3. Authorization and role-based access control

### 3.1 Group roles

| Capability | OWNER | ADMIN | MEMBER | GUEST (Phase 2) |
|---|---|---|---|---|
| View group, members, expenses, balances, activity | ✓ | ✓ | ✓ | ✓ (no invitations; sees UPI IDs only of members who opted in to share with the group — the opt-in text states that guests are included) |
| Create expense / refund | ✓ | ✓ | ✓ | only if `canAddExpenses` |
| Edit / void expense | ✓ | ✓ | creator only | ✗ |
| Record settlement (as payer) | ✓ | ✓ | ✓ | only if `canRecordSettlements`, and only for own member slot |
| Confirm/reject settlement | receiver | receiver; on behalf of placeholder receivers if group setting allows | receiver | receiver (own slot) |
| Add placeholder members | ✓ | ✓ | ✗ | ✗ |
| Create / revoke invitations | ✓ | ✓ | ✗ | ✗ |
| Change roles | ✓ | ADMIN↔MEMBER only, not OWNER | ✗ | ✗ |
| Remove member | ✓ | MEMBER/GUEST only | self (leave) | self |
| Edit group settings / base currency | ✓ | ✓ (base currency only before first expense) | ✗ | ✗ |
| Archive group | ✓ | ✗ | ✗ | ✗ |
| Transfer ownership | ✓ | ✗ | ✗ | ✗ |
| Tasks / polls / bookings / documents (Phase 2) | ✓ | ✓ | create; edit own; admins edit any | read only |

Server functions enforce this matrix from `groups/{groupId}.memberRoles` read **inside the transaction**. Security rules enforce the read side and the direct-write collections.

### 3.2 Platform (staff) roles

Custom claim `platformRole` set only by a server script run by the owner: `SUPPORT` (read-only, case-scoped lookups), `SUPERADMIN` (user suspension, abuse actions). Staff **cannot** create, edit or delete expenses or settlements through any API; ledger corrections, if ever needed, go through an engineering-reviewed migration with an audit record. Every admin action requires a `reason` and writes `admin_audit_logs`.

## 4. Firestore Security Rules strategy

### 4.1 Structure

- Helper functions: `isSignedIn()`, `uid()`, `groupDoc(g)`, `roleIn(g)`, `isMember(g)` (role in OWNER/ADMIN/MEMBER), `isActiveGuest(g)` (role GUEST and `guestAccess[uid].expiresAt > request.time`), `isGroupAdmin(g)`.
- Membership is resolved with one `get()` of `groups/{g}` and `memberRoles[request.auth.uid]`. This is cheap (one document read per evaluation, cached within a request) and is why `memberRoles` is denormalised onto the group.
- Listing groups ("my groups") is allowed only for a query on `memberUids array-contains <own uid>` by a non-anonymous user. `memberUids` never contains guests ([ADR 0007](docs/adr/0007-memberuids-excludes-guests.md)), so guests cannot list groups, whatever sign-in provider they use. Guests reach their one group only by direct reads that rules check against `memberRoles` and `guestAccess` (Phase 2).
- **No client writes** to: `users/{uid}` (server-written profiles, [ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)), `groups/*` root documents, `members`, `expenses`, `revisions`, `ledger_entries`, `balances`, `settlements`, `events`, `activity_logs`, `invitations`, `idempotency_keys`, `rate_limits`, `processed_events`, `subscriptions`, `admin_audit_logs`, `config`. `rate_limits` and `processed_events` are not readable by clients either. **Phase 1 therefore has no client writes at all.** Clients may read `ledger_entries` of their own group (members and active guests).
- **Index exemptions** for uid-keyed maps (`memberRoles`, `guestAccess`, `netMinor`) do not affect rules: rules read document fields directly.
- Direct-write collections (all Phase 2: `tasks`, `polls`, `votes`, `bookings` client fields, `documents` metadata, `devices`, notification `readAt`) validate:
  - **Field allowlist** with `request.resource.data.keys().hasOnly([...])` and `diff().affectedKeys().hasOnly([...])` on update.
  - Types and lengths (`is string`, `size() <= n`), enum membership.
  - Ownership (`createdByUid == request.auth.uid`, vote doc id == uid).
  - Server-owned fields unchanged (e.g. `bookings.refundReceivedMinor`).
  - `createdAt == request.time` on create.
- Group must be `ACTIVE` for any write.

### 4.2 Illustrative excerpt (design reference — real rules are written and tested in Phase 1)

```
match /groups/{groupId} {
  function roles() { return get(/databases/$(database)/documents/groups/$(groupId)).data.memberRoles; }
  function myRole() { return roles().get(request.auth.uid, null); }
  function isMember() { return request.auth != null && myRole() in ['OWNER','ADMIN','MEMBER']; }

  allow read: if isMember() || isActiveGuest(groupId);
  allow write: if false;                                  // server only

  match /expenses/{expenseId} {
    allow read: if isMember() || isActiveGuest(groupId);
    allow write: if false;                                // createExpense/updateExpense callables
  }
}
```

### 4.3 Rules testing

Every rule has emulator tests in `firebase/tests/` using `@firebase/rules-unit-testing`, covering: unauthenticated, non-member, member, admin, owner, active guest, expired guest, revoked guest, and attempts to write server-owned fields. Rules changes without tests are not merged.

## 5. Storage security

- Paths (both Phase 2; Phase 1 Storage rules are deny-all): `users/{uid}/avatar/{file}` (uploaded profile photos; the MVP shows initials only, [ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)), `groups/{groupId}/documents/{documentId}/{file}`.
- Rules use `firestore.get()` on the group document to check membership (cross-service rules).
- Uploads: only members (guests cannot upload, and cannot read receipts by default); `request.resource.size < 10 MiB`; `contentType` allowlist `image/jpeg`, `image/png`, `image/webp`. **PDFs are not accepted until server-side malware scanning exists.** File name sanitised; the metadata document must exist and be created by the same user (two-step: create metadata → upload → server trigger sanitises and marks `sanitizedAt`).
- **Server-side sanitisation:** a Storage trigger checks the file signature (magic bytes), **re-encodes the image** (stripping all EXIF/GPS metadata and neutralising polyglot payloads), stores only the sanitised copy and deletes the original. Clients cannot read a document until `sanitizedAt` is set. Client-side stripping is a UX nicety, not a control.
- No public URLs. Downloads go through the SDK with rules; no long-lived download tokens are stored in Firestore or shared outside the group.
- Receipts often contain addresses, partial card numbers, GSTINs and phone numbers: they are visible only to full members, follow their expense's retention, and are deleted with the group. Sending a receipt to an AI provider (Phase 3) requires explicit per-upload consent.

## 6. Guest token security (Phase 2; `CLAIM`/`MEMBER` links in Phase 1)

| Property | Design |
|---|---|
| Entropy | 32 random bytes from a CSPRNG (`crypto.randomBytes`), base64url-encoded (43 chars) |
| Storage | Only `SHA-256(token)` is stored, as the `invitations` document id. A database leak does not reveal usable links |
| Hashing rationale | A fast unsalted hash is correct here: salting/slow hashing protects low-entropy secrets (passwords), not 256-bit random tokens. Base64url never contains `/`, so the hash is a valid document id. (A Firestore lookup is not constant-time, and does not need to be: an attacker can only probe hashes of tokens they chose.) |
| Transport | Link form `https://<guest-host>/join#t=<token>` — token in the **URL fragment**, which browsers do not send to servers or in `Referer` headers. Fragments do remain in browser history (including synced history) and are readable by extensions and by any script on the page, so: the `/join` page loads **no third-party scripts or analytics**; its first script reads the fragment into memory and calls `history.replaceState` before anything else runs; the token is never written to `localStorage`, `sessionStorage` or logs; `Referrer-Policy: no-referrer` |
| Redemption | Only via `redeemInvitation` callable after an explicit **"Join"** tap (never on page load, so link-preview crawlers cannot consume uses); generic error for unknown/expired/revoked; `request.data` is never logged for invitation callables (redaction helper) |
| Mobile deep links | App Links / Universal Links deliver the full URL to the app; fragment delivery on both platforms is verified in Phase 1 |
| Expiry | Link expiry (default 7 days, max 30) **and** separate access expiry after redemption (`guestAccessDays`, 1–30). Rules check `guestAccess[uid].expiresAt > request.time`, so access ends even if no job runs |
| Revocation | `revokeInvitation` sets status `REVOKED` and removes all uids redeemed through it from `memberRoles`/`guestAccess` in one transaction (guest uids are never in `memberUids`, [ADR 0007](docs/adr/0007-memberuids-excludes-guests.md)) — effective on the next rules evaluation. The server also revokes those anonymous users' refresh tokens and deletes the anonymous accounts. The guest web app uses Firestore's **memory-only cache**, so no group data persists in the browser after the tab closes |
| Use limits and binding | Guest links are always **personal** (`targetMemberId` required; no group-wide guest links). `maxUses` default 5, max 10; `useCount` incremented transactionally. Each redemption **supersedes** the previous session for that member slot (previous anonymous uid removed and deleted, `GUEST_DEVICE_CHANGED` logged, organizer notified in Phase 2). A guest who loses browser storage can re-open the same link; a leaked link yields at most one active, visible session at a time. `CLAIM` links stay single-use |
| Rate limiting | Per-uid and per-invitation counters in the function (counter documents with TTL). **No per-IP counters are stored** (unreliable behind Google's front end, and IPs are personal data). Since anonymous uids are free to mint, limits are backed by App Check on Functions (App Check for the Auth API needs Identity Platform, deferred), Firebase Auth's own quotas (100 new accounts per IP per hour), server-side deletion of guest anonymous users (on supersession, revocation, expiry, plus a 30-day sweep), `maxInstances` caps and budget alerts |
| Session theft (XSS) | The guest's Firebase session is in IndexedDB; protection relies on the CSP below, short access expiry and revocation |
| Scope | Guests read only their group; guest permissions are an explicit allowlist on the invitation; no access to receipts or invitations |
| Audit | Create, redeem, supersede, revoke all logged to `activity_logs` |

**Content Security Policy for the static-export web apps.** Static export has no per-request server, so nonce-based CSP is impossible, and Next.js emits inline bootstrap scripts. A build step computes SHA-256 hashes of every inline script per exported page and writes them into the Hosting headers in `firebase.json`:

```
default-src 'self'; script-src 'self' 'sha256-…' https://www.google.com/recaptcha/ https://www.gstatic.com/recaptcha/;
connect-src 'self' <this project's Firebase/Functions endpoints only>; frame-src https://www.google.com/recaptcha/;
img-src 'self' data: blob:; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'
```

No `'unsafe-inline'`, no wildcard Google domains. Verified with a CSP evaluator in CI; `require-trusted-types-for 'script'` added once compatible. If hashing proves impractical, the guest portal moves to a runtime that supports nonces (Firebase App Hosting) by ADR.

## 7. Firebase App Check

- Providers: **Play Integrity** (Android), **App Attest** with DeviceCheck fallback (iOS), **reCAPTCHA Enterprise** (web).
- Enforcement: callable functions (`enforceAppCheck: true`), Firestore and Storage. **Not** the Authentication API: that requires Identity Platform, which is deferred (D-03).
- **Replay protection** (`consumeAppCheckToken`) on high-value one-shot endpoints: `redeemInvitation`, `createInvitation`, `requestAccountDeletion`. The client requests a *limited-use* App Check token only for these calls (on the web each one costs a reCAPTCHA assessment). This stops replay of a captured request attestation; it does **not** limit reuse of an invitation token — `maxUses`/`useCount` do that. Both are required.
- Rollout: monitor-only in dev → enforced in staging → enforced in prod from first public release. Debug tokens only in local/dev, never committed.
- App Check is an abuse-reduction measure, not authentication; all authorisation checks remain.

## 8. Secrets and configuration

- No secrets in any client app or in Git. Firebase client config (API key, app id) is an identifier, not a secret; the generated real config files are still kept out of Git for environment hygiene (see `.gitignore`) and protected by App Check and API-key restrictions in Google Cloud Console.
- The only committed client config is the hand-written `local_emulator_options.dart` with demo values for the `demo-groupmate` emulator project. CI fails if its project id does not start with `demo-`, and fails if any real config file (`firebase_options*.dart`, `google-services.json`, `GoogleService-Info.plist`) is tracked ([ADR 0002](docs/adr/0002-emulator-only-client-config.md)).
- Server secrets (e.g. future payment-provider keys, AI provider keys) live in **Google Cloud Secret Manager** and are bound to specific functions via `defineSecret`.
- No service-account JSON keys are created for CI; deploys use Workload Identity Federation from GitHub Actions (Phase 1 setup).
- `.env.example` files may be committed with placeholder names only; real `.env*` files are ignored.

## 9. Data privacy

This section is a design baseline, not legal advice. Obligations must be confirmed with legal counsel before launch.

- **Jurisdictions (decision D-04):** India's Digital Personal Data Protection Act, 2023 and its Rules apply from day one (notice, consent, purpose limitation, data principal rights, breach notification, retention). **India first**, with international expansion in stages. At launch, app-store distribution is limited to India and phone OTP to +91. Google, Apple and email sign-in and the guest web portal remain technically reachable from abroad, so legal review must confirm the position on incidental non-Indian users. Before opening to EU/UK residents, a GDPR / UK GDPR baseline is required:
  - records of processing
  - a DPIA for financial and receipt data
  - consent mode for analytics
  - a data-subject-request process (one-month deadline)
  - 72-hour breach notification
  - an EU representative if required
  - **transfer safeguards**: no EU adequacy decision exists for India, so processing in `asia-south1` relies on Standard Contractual Clauses (verify Google Cloud's data processing terms) plus a transfer impact assessment.
- **Children (decision D-05):** DPDP treats under-18s as children (verifiable parental consent required; tracking and behavioural monitoring restricted). **18+ only at the initial launch**. Requirements are in §9.1.
- **Data inventory (MVP):**
  - *Firebase Auth only:* phone number or email (not copied into Firestore).
  - *Firestore:* display name, optional UPI ID (no avatar images in the MVP; uploaded photos in Phase 2), group content (expense titles, notes, amounts; free text may itself contain personal data).
  - *Platform-collected:* FCM device tokens; client IP and user agent in Cloud Functions / Cloud Run request logs; device data in Crashlytics; app-instance identifiers in Analytics.
  - No contacts upload, no location, no government IDs.
  - `uid` is treated as pseudonymous personal data.
- **Placeholder members (P-4):** names entered by other users about people who have not joined. Store a display name only (never phone, email or contacts). Placeholders can be renamed and removed at zero balance; once claimed, the person controls the profile. A support process pseudonymises a non-user's name on request.
- **Visibility:** phone numbers and emails are never shown to other members. UPI ID is shared to groups only with explicit opt-in.
- **Contact discovery:** not in MVP. Inviting is by link only, avoiding bulk upload of address books.
- **User rights:** view/export own data (Phase 2 export), correct profile, delete account.
- **Account deletion (P-3):**
  - **In-app deletion** (required by Apple and Google) **plus a web page** to request deletion (required by Google Play), hosted on the guest host with sign-in required.
  - Before confirming, the user is told that shared financial records and free text in shared groups remain, pseudonymised, and that backups expire within 35 days. This promise covers every copy, including any second-region export ([ADR 0006](docs/adr/0006-backup-and-second-region-export.md)).
  - Owned groups must be transferred; otherwise ownership auto-transfers to the longest-standing ADMIN, else MEMBER (logged). A group with no other user members is deleted with the account.
  - Completed within 30 days: Auth user deleted, tokens revoked, avatar (Phase 2), devices and notifications deleted, member documents pseudonymised. Deletion runs through `requestAccountDeletion`; there is no Auth deletion trigger. Accounts deleted outside the app are pseudonymised by the daily `sweepOrphanProfiles` job, and stale `ONBOARDING` accounts are removed by `cleanupStaleOnboarding` ([ADR 0005](docs/adr/0005-account-deletion-and-cleanup-jobs.md)). See [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §6.
- **Analytics:** no PII in analytics events; advertising-ID collection disabled; analytics consent mode where required; no advertising SDKs.
- **Logs:** no names, phone numbers, emails, UPI IDs, tokens or free-text notes in server logs or Crashlytics custom keys. Platform request logs (IP, user agent) kept at the default 30-day retention, with access restricted by IAM.

### 9.1 Age eligibility (decision D-05)

**A self-declared age does not by itself guarantee legal compliance.** It is a reasonable first measure that reduces, but does not eliminate, the risk of processing children's data. Every item marked ⚖ needs legal review before launch.

**Eligibility**
- The service is for users aged **18 or older** at the initial launch. This applies to app accounts and to guest-portal users.
- Terms of service and the privacy notice state the age requirement.

**Age declaration (onboarding, after first sign-in)**
- A **neutral age screen** asks for month and year of birth. No default value, no pre-ticked box, and no hint of the required age, so the answer is not steered.
- The app computes whether the user is 18+ and sends only that result. The **birth date is neither stored nor sent**.
- The server records `ageConfirmedAdult`, `ageDeclaredAt`, `termsVersion` and `privacyPolicyVersion` through `completeOnboarding`. Until then the account is in `ONBOARDING` and cannot use the service.
- ⚖ Whether a self-declaration is sufficient under the DPDP Act and Rules, and whether stronger age assurance is needed.

**Account handling**
- **Declares under 18:** sign-up stops with a neutral message; the Firebase Auth account is deleted immediately and no profile is created. The device keeps a local flag to discourage instant retries. This is friction, not a security control.
- **Reported or discovered underage user:** support suspends the account (sign-in blocked, refresh tokens revoked) and starts the deletion flow (§9 account deletion). Shared financial records in groups are pseudonymised as for any deletion. ⚖ Retention of minimal records of the report.
- **Placeholder members:** adults may add placeholders such as family members, who may be minors. The UI advises using a nickname or first name only; placeholders hold a display name and nothing else. ⚖ A minor's name entered by an adult is still a child's personal data; legal review must decide whether this is acceptable without parental consent.
- **Guest portal:** the Join screen requires the same 18+ confirmation before redemption; it is recorded on the redemption (`invitations/{hash}/redemptions/{uid}.ageConfirmedAt`).
- **Re-verification:** none at launch. Existing users are asked again only if the policy version changes.

**Store and platform settings**
- Google Play target audience: 18+.
- Apple age rating: consistent with an adult-only finance/productivity app, using the currently available rating options (verify at submission). ⚖
- No advertising SDKs and no behavioural tracking, which also avoids the DPDP restrictions on tracking children if a minor slips through.

**Data retained:** the boolean declaration, its timestamp and the policy version, for the life of the account. ⚖ Retention after deletion.

## 10. Financial data protection

| Control | Implementation |
|---|---|
| Server-only financial writes | Rules deny; callables are the only path |
| Integer money | `int` minor units, range-checked; `BigInt` for intermediate products |
| Deterministic computation | Pure `ledger/` module; golden test vectors shared with Dart |
| Invariants asserted in transaction | Σ payers/receivers = Σ allocations = amount; every journal entry Σ = 0; Σ group net = 0; balances stay within safe-integer range; refunds ≤ original; transaction aborts otherwise |
| Immutable journal | Every balance change is one `ledger_entries` document with a deterministic id (`create()` fails on duplicates, so an effect cannot be applied twice), a contiguous per-group `seq` and a SHA-256 hash chain (tamper evidence). Edits and voids reverse the **stored** effect, never a recomputation |
| Optimistic concurrency | `expectedVersion` on edits; stale writes rejected |
| Idempotency | Mandatory `requestId`; replay returns original result; key reuse with different payload rejected |
| Immutable history | `revisions`, settlement `events`, `activity_logs`; no update/delete path exists |
| No hard delete | Expenses are voided, settlements cancelled/rejected/reversed |
| Payment proof | UPI intent launch, app switch or user-entered UTR is **never** proof. Only receiver confirmation (or audited admin-on-behalf for placeholders) changes balances |
| Reconciliation | Incremental journal-integrity and source-integrity checks; mismatch freezes group writes and alerts; recovery only by appending zero-sum `ADJUSTMENT` entries with two staff approvals ([DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3.8–3.9) |
| No money custody | GROUPMATE+ does not hold, move or settle funds; no payment credentials stored. Any future in-app payments require a regulated payment partner and a new security review |
| Backups | Prod: point-in-time recovery (7 days) + daily managed backups retained 35 days, stored in `asia-south1` (managed backups stay in the database's location); restore drill before launch. A second-region **export copy** to `asia-south2` is decided on the pre-launch checklist, has restricted IAM access and is deleted within 35 days ([ADR 0006](docs/adr/0006-backup-and-second-region-export.md)) |

## 11. Threat model

STRIDE-style summary of the main threats for MVP and Phase 2.

| # | Threat | Vector | Mitigation | Residual risk |
|---|---|---|---|---|
| T1 | Member inflates someone else's debt | Direct Firestore write of an expense/balance | Rules deny all client financial writes; server validates membership and roles | Low |
| T2 | Fake payment claim | Debtor records settlement and claims UPI paid | Settlement stays `PENDING_CONFIRMATION` until receiver confirms | Low; social disputes remain |
| T3 | Duplicate expenses from retries/offline queue | Network retry, double tap | `requestId` idempotency in the same transaction | Low |
| T4 | Lost update on concurrent edits | Two admins edit same expense | `expectedVersion` check | Low |
| T5 | Guest link leak (forwarded, screenshot, chat preview) | Link shared beyond intended person | Personal links only; each redemption supersedes the previous session and is logged; short expiry, max uses, access expiry, revocation, fragment-based token, explicit Join tap, read-mostly guest scope | Medium — inherent to link sharing; leaks become visible; UI explains it |
| T6 | Invitation brute force | Guessing tokens | 256-bit tokens, App Check, rate limits, hashed storage | Very low |
| T7 | Removed member keeps access | Cached client, stale role | Rules read `memberRoles` live; server removes uid on removal | Low (cached offline data remains on their device) |
| T8 | SMS pumping / OTP cost abuse | Automated OTP requests | Region restriction, App Check, quotas, alerts | Medium |
| T9 | Malicious file upload | Malware or disguised file in receipts | Images only, size cap, magic-byte check, server-side re-encoding, no public URLs; PDFs blocked until malware scanning exists | Low–medium |
| T10 | Staff misuse | Support account browses data | MFA, least privilege claims, reason-required audited access, no ledger write APIs | Low–medium |
| T11 | Compromised CI/deploy | Stolen deploy credentials | Workload Identity Federation, protected branches, required reviews, no long-lived keys | Low–medium |
| T12 | Data exposure via over-broad reads | Rules allowing collection-wide queries | Rules tests for list queries; group-scoped paths | Low |
| T13 | XSS in web portal (could steal the guest's IndexedDB session) | User-generated titles/notes, compromised third-party script | React escaping, hash-based CSP without `'unsafe-inline'`, no third-party scripts on `/join`, no `dangerouslySetInnerHTML`, short guest access | Low–medium (until CSP verified in CI) |
| T14 | Ledger corruption bug | Code defect | Pure ledger module, versioned algorithm, property-based tests, invariant asserts, immutable journal, two-way reconciliation, PITR + backups | Low–medium |
| T17 | Effect applied twice / edit drift | Retry bug, recomputing an old effect with new code | Deterministic journal ids with `create()`; idempotency records; edits reverse stored effects; `algorithmVersion` | Low |
| T15 | Social engineering via UPI ID swap | Attacker changes UPI ID before a payment | UPI ID changes logged in activity; app shows "UPI ID changed recently" warning for 48 h | Medium |
| T16 | Denial of wallet (cost) | Abuse of callables/reads, mass anonymous sign-ups, SMS to expensive destinations | App Check on Functions/Firestore/Storage (not the Auth API without Identity Platform), per-user and per-invitation limits, Auth quotas, SMS country allowlist, 3,000 SMS/day cap, budget alerts, max instances on functions | Medium |

## 12. Security process

- Security review checklist on every PR touching rules, functions, auth or storage (see [CLAUDE.md](CLAUDE.md)).
- Dependency scanning (Dependabot / `npm audit` / `dart pub outdated`) in CI.
- Pre-launch: external penetration test of rules, functions and guest portal (Phase 5).
- Incident response runbook and breach-notification procedure prepared before public launch.
- Responsible disclosure contact published at launch (`SECURITY` contact TBD).
