# GROUPMATE+ — Security

| Field | Value |
|---|---|
| Status | Draft v0.1 (Phase 0) |
| Last updated | 2026-12-08 |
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
| Mobile | Phone OTP, Google Sign-In, Sign in with Apple (iOS) | Apple sign-in offered on iOS where other third-party logins are offered (App Store guideline) |
| Guest web | Firebase Anonymous Auth, bound to a redeemed invitation | Anonymous identity is worthless without a valid invitation; rules grant nothing on auth alone |
| Admin web | Google Workspace / email sign-in **plus mandatory MFA** | Requires Firebase Authentication with Identity Platform; staff accounts are provisioned manually |

Controls:

- **SMS fraud (toll fraud / SMS pumping):** restrict SMS regions to India (+91) at launch; App Check enforced on Auth where supported; monitor OTP volume per day with alerting; consider OTP rate limits per device.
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
- **No client writes** to: `groups/*` root documents, `members`, `expenses`, `revisions`, `balances`, `settlements`, `events`, `activity_logs`, `invitations`, `idempotency_keys`, `subscriptions`, `admin_audit_logs`, `config`.
- Direct-write collections (`users/{uid}` limited fields, `tasks`, `polls`, `votes`, `bookings` client fields, `documents` metadata, `devices`, notification `readAt`) validate:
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

- Paths: `users/{uid}/avatar/{file}`, `groups/{groupId}/documents/{documentId}/{file}`.
- Rules use `firestore.get()` on the group document to check membership (cross-service rules).
- Uploads: only members (not guests in MVP); `request.resource.size < 10 MiB`; `contentType` allowlist (`image/jpeg`, `image/png`, `image/webp`, `application/pdf`); file name sanitised; metadata document must exist and be created by the same user (two-step: create metadata → upload → server trigger marks verified).
- No public URLs. Downloads go through the SDK with rules; no long-lived download tokens are stored in Firestore or shared outside the group.
- A Storage trigger validates the actual file signature (magic bytes) against `contentType` and deletes mismatches. Malware scanning is an open risk (§11).
- EXIF/GPS metadata is stripped from images client-side before upload where feasible (privacy).

## 6. Guest token security (Phase 2; `CLAIM`/`MEMBER` links in Phase 1)

| Property | Design |
|---|---|
| Entropy | 32 random bytes from a CSPRNG (`crypto.randomBytes`), base64url-encoded (43 chars) |
| Storage | Only `SHA-256(token)` is stored, as the `invitations` document id. A database leak does not reveal usable links |
| Transport | Link form `https://<guest-host>/join#t=<token>` — token in the **URL fragment**, which browsers do not send to servers or in `Referer` headers. Page sets `Referrer-Policy: no-referrer` and removes the fragment from the address bar after reading it |
| Redemption | Only via `redeemInvitation` callable (App Check with **replay protection**); constant-time lookup by hash; generic error for unknown/expired/revoked |
| Expiry | Link expiry (default 7 days, max 30) **and** separate access expiry after redemption (`guestAccessDays`, 1–30). Rules check `guestAccess[uid].expiresAt > request.time`, so access ends even if no job runs |
| Revocation | `revokeInvitation` sets status `REVOKED` and removes all uids redeemed through it from `memberRoles`/`guestAccess`/`memberUids` in one transaction — effective on the next rules evaluation |
| Use limits | `maxUses` (1 for personal/claim links); `useCount` incremented transactionally |
| Binding | A redeemed guest link binds to the anonymous `uid`; re-opening the link in another browser counts as another use (personal links therefore become `EXHAUSTED`) |
| Rate limiting | Per-IP and per-uid redemption attempt limits in the function (counter documents with TTL); App Check blocks scripted abuse |
| Scope | Guests read only their group; guest permissions are an explicit allowlist on the invitation |
| Audit | Create, redeem, revoke all logged to `activity_logs` |

## 7. Firebase App Check

- Providers: **Play Integrity** (Android), **App Attest** with DeviceCheck fallback (iOS), **reCAPTCHA Enterprise** (web).
- Enforcement: callable functions (`enforceAppCheck: true`), Firestore, Storage, and Authentication where supported.
- **Replay protection** (`consumeAppCheckToken`) on high-value one-shot endpoints: `redeemInvitation`, `createInvitation`, `requestAccountDeletion`.
- Rollout: monitor-only in dev → enforced in staging → enforced in prod from first public release. Debug tokens only in local/dev, never committed.
- App Check is an abuse-reduction measure, not authentication; all authorisation checks remain.

## 8. Secrets and configuration

- No secrets in any client app or in Git. Firebase client config (API key, app id) is an identifier, not a secret; it is still kept out of Git for environment hygiene (see `.gitignore`) and protected by App Check and API-key restrictions in Google Cloud Console.
- Server secrets (e.g. future payment-provider keys, AI provider keys) live in **Google Cloud Secret Manager** and are bound to specific functions via `defineSecret`.
- No service-account JSON keys are created for CI; deploys use Workload Identity Federation from GitHub Actions (Phase 1 setup).
- `.env.example` files may be committed with placeholder names only; real `.env*` files are ignored.

## 9. Data privacy

- **Law:** design to comply with India's Digital Personal Data Protection Act, 2023 and its Rules. Obligations (notice, consent, purpose limitation, data principal rights, breach notification, retention) must be confirmed with legal counsel before launch — this document is not legal advice.
- **Data inventory (MVP):** phone number or email (auth), display name, avatar, optional UPI ID, group content (expense titles, notes, amounts). No contacts upload, no location, no government IDs.
- **Visibility:** phone numbers and emails are never shown to other members. UPI ID is shared to groups only with explicit opt-in.
- **Contact discovery:** not in MVP. Inviting is by link only, avoiding bulk upload of address books.
- **User rights:** view/export own data (Phase 2 export), correct profile, delete account. Deletion: profile and identifiers deleted; shared financial records retained with pseudonymised member entries (see [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §6). The user is told this before confirming deletion.
- **Children:** service not directed at children; age gate at sign-up per DPDP requirements (to confirm with counsel).
- **Analytics:** no PII in analytics events; analytics consent where required; no advertising SDKs in MVP.
- **Logs:** no names, phone numbers, emails, UPI IDs, tokens or free-text notes in server logs or Crashlytics custom keys.

## 10. Financial data protection

| Control | Implementation |
|---|---|
| Server-only financial writes | Rules deny; callables are the only path |
| Integer money | `int` minor units, range-checked; `BigInt` for intermediate products |
| Deterministic computation | Pure `ledger/` module; golden test vectors shared with Dart |
| Invariants asserted in transaction | Σ payers = Σ allocations = amount; Σ group net = 0; transaction aborts otherwise |
| Optimistic concurrency | `expectedVersion` on edits; stale writes rejected |
| Idempotency | Mandatory `requestId`; replay returns original result; key reuse with different payload rejected |
| Immutable history | `revisions`, settlement `events`, `activity_logs`; no update/delete path exists |
| No hard delete | Expenses are voided, settlements cancelled/rejected/reversed |
| Payment proof | UPI intent launch, app switch or user-entered UTR is **never** proof. Only receiver confirmation (or audited admin-on-behalf for placeholders) changes balances |
| Reconciliation | Scheduled recomputation; mismatch freezes group writes and alerts |
| No money custody | GROUPMATE+ does not hold, move or settle funds; no payment credentials stored. Any future in-app payments require a regulated payment partner and a new security review |
| Backups | Prod: Point-in-time recovery + scheduled exports to a restricted bucket |

## 11. Threat model

STRIDE-style summary of the main threats for MVP and Phase 2.

| # | Threat | Vector | Mitigation | Residual risk |
|---|---|---|---|---|
| T1 | Member inflates someone else's debt | Direct Firestore write of an expense/balance | Rules deny all client financial writes; server validates membership and roles | Low |
| T2 | Fake payment claim | Debtor records settlement and claims UPI paid | Settlement stays `PENDING_CONFIRMATION` until receiver confirms | Low; social disputes remain |
| T3 | Duplicate expenses from retries/offline queue | Network retry, double tap | `requestId` idempotency in the same transaction | Low |
| T4 | Lost update on concurrent edits | Two admins edit same expense | `expectedVersion` check | Low |
| T5 | Guest link leak (forwarded, screenshot, chat preview) | Link shared beyond intended person | Short expiry, max uses, access expiry, revocation, fragment-based token, read-mostly guest scope | Medium — inherent to link sharing; UI explains it |
| T6 | Invitation brute force | Guessing tokens | 256-bit tokens, App Check, rate limits, hashed storage | Very low |
| T7 | Removed member keeps access | Cached client, stale role | Rules read `memberRoles` live; server removes uid on removal | Low (cached offline data remains on their device) |
| T8 | SMS pumping / OTP cost abuse | Automated OTP requests | Region restriction, App Check, quotas, alerts | Medium |
| T9 | Malicious file upload | Malware or disguised file in receipts | MIME allowlist, size cap, magic-byte check, no public URLs | Medium until malware scanning is added |
| T10 | Staff misuse | Support account browses data | MFA, least privilege claims, reason-required audited access, no ledger write APIs | Low–medium |
| T11 | Compromised CI/deploy | Stolen deploy credentials | Workload Identity Federation, protected branches, required reviews, no long-lived keys | Low–medium |
| T12 | Data exposure via over-broad reads | Rules allowing collection-wide queries | Rules tests for list queries; group-scoped paths | Low |
| T13 | XSS in web portal | User-generated titles/notes | React escaping, strict CSP, no `dangerouslySetInnerHTML` | Low |
| T14 | Ledger corruption bug | Code defect | Pure ledger module, property-based tests, invariant asserts, reconciliation job, PITR | Low–medium |
| T15 | Social engineering via UPI ID swap | Attacker changes UPI ID before a payment | UPI ID changes logged in activity; app shows "UPI ID changed recently" warning for 48 h | Medium |
| T16 | Denial of wallet (cost) | Abuse of callables/reads | App Check, per-user rate limits, budget alerts, max instances on functions | Medium |

## 12. Security process

- Security review checklist on every PR touching rules, functions, auth or storage (see [CLAUDE.md](CLAUDE.md)).
- Dependency scanning (Dependabot / `npm audit` / `dart pub outdated`) in CI.
- Pre-launch: external penetration test of rules, functions and guest portal (Phase 5).
- Incident response runbook and breach-notification procedure prepared before public launch.
- Responsible disclosure contact published at launch (`SECURITY` contact TBD).
