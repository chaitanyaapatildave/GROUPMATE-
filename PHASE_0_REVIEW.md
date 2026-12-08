# GROUPMATE+ — Phase 0 Architecture Review

| Field | Value |
|---|---|
| Status | Review complete; owner decisions recorded 2026-12-08 (see §10–§11); awaiting final Phase 0 approval |
| Date | 2026-12-08 |
| Scope | PRD, ARCHITECTURE, DATABASE_SCHEMA, SECURITY, API_DESIGN, DEVELOPMENT_ROADMAP, CLAUDE.md as of commit `2404cac` |
| Method | Desk review of the design documents. No code exists, nothing was deployed, measured or tested. Latency figures are rough public estimates to be measured in Phase 1. Firebase/Identity Platform features and prices in A-3 were checked against Google's official documentation on 2026-12-08 and must be re-checked before any billing decision |

## Priority definitions

| Priority | Meaning |
|---|---|
| **Critical** | Irreversible or affects ledger correctness. Must be decided before any Phase 1 code or cloud resource is created |
| **High** | Must be resolved before the affected feature ships (or before launch, for compliance) |
| **Medium** | Should be resolved before public launch; cheaper to settle now |
| **Low** | Improvement or clarification; no material risk |

**Status** column: *Applied* = documentation updated in this review. *Decided (D-nn)* = owner decision recorded in the decision log (§11) and applied to the docs. *Deferred* = recorded for the named phase or pending a later decision.

## Summary

| ID | Area | Finding | Priority | Status |
|---|---|---|---|---|
| R-1 | Region | `asia-south1` is permanent; latency trade-off for global users | Critical | Decided (D-01): approved |
| R-2 | Region | No path to regional data homing later | Medium | Applied |
| R-3 | Region | Firestore, Functions and Storage locations must match; feature availability unverified | Medium | Applied |
| A-1 | Auth | +91-only phone OTP conflicts with India + global target | High | Decided (D-02): approved |
| A-2 | Auth | Phone number duplicated outside Firebase Auth; identity model implicit | Medium | Applied |
| A-3 | Auth | Identity Platform upgrade is implicitly required by several decisions | Medium | Deferred (D-03): standard Firebase Auth for MVP |
| L-1 | Ledger | Single balance document: contention under offline-flush bursts | Medium | Applied |
| L-2 | Ledger | `lastActivityAt` on the group document makes it a second hot document | Medium | Applied |
| L-3 | Ledger | A delta applied twice still sums to zero, so the invariant cannot detect it. No immutable journal | Critical | Applied |
| L-4 | Ledger | Edits/voids must reverse the *stored* effect, never recompute it with newer code | Critical | Applied |
| L-5 | Ledger | Idempotency gaps: outbox per user, post-failure retries, canonical hashing, trigger side effects | Medium | Applied |
| L-6 | Ledger | Reconciliation lacks localisation, incremental runs, recovery runbook, backup window | High | Applied |
| F-1 | Refunds | Refund as sign-flipped expense with overloaded `payers` field and weak references | High | Applied |
| G-1 | Guest | Token hashing sound; "constant-time lookup" claim inaccurate | Low | Applied |
| G-2 | Guest | URL fragment exposure: history, extensions, third-party scripts, link-preview bots | Medium | Applied |
| G-3 | Guest | Strict CSP is not achievable as written with Next.js static export | High | Applied |
| G-4 | Guest | Single-use links + lost browser storage lock guests out | High | Applied |
| G-5 | Guest | App Check replay protection conflated with invitation reuse | Low | Applied |
| G-6 | Guest | Revoked guests keep cached data; anonymous sessions not revoked | Medium | Applied |
| G-7 | Guest | Per-IP rate limits unreliable and IPs are personal data; anonymous uids are free to mint | Medium | Applied |
| S-1 | Scale | 50-member cap is a product limit, not a Firestore limit; PRD segment inconsistency | Low | Applied |
| S-2 | Scale | uid-keyed maps create unnecessary index entries | Medium | Applied |
| S-3 | Scale | Listener read fan-out on balance updates | Low | Applied |
| I-1 | Integrity | Zero-sum verified per operation | Low | Applied (verification table) |
| I-2 | Integrity | Largest-remainder algorithm verified; cross-platform ordering defined | Low | Applied |
| I-3 | Integrity | Tie-break by `memberId` systematically favours the same member | Low | Decided (D-06): sequence rotation, applied |
| I-4 | Integrity | Converted (FX) amounts and accumulated balances are not bounded | Medium | Applied |
| I-5 | Integrity | No zero-sum path for merging a placeholder into an existing member | Medium | Applied |
| I-6 | Integrity | Corrections and failed transactions not fully specified | High | Applied |
| GL-1 | Global | Currency minor-unit exponents not pinned | High | Applied |
| GL-2 | Global | FX rate limited to 6 fractional digits | Medium | Applied |
| GL-3 | Global | Settlements only in base currency | Medium | Deferred (Phase 2) |
| GL-4 | Global | International phone handling unspecified | Medium | Applied |
| GL-5 | Global | Time zones: IST hard-coded in validation; no group time zone | Medium | Applied |
| GL-6 | Global | Localisation: lakh grouping, RTL, names | Low | Applied |
| GL-7 | Global | UPI is India-only; settlement methods need regional variants | Low | Applied |
| P-1 | Privacy | "Global" brings GDPR and cross-border transfer obligations | High | Decided (D-04): India first |
| P-2 | Privacy | DPDP treats under-18s as children (verifiable parental consent) | High | Decided (D-05): 18+; legal review pending |
| P-3 | Privacy | Account deletion: store requirements, ownership, backups, free text | High | Applied |
| P-4 | Privacy | Placeholder members are personal data of non-users | Medium | Applied |
| P-5 | Privacy | Receipt security: metadata, malware, guest access, retention | Medium | Applied |
| P-6 | Privacy | Logs and telemetry contain IPs and device identifiers | Medium | Applied |

Totals: 3 Critical, 10 High, 20 Medium, 9 Low (42 findings).

---

## 1. Region (Firestore `asia-south1`)

### R-1 · Region selection and global latency — **Critical** · Decided (D-01)

**Current design.** Single regional Firestore database, Functions and Storage in `asia-south1` (Mumbai), chosen for India latency and data-residency comfort.

**Identified risk.**
- The location of a Firestore database **cannot be changed** after creation. Moving later means a data migration, dual writes and client cut-over.
- Rough round-trip estimates to Mumbai (public internet, unmeasured): India 10–50 ms, Gulf/Singapore 40–90 ms, Europe 110–160 ms, US 190–260 ms, Australia 150–220 ms.
- What users actually feel:
  - Reads come from the Firestore cache and listeners, so they are not affected after the first load.
  - Each callable write costs one client↔function round trip (Functions and Firestore are co-located, so the transaction itself is fast).
  - A US user therefore sees roughly +200 ms per expense save, plus a cold start if the function is idle.
  - This is acceptable for an expense app, and the offline outbox hides it further.
- Firestore multi-region locations exist only in North America and Europe (`nam5`, `nam7`, `eur3`). Choosing one would add ~150–250 ms for India, the primary market, and give no benefit there.
- Regional SLA (99.99%) is lower than multi-region (99.999%).
- India's DPDP Act does not impose general data localisation; it allows transfers except to countries the government restricts. Hosting in India is therefore a product choice, not a legal requirement. EU users bring GDPR transfer rules either way (see P-1).

**Recommended decision.**
1. Confirm `asia-south1` for the `(default)` Firestore database, Cloud Functions and the default Storage bucket in **all three** environments, so dev and staging behave like prod.
2. Accept the global latency cost and mitigate it with:
   - optimistic outbox UI
   - `minInstances: 1` on the 3–4 hottest callables in prod only (cost to be reviewed)
   - measuring p95 save latency by country in Phase 1.
3. Define a revisit trigger: if non-India users exceed ~30% of monthly active users **and** p95 save latency outside India exceeds 1.5 s, open an ADR for regional homing (R-2).
4. Do **not** pick `asia-south2` (Delhi) as primary: Mumbai has the broader service footprint. Delhi stays a disaster-recovery export target (cross-region export bucket).

**Required documentation changes.** ARCHITECTURE §6 (region rationale and revisit trigger), PRD NFR row and Q1. *Applied; approved by the owner as D-01.*

### R-2 · No path to regional data homing — **Medium** · Applied

**Current design.** Every group lives in one database with no notion of location.

**Identified risk.** Adding a second region later would require re-keying every group and teaching every client where data lives.

**Recommended decision.**
- Add an immutable `dataRegion` field to every group now (value `"asia-south1"`).
- If regional homing is ever needed, Firestore *named databases* in other locations can hold new groups whose `dataRegion` differs. A group always lives entirely in one database, so no cross-database transaction is ever needed.
- `users/*`, `invitations/*` and a lightweight group index stay in the default database.
- Clients pick the database by `dataRegion` (FlutterFire supports per-database instances).
- Nothing else is built now.

**Required documentation changes.** DATABASE_SCHEMA §2.2 (`dataRegion`), ARCHITECTURE §6.

### R-3 · Co-location and feature availability — **Medium** · Applied

**Current design.** The region is stated for Firestore, Functions and Storage, but nothing ties them together operationally.

**Identified risk.**
- The default Storage bucket's location is chosen at creation, separately from Firestore.
- A function deployed without an explicit region defaults to `us-central1`. That adds cross-continent latency on every transaction, and the cause is easy to miss.
- Availability of TTL policies, point-in-time recovery (PITR), scheduled backups and App Check enforcement in the chosen location has not been verified.

**Recommended decision.**
- Set `setGlobalOptions({ region: "asia-south1" })` in functions code.
- Add a CI check that fails if any function declares another region.
- Create the bucket in `asia-south1`.
- Verify feature availability for the chosen location before creating the prod project.

**Required documentation changes.** ARCHITECTURE §6, DEVELOPMENT_ROADMAP 1.0.

---

## 2. Authentication

### A-1 · +91-only phone OTP vs India + global — **High** · Decided (D-02)

**Current design.** Phone OTP restricted to +91, plus Google, plus Apple on iOS.

**Identified risk.**
- A user outside India without a Google account (on Android) or Apple ID cannot sign up at all.
- Opening SMS to all countries exposes the project to SMS-pumping fraud and to large per-country price differences. International SMS can cost many times the domestic price.
- Making the phone number the identity makes number changes, recycled numbers and multiple devices painful.

**Recommended decision — layered strategy:**

| Layer | Method | Where | Why |
|---|---|---|---|
| 1 | Google Sign-In | All countries, all platforms | No SMS cost, high coverage |
| 2 | Sign in with Apple | All countries; iOS required, optional on Android | App Store rule, privacy-focused option |
| 3 | Email sign-in (passwordless email link preferred) | All countries | Universal fallback, no SMS cost. Verify the mobile email-link flow after the Firebase Dynamic Links shutdown. Fall back to email + password with breach-checking rules if the link flow is unsuitable |
| 4 | Phone OTP | **Country allowlist** via SMS region policy: India at launch; add countries one at a time after cost and fraud review | Familiar in India |
| Later | WhatsApp OTP (custom-token flow), passkeys | Evaluate in Phase 4 | Cost and UX. Needs a server secret and custom flow, or native platform support — verify availability |

Rules:
- The Firebase `uid` is the identity. Phone and email are linkable sign-in methods, never keys in our data.
- Use "one account per email".
- Handle the account-exists-with-different-credential case with an explicit linking UI.
- Monitor OTP volume per country with budget alerts. (App Check enforcement for the Auth API needs Identity Platform, which is deferred — see A-3.)

**Required documentation changes.** PRD §4 and §5 (sign-in methods), SECURITY §2, ARCHITECTURE §6. *Applied as proposed.*

### A-2 · Identity model and phone duplication — **Medium** · Applied

**Current design.** `users/{uid}/private/contact` duplicates `phoneE164` and `email` from Firebase Auth.

**Identified risk.** A second copy of identifiers to protect, keep in sync, export and delete. It is not needed: the ID token already carries `phone_number` and `email`.

**Recommended decision.** Remove `private/contact`. Identifiers live only in Firebase Auth. Functions read them from the verified token or the Admin Auth API when needed.

**Required documentation changes.** DATABASE_SCHEMA §2.0 and §2.1, SECURITY §9.

### A-3 · Identity Platform upgrade — **Medium** · Deferred (D-03)

**Current design (before decision).** The review recommended upgrading to Firebase Authentication with Identity Platform from Phase 1.0, on the assumption that several planned controls needed it.

**Verification (Google's official Firebase and Identity Platform documentation, checked 2026-12-08; re-check before any billing decision).**

| Feature we planned to use | Standard Firebase Auth | Needs Identity Platform | Needed for MVP? | MVP approach without Identity Platform |
|---|---|---|---|---|
| Google, Apple, email (incl. email link), phone, anonymous sign-in | Yes | — | Yes | Standard |
| **SMS region policy** (country allowlist for OTP) | **Yes** (set in Authentication settings; new projects default to *no* regions allowed) | — | Yes | Standard: allowlist `IN` |
| Multi-factor authentication (end users or staff) | No | **Yes** | No (admin panel is Phase 4) | Admin panel (Phase 4): Google sign-in restricted to the company Google Workspace domain with 2-Step Verification enforced by Workspace policy, plus `platformRole` claim and recent-sign-in checks. Re-decide in Phase 4 |
| Blocking functions (`beforeUserCreated` / `beforeUserSignedIn` / before SMS) | No | **Yes** | No | Server-enforced onboarding gate: account status `ONBOARDING` until `completeOnboarding` records the 18+ declaration; every callable and rule requires `ACTIVE` |
| **App Check enforcement for the Authentication API** | No | **Yes** | Desirable, not required | Not available on standard. Compensated by SMS region allowlist, Firebase's own Auth quotas (150 verification requests/IP/hour, 100 new accounts/IP/hour), the standard 3,000 SMS/day cap, and budget alerts. App Check stays enforced on Functions, Firestore and Storage |
| Automatic clean-up of anonymous users (> 30 days) | No | **Yes** | No | Server deletes guest anonymous users on supersession, revocation and expiry; a scheduled job deletes leftover anonymous users older than 30 days |
| User activity / admin audit logging in Cloud Logging | No | Yes | No | Our own `activity_logs` / `admin_audit_logs` |
| SAML/OIDC, multi-tenancy, enterprise SLA | No | Yes | No | Not needed |
| Verification SMS volume | 3,000 SMS/day cap | No cap | Cap is sufficient for MVP (~90,000/month) and acts as a cost ceiling | Monitor; upgrade trigger below |

**Billing implications.**

| | Standard Firebase Auth (Blaze) | With Identity Platform (Blaze) |
|---|---|---|
| Email, social, anonymous users | No per-user charge | Free up to 50,000 MAU, then per MAU: $0.0055 (50k–100k), $0.0046 (100k–1M), lower above. Anonymous users are excluded only if automatic clean-up is enabled |
| SMS (phone OTP) | Per SMS sent, by destination country; India listed at **$0.07 per SMS**; Blaze billing account required for any SMS | Same per-SMS rates; first 10 SMS/day not billed (per the Identity Platform pricing page) |
| Plan requirement | Blaze needed anyway (Cloud Functions, SMS) | Blaze |
| Migration | — | No code migration needed to upgrade (per docs). Treat the upgrade as one-way until verified otherwise |

**Expected MVP usage costs (estimates, not quotes).**

| Scenario | Standard Auth | Identity Platform |
|---|---|---|
| Closed beta: 1,000 MAU, ~1,500 OTP SMS/month (India) | ≈ $105/month (SMS only) | ≈ $105/month (SMS; MAU free) |
| Launch: 30,000 MAU, ~20,000 OTP SMS/month | ≈ $1,400/month (SMS) | ≈ $1,400/month (SMS; MAU free) |
| Growth: 100,000 MAU, ~50,000 OTP SMS/month | ≈ $3,500/month (SMS) | ≈ $3,500 SMS **+ ≈ $275** MAU |

**Observations.**
- Up to 50,000 MAU, the difference is about the features, not the price.
- **SMS is the dominant authentication cost in both options.** At $0.07 per Indian OTP, phone sign-in costs far more than Google or email sign-in. The product should:
  - present Google and email first, even in India
  - keep sessions long-lived to avoid repeat OTPs
  - watch the verified-to-sent ratio. Google's guidance treats 70–85% as healthy and under 50% as a sign of SMS pumping.

**Recommended decision (lowest-cost secure option for MVP).**
- Use **standard Firebase Authentication** on the Blaze plan.
- Do not upgrade and do not enable any additional paid service.
- Rely on the compensating controls in the table above.
- **Upgrade triggers** (each returns to the owner for approval):
  1. SMS abuse is observed, or the success ratio stays below 50%. App Check for Auth would then be the main reason to upgrade.
  2. Daily OTP volume approaches the 3,000/day cap.
  3. The Phase 4 admin panel needs MFA inside Firebase, because the Workspace-enforced 2-Step Verification approach proves insufficient.
  4. A need for blocking functions, SAML/OIDC or the SLA.

**Required documentation changes.** SECURITY §2, §7, §6 (rate limiting); ARCHITECTURE §6; API_DESIGN §3, §7.5, §10; DATABASE_SCHEMA §2.1; DEVELOPMENT_ROADMAP 1.0. *Applied.*

## 3. Financial ledger

### L-1 · Single balance document contention — **Medium** · Applied

**Current design.** `groups/{g}/balances/current` is read and written in every financial transaction.

**Identified risk.**
- Server SDK transactions take pessimistic locks, so all financial writes in one group serialise on this document.
- Firestore's guideline is roughly one sustained write per second per document.
- Normal use is far below that. The realistic burst is several members reconnecting after an offline trip at the same time, each flushing 10–30 queued commands. That could produce 1–3 writes/s for a minute, leading to lock waits, `ABORTED` and retries.
- No permanent data risk (transactions are atomic). The risks are slow syncs and failures surfacing to users.

**Recommended decision.**
- Keep the single document. Strong consistency and in-transaction invariant checks are worth more than write throughput at ≤ 50 members.
- Add:
  1. The outbox flushes one command at a time per group per device, with jittered exponential backoff on `aborted` / `resource-exhausted` / `unavailable`.
  2. A load test target in Phase 1.3: 5 concurrent writers, 3 writes/s per group for 60 s, zero permanent failures.
  3. A documented fallback (not built): append-only journal entries without the balance document, plus a single-writer aggregator. Use it only if the load test fails.

**Required documentation changes.** DATABASE_SCHEMA §2.4, ARCHITECTURE §8, DEVELOPMENT_ROADMAP (T3/T5).

### L-2 · `lastActivityAt` on the group document — **Medium** · Applied

**Current design.** The group document has `lastActivityAt`. The data-flow description implies it is updated in each financial transaction.

**Identified risk.**
- The group document is read by every rule evaluation and by every member's "my groups" listener.
- Writing it per expense makes it a second hot document inside the same transaction, which adds lock contention.
- It also pushes a snapshot to every member's group list each time.

**Recommended decision.** Never write the group document inside financial transactions. A trigger on new `ledger_entries` updates `lastActivityAt` at most once per 60 s per group, using a timestamp comparison.

**Required documentation changes.** DATABASE_SCHEMA §2.2, ARCHITECTURE §7.1.

### L-3 · No immutable journal; double application undetectable — **Critical** · Applied

**Current design.** Balance deltas are stored on expense `revisions.balanceDelta` and implied by settlement `events`. The only invariant is Σ net = 0.

**Identified risk.**
- A bug that applies the same delta twice, or applies an edit's delta without its reversal, still yields Σ net = 0. The invariant cannot see it.
- Deltas are scattered across two subcollection types, so reconciliation needs bespoke logic per source.
- There is no global ordering of ledger events within a group, so "balance as of event N" is not reconstructible.
- There is no tamper evidence against Admin SDK misuse.

**Recommended decision.** Introduce an immutable per-group **journal**: `groups/{g}/ledger_entries/{entryId}`.
- **Deterministic document id** from the source: `EXP_{expenseId}_v{version}`, `STL_{settlementId}_{CONFIRMED|REVERSED}`, `MRG_{memberId}`, `ADJ_{incidentId}_{n}`. Written with `transaction.create()`, which fails if the id exists, so **the same effect can never be applied twice**.
- **`seq`**: contiguous per-group sequence. `balances/current.lastSeq + 1` in the same transaction, so gaps are detectable.
- **`lines`**: `[{memberId, deltaMinor}]`, asserted Σ = 0.
- **`prevHash` / `hash`**: SHA-256 chain over canonical entry content, so after-the-fact edits are evident.
- **References**: `sourceType`, `sourceId`, `sourceVersion`, `relatedEntryIds` (e.g. refund → original expense entry), `requestId`, `actorUid`, `reason`.
- `balances/current` becomes a cache of Σ journal lines.
- Revisions keep the full snapshot but reference `ledgerEntryId` instead of holding their own delta.
- Cost: one extra small document write per financial operation.

**Required documentation changes.** DATABASE_SCHEMA new §2.19, updates to §2.4, §2.6, §2.7, §3.8. API_DESIGN §4. ARCHITECTURE §7.1 and §10. CLAUDE.md rule 4.

### L-4 · Edits and voids must reverse the stored effect — **Critical** · Applied

**Current design.** "Editing applies `newDelta − oldDelta`." Where `oldDelta` comes from is not specified.

**Identified risk.**
- If `oldDelta` is recomputed from the stored split input with the *current* code, it silently differs from what was applied whenever the allocation algorithm or a bug fix changes rounding.
- The ledger would then drift by exactly that difference. It stays zero-sum, so it is undetected without L-3.

**Recommended decision.**
- The previous effect is always read from the **stored ledger entry lines** of the current version, never recomputed.
- Every expense stores `algorithmVersion` (integer, starts at 1).
- The server can still recompute old versions with the matching algorithm version for reconciliation (L-6).
- Golden vectors are versioned per algorithm version and never deleted.

**Required documentation changes.** DATABASE_SCHEMA §2.5 and §3, API_DESIGN §8.4, CLAUDE.md rule 3.

### L-5 · Idempotency review — **Medium** · Applied

**Current design.** `idempotency_keys/{uid}_{requestId}` is read and written in the same transaction. Same hash → replay; different hash → error.

**Verified correct.** Two concurrent requests with the same key both read "missing". One commits. The other's transaction conflicts on the key document and retries, sees the record and replays. Because of transaction semantics, no duplicate is possible.

**Identified risk (gaps).**
1. **Outbox shared across accounts.** If one user signs out and another signs in on the device, queued commands would run as the wrong user.
2. **Undefined reuse after a permanent failure.** Failed transactions write no idempotency record, so a user who edits a failed command and resubmits with the *same* `requestId` would create a different operation under the same key.
3. **"Canonical JSON" is undefined.** Hash mismatches across client versions are possible if key order or number formatting differs.
4. **Triggers run at least once.** Notifications and booking aggregates can be duplicated.
5. **Lost token.** A replay of `createInvitation` cannot return the raw token (already documented). Make the client treat a replay as "link lost — create a new one".

**Recommended decision.**
1. The outbox is partitioned by `uid`. On sign-out, pending commands are kept and shown to the same user on next sign-in, never sent under another user.
2. Editing a failed command always generates a new `requestId`.
3. Hash = SHA-256 over the RFC 8785 (JCS) canonical form of the server-validated input.
4. Every trigger is idempotent, keyed by the event id (e.g. a `processed_events/{eventId}` marker with TTL, or deterministic notification ids). Booking aggregates are recomputed from linked expenses, never incremented.

**Required documentation changes.** API_DESIGN §6 and §7.7, ARCHITECTURE §7.2.

### L-6 · Reconciliation and recovery — **High** · Applied

**Current design.** A daily full recompute compares against `balances/current`. A mismatch freezes the group. "Never silently fix."

**Identified risk.**
- A full daily sweep reads every expense of every group, so cost grows linearly with total history.
- A mismatch says *that* something is wrong but not *where*.
- No recovery procedure is defined.
- PITR covers only 7 days, so corruption found later cannot be rolled back by PITR.
- A frozen group gives users no explanation.

**Recommended decision.**
- **Two independent checks:**
  - (A) *journal integrity*: `seq` contiguous, hash chain valid, every entry zero-sum, Σ lines = `balances.netMinor`.
  - (B) *source integrity*: for every active expense version, recomputing with its `algorithmVersion` reproduces the stored allocations, and those allocations reproduce the stored entry lines.
  - A fails → application bug or tampering. B fails → computation bug or bad data.
- **Incremental runs**: groups with `lastSeq > reconciledSeq` after each quiet period (≥ 10 min without writes), plus a weekly full sweep.
- **Freeze UX**: financial writes are blocked with a clear in-app message ("This group is being verified"). Reads continue. The outbox holds commands. An alert fires.
- **Recovery runbook** (no step deletes or edits existing entries):
  1. freeze
  2. export the group
  3. locate the first bad `seq`
  4. fix the code
  5. append a zero-sum `ADJUSTMENT` entry, or rebuild `balances/current` from the journal if only the cache is wrong
  6. two-person approval recorded in `admin_audit_logs`
  7. re-run reconciliation
  8. unfreeze
  9. notify members whose balances changed.
- **Backups**: PITR (7 days) plus daily managed backups/exports retained 35 days, with a copy in `asia-south2`. Run a restore drill before launch.

**Required documentation changes.** DATABASE_SCHEMA §2.4, §3.8 and new §3.9; SECURITY §10; DEVELOPMENT_ROADMAP T12.

---

## 4. Refund architecture

### F-1 · Refunds as sign-flipped expenses — **High** · Applied

**Current design.** A refund is an `expenses` document with `kind: REFUND`. The `payers` field means "received by". The balance sign is flipped. The refund has an optional `refundOfExpenseId`. The split is freely chosen. The cap check covers only the sum of refunds.

**Identified risk.**
- **Overloaded semantics**: `payers` meaning "receivers" invites bugs in code, reports and UI.
- **Reporting**: naive Σ `amountMinor` over expenses double-counts refunds as spend.
- **Weak reference**: the referenced expense's version is not captured. If the original is later edited or voided, the refund's meaning becomes ambiguous.
- **Free-form allocation**: a refund can be credited to people who never shared the original cost. That may be legitimate, but it is unexplained.
- **Lifecycle**: voiding an original that has refunds, or reducing it below the refunded amount, leaves the refunds orphaned.
- **Currency**: a refund in a different currency from the original makes the over-refund cap ill-defined.

**Recommended decision.**
- Do **not** store negative amounts. Keep refunds as their own document kind, with positive amounts and explicit references. All sign handling happens only when generating journal lines (L-3).
- Changes:
  1. `kind: REFUND` uses **`receivers`** (members who received the money) instead of `payers`. Exactly one of the two fields is present, enforced by validation.
  2. **`refundOf`** (required): `{ type: "EXPENSE" | "BOOKING", id, version }`, capturing the original's version at refund time. MVP supports `EXPENSE` only.
  3. **`allocationMode`**:
     - `PROPORTIONAL_TO_ORIGINAL` (default): largest-remainder allocation with weights = the original's current `baseShareMinor`.
     - `CUSTOM`: requires a `customAllocationReason`.
  4. The original expense carries server-maintained `refundedMinor` and `activeRefundIds`. Σ active refunds ≤ original `amountMinor`.
  5. Refund currency must equal the original's currency.
  6. Voiding an original with active refunds → `HAS_ACTIVE_REFUNDS`. Reducing the original below `refundedMinor` → `REFUND_EXCEEDS_ORIGINAL`.
  7. The journal entry for a refund lists the original's current entry in `relatedEntryIds`. Reports compute net spend = Σ expenses − Σ refunds.
- Refunds stay in the `expenses` collection rather than a new one, so they share the validation, split engine, revision history and list UI.

**Required documentation changes.** DATABASE_SCHEMA §2.5, §2.12 and example; API_DESIGN §5, §8.3 and §9; PRD §6.

---

## 5. Guest security

### G-1 · Token hashing — **Low** · Applied

**Current design.** 256-bit CSPRNG token, base64url. SHA-256 hash used as the document id. "Constant-time lookup by hash."

**Assessment.** Sound. A fast unsalted hash is correct for high-entropy random tokens: salting or slow hashing protects low-entropy secrets such as passwords, not 256-bit tokens. Base64url never contains `/`, so it is a valid Firestore id. The "constant-time lookup" wording is wrong, because a Firestore `get` is not constant-time. It doesn't matter: an attacker can only probe hashes of tokens they chose.

**Recommended decision.** Remove the constant-time claim. Never log `request.data` for invitation callables (redaction helper).

**Required documentation changes.** SECURITY §6.

### G-2 · URL fragment handling — **Medium** · Applied

**Current design.** Token in `#t=…`. `Referrer-Policy: no-referrer`. The fragment is removed after reading.

**Identified risk.**
- Fragments are not sent to servers or in `Referer`. They are, however, stored in browser history (including synced history) and readable by browser extensions and by **any script on the page**. Analytics tags can record full URLs.
- Chat apps (WhatsApp etc.) fetch links for previews. They don't get the fragment, but a design that redeemed on page load could be triggered by a crawler that executes JS.
- The mobile app also handles links (App Links / Universal Links); fragment delivery to the app must be verified.

**Recommended decision.**
1. The `/join` page loads **no third-party scripts and no analytics**.
2. Its first script reads the fragment into memory and calls `history.replaceState` before anything else runs.
3. Redemption happens only after an explicit **"Join"** tap, never on load.
4. The token is never written to `localStorage`, `sessionStorage` or logs.
5. Phase 1 verifies fragment delivery through App Links / Universal Links on both platforms.

**Required documentation changes.** SECURITY §6, ARCHITECTURE §7.4.

### G-3 · XSS and CSP with Next.js static export — **High** · Applied

**Current design.** "Strict CSP" with Next.js static export on Firebase Hosting.

**Identified risk.**
- Static export has no per-request server, so **nonce-based CSP is impossible**. Next.js emits inline bootstrap scripts that need `'unsafe-inline'` unless hashed. A CSP with `'unsafe-inline'` gives little XSS protection.
- reCAPTCHA Enterprise (App Check) and the Firebase SDKs need specific `script-src`, `frame-src` and `connect-src` hosts. An overly broad allowlist (e.g. `*.google.com`) weakens CSP.
- XSS on the guest portal could steal the guest's Firebase session from IndexedDB.

**Recommended decision.**
- A build step computes SHA-256 hashes of every inline script per exported page and writes them into `firebase.json` hosting headers.
- CSP:
  - `script-src 'self' 'sha256-…' https://www.google.com/recaptcha/ https://www.gstatic.com/recaptcha/`
  - `connect-src` limited to the project's Firebase endpoints
  - `frame-src` for reCAPTCHA only
  - `object-src 'none'; base-uri 'none'; frame-ancestors 'none'`
  - `require-trusted-types-for 'script'` once compatible.
- Verify with a CSP evaluator in CI.
- If hashing proves impractical, switch the guest portal to a runtime that supports nonces (Firebase App Hosting), via ADR.
- React escaping and lint rules forbid `dangerouslySetInnerHTML` (unchanged).

**Required documentation changes.** ARCHITECTURE §5, SECURITY §6 and T13.

### G-4 · Guest re-entry and single-use links — **High** · Applied

**Current design.** Personal guest links have `maxUses: 1` and bind to one anonymous uid. Re-opening the link in another browser counts as another use.

**Identified risk.**
- A guest who clears their browser, switches phone or opens the link in a different in-app browser (common with WhatsApp links) loses access permanently. The organizer must issue a new link, which drives support load and pressure to create long-lived links.
- Group-wide guest links (no `targetMemberId`) would create unbounded anonymous members.

**Recommended decision.**
- GUEST invitations are **always personal** (`targetMemberId` required), with `maxUses` default 5 (max 10).
- Each redemption **supersedes** the previous one:
  - the previous anonymous uid is removed from `memberRoles` / `guestAccess` / `memberUids`
  - its refresh tokens are revoked and the anonymous user deleted
  - a `GUEST_DEVICE_CHANGED` activity entry is written, and the organizer is notified (Phase 2).
- A leaked link therefore produces visible, bounded, single-active-session access instead of silent shared access.
- `CLAIM` links stay single-use.

**Required documentation changes.** DATABASE_SCHEMA §2.9, SECURITY §6, API_DESIGN §8.7, ARCHITECTURE §7.4.

### G-5 · Replay protection semantics — **Low** · Applied

**Current design.** App Check replay protection is listed as protecting invitation redemption.

**Assessment.** App Check limited-use tokens stop replay of a *captured request attestation*. They do not stop reuse of an *invitation token*; `maxUses` / `useCount` in the transaction do that. Both are needed. Note: on the web, each limited-use token costs a reCAPTCHA assessment.

**Recommended decision.** Clarify the wording. The client obtains a limited-use App Check token only for the three replay-protected callables.

**Required documentation changes.** SECURITY §6 and §7.

### G-6 · Expiration and revocation completeness — **Medium** · Applied

**Current design.** Rules check `guestAccess[uid].expiresAt` live. Revocation removes the uid from the group maps.

**Assessment.** Rule-level enforcement is correct and immediate for server reads.

**Identified risk.** The guest browser's Firestore persistent cache still shows previously loaded data after revocation. The anonymous account and its refresh token remain valid, though useless.

**Recommended decision.**
- The guest web app uses the Firestore **memory-only cache**.
- On revocation or expiry, the server revokes the anonymous user's refresh tokens and deletes the anonymous account.
- `expireInvitations` also cleans expired guest uids out of the group maps, as housekeeping only; rules don't depend on it.

**Required documentation changes.** SECURITY §6, ARCHITECTURE §5.

### G-7 · Rate limiting — **Medium** · Applied

**Current design.** Per-uid and per-IP counters in Firestore. Per-IP: 30 redemptions/hour.

**Identified risk.**
- Behind Google's front end, client IP derivation from forwarded headers is easy to get wrong.
- IP addresses are personal data under DPDP and GDPR, so storing them as counter keys adds privacy scope.
- Anonymous uids are free to create, so per-uid limits on `redeemInvitation` are bypassable.
- Brute force is already impossible (2²⁵⁶). The real risks are cost (denial of wallet) and abuse.

**Recommended decision.**
- Drop per-IP counters.
- Rely on:
  - App Check enforcement on Functions (abusers need genuine app/browser attestations). App Check for the Authentication API itself needs Identity Platform, which is deferred (A-3)
  - Firebase Auth quotas per IP (managed by Google, not stored by us: 100 new accounts/IP/hour, 150 phone verification requests/IP/hour)
  - server-side deletion of guest anonymous users (supersession, revocation, expiry, plus a 30-day sweep)
  - per-invitation and per-group daily counters
  - function `maxInstances` caps and budget alerts.
- Add Cloud Armor in front of an HTTPS load balancer only if abuse is observed.

**Required documentation changes.** SECURITY §6 and T16, API_DESIGN §10.

---

## 6. Group scalability

### S-1 · 50-member limit and document sizes — **Low** · Applied

**Current design.** 50 members per group and per expense, justified by the 1 MiB document limit.

**Assessment.** Estimated sizes:

| Document | At 50 members | At 200 members | Limit |
|---|---|---|---|
| Group (memberUids, memberRoles, guestAccess) | ~10–15 KB | ~50–60 KB | 1 MiB |
| Expense (split entries + allocations + payers) | ~10–15 KB | ~50–60 KB | 1 MiB |
| Ledger entry (lines) | ~3 KB | ~12 KB | 1 MiB |
| Balances | ~2 KB | ~8 KB | 1 MiB |

Document size is **not** the binding constraint. The real constraints are:
- UX: splitting among hundreds of people
- listener fan-out (S-3)
- balance-document write rate (L-1)
- notification fan-out.

The PRD lists event organizers at "10–50+", which contradicts the cap.

**Recommended decision.**
- Keep 50 as a **product** limit for MVP.
- The schema supports 200 without change. Raise the cap via config after measuring.
- Events larger than 200 need a different model (contribution collections and organizer-only ledger) — Phase 4 idea.
- Fix the PRD wording.

**Required documentation changes.** PRD §2 and §5.

### S-2 · Index entries from uid-keyed maps — **Medium** · Applied

**Current design.** `memberRoles`, `guestAccess` and `balances.netMinor` are maps keyed by uid or memberId, indexed by default.

**Identified risk.**
- Each map key becomes its own indexed field, adding ascending and descending index entries on every write.
- No query needs them.
- Extra write latency, storage cost, and movement toward the 40,000-index-entries-per-document limit at larger sizes.

**Recommended decision.** Add single-field index exemptions for:
- `groups.memberRoles`
- `groups.guestAccess`
- `balances.netMinor`
- `expenses.split`, `expenses.allocations`, `expenses.payers`, `expenses.receivers`
- `revisions.snapshot`
- `ledger_entries.lines`

Keep `memberUids` and `participantMemberIds` indexed (they are queried).

**Required documentation changes.** DATABASE_SCHEMA §4.

### S-3 · Listener read fan-out — **Low** · Applied

**Current design.** All members listen to `balances/current`.

**Assessment.** Each balance update costs one read per listening client. At 50 members and 500 operations that is about 25,000 reads per group lifetime. Acceptable.

**Recommended decision.**
- Listen to balances only while the group screen is open.
- The group list shows a server-maintained per-user summary only if cost data warrants it later.

**Required documentation changes.** ARCHITECTURE §8 (note).

---

## 7. Financial integrity

### I-1 · Zero-sum per operation — **Low** · Applied (verification)

Every operation's journal lines sum to zero:

| Operation | Lines | Σ |
|---|---|---|
| Create expense | `paid[m] − share[m]` per member; Σ paid = Σ share = total | 0 |
| Create refund | `share[m] − received[m]`; Σ received = Σ share = total | 0 |
| Edit (expense or refund) | `newLines − storedOldLines`, both zero-sum (L-4) | 0 |
| Void | `− storedCurrentLines` | 0 |
| Settlement confirm | `from +a`, `to −a` | 0 |
| Settlement reverse | `from −a`, `to +a` | 0 |
| Member merge (I-5) | `source −n`, `target +n` | 0 |
| Adjustment | must be supplied zero-sum; validated | 0 |
| FX expense | payer and share base amounts both allocated from the same `baseAmountMinor` | 0 |
| Member removal / leave | allowed only at zero balance; no lines | — |
| Placeholder claim | binds `uid` only; no lines | — |
| Base currency change | blocked after first ledger entry | — |

Zero-sum alone does not prove correctness (see L-3). The journal's deterministic ids and the source-integrity check close that gap.

**Required documentation changes.** DATABASE_SCHEMA §3.8 (table added).

### I-2 · Largest-remainder allocation — **Low** · Applied

**Verified.**
- Σ(T·wᵢ) = T·W, so Σrᵢ = W·L, which makes L an integer with 0 ≤ L < k, where k = the number of entries with rᵢ > 0.
- Only entries with a non-zero remainder can receive +1, so a zero-weight member never receives a paisa.
- Every share is within one minor unit of its exact value.

Cross-platform ordering: memberIds are restricted to `[A-Za-z0-9_-]`, and both Dart `String.compareTo` and JS `<` compare UTF-16 code units. That gives identical ordering, made explicit in the spec. Percentage granularity is 0.01% (basis points).

**Required documentation changes.** DATABASE_SCHEMA §3.2 (proof note and ordering).

### I-3 · Systematic rounding bias — **Low** · Decided (D-06)

**Current design (before decision).** Ties are broken by `memberId` ascending.

**Identified risk.** In equal splits every remainder is equal, so the same lowest-id member always absorbs the extra paise. The amount is under one paisa per expense, but in long-lived roommate groups it adds up to a visible few rupees, and it reads as unfair.

**Options evaluated.**

| | Group sequence rotation (chosen) | Hash ordering |
|---|---|---|
| Rule | Members in a circle by `memberId`; the start moves by one per new expense (`allocationSeq mod n`) | Order ties by `SHA-256(seed ‖ memberId)` |
| Fairness | **Bounded**: with a fixed participant set, each member holds each rank exactly once per *n* consecutive expenses | Statistical only: random per-member counts, unbounded run of bad luck possible |
| Known weakness | Can alias with periodic patterns or tie subsets (documented with vectors `custom-tie-seq4/5/6`) | No aliasing |
| Cross-platform risk | Integer arithmetic and code-unit string sort only | Byte-identical hashing needed in Dart and TS; crypto dependency on mobile |
| Repeatability | Stored `allocationSeq` → identical on every recomputation | Stored seed → identical |
| Offline preview | Server assigns the number; preview may differ by ≤ 1 minor unit per member | Client knows the seed; preview matches |

**Decision.**
- Exact algorithm `allocate_v1` with a separate per-group allocation counter (`balances.lastAllocationSeq`). The counter is not the journal `seq`, so settlements and edits do not disturb the rotation.
- `allocationSeq` is assigned once at creation and reused by every edit and recomputation.
- Specified in DATABASE_SCHEMA §3.2. It is `algorithmVersion` 1, since nothing was implemented with the old rule.
- 31 shared vectors are in `contracts/ledger-vectors/v1/allocation-vectors.json`. They cover equal, unequal, percentage, custom and proportional (refund) splits, rotation series, zero weights, big amounts, id ordering, unordered input and validation errors.
- Both the TypeScript and Dart suites must run every vector twice and with reversed input, and assert identical output.

**How the vectors were produced.** A throw-away reference script outside the repository computed them. Several cases were checked by hand against the spec. **No Dart or TypeScript implementation exists yet**, so the vectors are verified against the spec only. The two production implementations are written and tested against them in Phase 1.1.

**Required documentation changes.** DATABASE_SCHEMA §2.4, §2.5, §3.2, §3.3, §3.5, §3.6 and examples; API_DESIGN §4 and §8; ARCHITECTURE §10; CLAUDE.md. *Applied.*

### I-4 · Bounds after conversion and accumulation — **Medium** · Applied

**Current design.** `amountMinor ≤ 10¹¹` in the source currency.

**Identified risk.**
- A converted `baseAmountMinor` can exceed the bound, e.g. a large KWD amount converted into INR.
- Accumulated balances are unbounded.
- The JS Firestore SDK returns `number`, so values above 2⁵³ would silently lose precision on web clients.
- A single fixed bound is wrong across currencies: 10¹¹ IDR minor units is only about US$60k.

**Recommended decision.**
- Each currency in the pinned currency table (GL-1) has `maxAmountMinor`, all ≤ 10¹³.
- `baseAmountMinor` is checked against the base currency's max.
- After applying any entry, every `netMinor` must satisfy `Number.isSafeInteger`. Otherwise the transaction aborts with `AMOUNT_OUT_OF_RANGE`.
- All intermediate products use `BigInt` (TS) or 64-bit `int` (Dart mobile).

**Required documentation changes.** DATABASE_SCHEMA §3.1, API_DESIGN §9.

### I-5 · Merging a placeholder into an existing member — **Medium** · Applied

**Current design.** `CLAIM` binds a uid to a placeholder.

**Identified risk.** If the claiming user is already a member of the group, they end up with two member slots. Today the only remedy is editing every historical expense, which destroys history.

**Recommended decision.**
- `CLAIM` redemption by an existing member performs a **merge**:
  - a journal entry `MRG_{sourceMemberId}` moves the source's net balance to the target (zero-sum)
  - the source member gets `status: MERGED` and `mergedIntoMemberId`
  - historical documents keep the source id, and display resolves through `mergedIntoMemberId`.
- Admins can also trigger `mergeMembers` explicitly.

**Required documentation changes.** DATABASE_SCHEMA §2.3 and §2.19, API_DESIGN §7.1.

### I-6 · Corrections and failed transactions — **High** · Applied

**Current design.** Void instead of delete. Edits create revisions. Transactions are atomic. Not specified end to end.

**Recommended decision.** Documented handling:

| Situation | Handling |
|---|---|
| Validation / permission failure | Nothing written, no idempotency record. Outbox marks `FAILED`; the user edits (new `requestId`) or discards |
| Transaction conflict (`ABORTED`) | Admin SDK retries automatically; client backs off and retries with the **same** `requestId` |
| Function timeout or lost response (ambiguous) | Client retries with the same `requestId`: either replay (it committed) or a fresh execution (it did not) |
| Invariant violation inside the transaction | Transaction aborted, `internal` error, error-level alert. Treated as a bug, never retried into success |
| Post-commit side effect fails (notification) | Event trigger retry; idempotent handler (L-5) |
| User mistake in an expense | Edit (new version + entry) or void + recreate |
| Mistaken confirmed settlement | `reverseSettlement` with reason (new entry) |
| Software bug corrupted balances | Recovery runbook (L-6); zero-sum `ADJUSTMENT` entry with two-person approval and incident id; never edit or delete existing entries |
| Mass corruption within 7 days | PITR restore into a new database, then a targeted copy-back with audit |

**Required documentation changes.** DATABASE_SCHEMA new §3.9, API_DESIGN §5.

---

## 8. Global readiness

### GL-1 · Currency minor-unit exponents — **High** · Applied

**Current design.** "ISO 4217 minor-unit exponents (INR 2, USD 2, JPY 0, KWD 3)". The source of the table is unspecified.

**Identified risk.**
- If Dart, TypeScript or a web formatter disagree on a currency's exponent, amounts display or compute off by 10× or 100×.
- Platform locale libraries (CLDR data in `intl` / `Intl.NumberFormat`) sometimes differ from ISO 4217, for example display digits vs. ISO digits for currencies like IDR, HUF or ISK, and they change between versions.

**Recommended decision.**
- A single pinned table `contracts/currencies.json` (code, ISO exponent, `maxAmountMinor`, enabled flag), consumed by functions, the Flutter app and both web apps.
- Formatters take the digit count from this table, never from the locale library.
- Start with an allowlist of about 30 major currencies. Exclude currencies with funds codes or exponents above 3.

**Required documentation changes.**
- Repository structure: new top-level `contracts/`, which also holds the ledger golden vectors and the shared error codes. It replaces `tests/contracts/ledger/` because currencies and error codes are runtime data, not tests.
- Files: ARCHITECTURE §3, README, CLAUDE.md, DATABASE_SCHEMA §1 and §3.5, API_DESIGN §9.

### GL-2 · FX rate precision — **Medium** · Applied

**Current design.** The rate is a decimal string with ≤ 6 fractional digits.

**Identified risk.** Rates between currencies of very different magnitude need more precision, e.g. VND→KWD ≈ 0.0000125. Six fractional digits loses most of the significant digits.

**Recommended decision.**
- Rate is a decimal string with ≤ 15 significant digits and ≤ 12 fractional digits, > 0, interpreted exactly as a rational with BigInt.
- Store `rateDirection: "BASE_PER_SOURCE"` explicitly to avoid inverted-rate mistakes.

**Required documentation changes.** DATABASE_SCHEMA §2.5 and §3.5, API_DESIGN §9.

### GL-3 · Settlement currency — **Medium** · Deferred (Phase 2)

**Current design.** Settlements only in the group base currency.

**Identified risk.** Cross-border groups (friends in India and abroad) settle in their own currencies.

**Recommended decision.**
- Phase 2: a settlement may be recorded in another enabled currency with a locked rate.
- The journal uses the converted base amount, rounded half-even. The original amount and rate are kept.
- The receiver confirms the original-currency amount.

**Required documentation changes.** DATABASE_SCHEMA §2.7 (reserved fields noted), DEVELOPMENT_ROADMAP Phase 2.

### GL-4 · International phone numbers — **Medium** · Applied

**Current design.** India-only OTP. Parsing is unspecified.

**Recommended decision.**
- E.164 everywhere. Validate and format with a libphonenumber-based package (Dart package chosen in a Phase 1 ADR — a justified dependency). A country picker defaults from the device locale.
- Never assume 10-digit numbers.
- Phone numbers are not stored in Firestore (A-2).

**Required documentation changes.** SECURITY §2, ARCHITECTURE §4.3.

### GL-5 · Time zones — **Medium** · Applied

**Current design.** `occurredOn` is a calendar date (good). Validation says "not more than 1 day in the future (IST)". There is no group time zone.

**Identified risk.**
- The IST rule rejects legitimate dates for users in Pacific time zones, or accepts wrong ones.
- Reports, due-date reminders and "today" boundaries need a reference time zone.

**Recommended decision.**
- `groups.timeZone`: an IANA id, defaulting from the creator's device, editable by admins.
- `occurredOn` must be ≤ the current date in UTC+14 (the earliest calendar date in the world) and ≥ 2000-01-01.
- Reminders and reports use the group time zone. Per-user display uses the device time zone.

**Required documentation changes.** DATABASE_SCHEMA §2.2, API_DESIGN §9.

### GL-6 · Localisation — **Low** · Applied

**Recommended decision.**
- Number and currency formatting comes from the user's locale (lakh grouping appears for `en-IN` / `hi-IN` naturally), with digit counts from `contracts/currencies.json`.
- Use directional (`start`/`end`) layout everywhere, so RTL locales are possible later.
- Use a single `displayName` field (no first/last split).
- Use locale-aware sorting for member lists.
- Server errors are reason codes only; text is localised in clients (already designed).

**Required documentation changes.** PRD §7 (localisation row).

### GL-7 · Regional settlement methods — **Low** · Applied

**Recommended decision.**
- The UPI intent is shown only when the settlement currency is INR and the receiver opted in to sharing a UPI ID.
- Other regions use `BANK_TRANSFER` / `CASH` / `OTHER` with a free-text reference.
- Regional payment links are a later product decision.

**Required documentation changes.** API_DESIGN §8.6 (note).

---

## 9. Privacy and compliance

### P-1 · Multi-jurisdiction obligations — **High** · Decided (D-04)

**Current design.** Designed around India's DPDP Act.

**Identified risk.**
- Serving EU/UK residents brings GDPR / UK GDPR into scope. That includes:
  - lawful basis and consent records
  - data-subject rights within one month
  - 72-hour breach notification to the supervisory authority
  - possibly an EU representative
  - **transfer safeguards**: there is no EU adequacy decision for India, so data processed in `asia-south1` relies on Standard Contractual Clauses (Google Cloud's data processing terms — verify) plus a transfer impact assessment.
- Several US states have privacy laws, but most have applicability thresholds.
- Analytics in the EU requires consent.

**Recommended decision.**
- Decide launch markets explicitly. Recommended: **India first, then a staged global opening** behind a country allowlist (the same mechanism as A-1).
- Before opening the EU/UK: GDPR baseline (records of processing, DPIA for financial and receipt data, consent mode for analytics, DSAR process, SCC review).
- Legal counsel to confirm. This review is not legal advice.

**Required documentation changes.** SECURITY §9, PRD §7 and §10 (new Q8).

### P-2 · Children under DPDP — **High** · Decided (D-05)

**Current design.** "Not directed at children; age gate to confirm with counsel."

**Identified risk.**
- DPDP defines a child as **under 18**. Processing a child's data requires verifiable parental consent, and tracking/behavioural monitoring of children is restricted.
- Families and students are target segments, so minors will try to sign up.

**Decision.** 18+ only at the initial launch. The full requirements are in SECURITY §9.1:
- eligibility rules
- a neutral age-declaration screen; only the boolean result, its time and the policy version are stored
- a server-enforced onboarding gate, since blocking functions are deferred (A-3)
- immediate deletion of accounts that declare under 18
- handling of reported underage users
- a guest-portal declaration
- store age-rating settings.

**Not a compliance guarantee.** A self-declaration does not by itself establish legal compliance. It reduces, but does not eliminate, the chance of processing a child's data.

**Legal review required** before launch on:
- whether a self-declaration is a sufficient measure under the DPDP Act and Rules
- verifiable parental consent if minors are ever admitted
- **placeholder members who may be minors** (for example, children on a family trip entered by an adult): their names are a child's personal data
- retention of the age-declaration record
- store age-rating choices.

**Required documentation changes.** SECURITY §9.1, DATABASE_SCHEMA §2.1, API_DESIGN §5 and §7.5, PRD §5. *Applied.*

### P-3 · Account deletion completeness — **High** · Applied

**Current design.** Delete profile and identifiers. Pseudonymise member documents. Retain shared financial records.

**Identified risk.**
- **Google Play** requires an in-app deletion path **and a web link** to request deletion. **Apple** requires in-app deletion initiation. Missing either risks store rejection.
- Undefined:
  - what happens when the user owns groups
  - free text written by or about the user (expense titles, notes) remains
  - deleted data persists in backups
  - the deletion timeline.

**Recommended decision.**
1. In-app deletion plus a web deletion-request page (sign-in required) on the guest host.
2. Owned groups: the user transfers ownership first. If they don't, ownership auto-transfers to the longest-standing ADMIN, else the longest-standing MEMBER (logged). A group with no other user members is deleted with the account.
3. Disclose before confirmation that shared records and free text in shared groups remain, pseudonymised.
4. Complete deletion within 30 days. Backups expire within their 35-day retention; disclosed.
5. Delete avatars, devices, notifications and the auth user. Revoke tokens.

**Required documentation changes.** SECURITY §9, DATABASE_SCHEMA §6, DEVELOPMENT_ROADMAP 1.4.

### P-4 · Placeholder members are third-party personal data — **Medium** · Applied

**Current design.** Any admin can add a named placeholder.

**Identified risk.** Placeholders hold personal data (a name, and linked spending) of people who never agreed to the service.

**Recommended decision.**
- Placeholders store a display name only. No phone, email or contact upload.
- They can be renamed, and removed at zero balance.
- Once claimed, the person controls the profile.
- A support process handles erasure requests from non-users: pseudonymise the name.

**Required documentation changes.** SECURITY §9.

### P-5 · Uploaded receipt security — **Medium** · Applied

**Current design.** MIME allowlist, size cap, magic-byte check, EXIF stripped client-side "where feasible", malware scanning an open risk.

**Identified risk.**
- Client-side stripping is bypassable and inconsistent.
- PDFs can carry active content.
- Receipts contain addresses, partial card numbers, GSTINs and phone numbers.
- Guest access to receipts is undefined.
- Sending receipts to AI providers (Phase 3) is a new disclosure.

**Recommended decision.**
- A Storage trigger **re-encodes images server-side**. This strips all metadata and neutralises polyglot files. Only the sanitised copy is kept.
- **PDFs are not accepted** until server-side malware scanning exists.
- Guests cannot read receipts by default.
- Receipts follow their expense's retention and are deleted on group deletion.
- AI processing of receipts only with explicit per-upload consent.

**Required documentation changes.** SECURITY §5, DATABASE_SCHEMA §2.13.

### P-6 · Logs and telemetry — **Medium** · Applied

**Current design.** No PII in application logs.

**Identified risk.**
- Platform request logs (Cloud Run / Functions) record client IP and user agent automatically.
- Firebase Analytics collects device identifiers.
- Crashlytics collects device data.
- None of this is in the data inventory.

**Recommended decision.**
- Add these to the data inventory.
- Keep the default 30-day log retention.
- Restrict log access via IAM.
- Disable advertising-ID collection.
- Use analytics consent mode where required (P-1).
- Treat `uid` as pseudonymous personal data.

**Required documentation changes.** SECURITY §9.

---

## 10. Decision status

| # | Decision | Finding | Status | Where applied |
|---|---|---|---|---|
| D-01 | Firestore, Functions, Storage region `asia-south1` | R-1 | **Approved**, planned production region. No resources created | ARCHITECTURE §6, PRD §7, DEVELOPMENT_ROADMAP 1.0 |
| D-02 | Layered authentication; phone OTP India (+91) first via country allowlist; Firebase UID is the identity | A-1 | **Approved** | SECURITY §2, ARCHITECTURE §6, PRD §4/§5, DATABASE_SCHEMA §2.18, API_DESIGN §7.5 |
| D-03 | Firebase Authentication with Identity Platform | A-3 | **Deferred**. Analysis done; recommendation: standard Firebase Auth for MVP, no paid upgrade without approval | This file A-3; SECURITY §2/§7; ARCHITECTURE §6 |
| D-04 | Launch markets | P-1 | **Approved**: India first, staged international expansion, EU/UK only after GDPR work | SECURITY §9, PRD §7/§10 |
| D-05 | Minimum age | P-2 | **Approved**: 18+ at initial launch. **Legal review pending** | SECURITY §9.1, DATABASE_SCHEMA §2.1, API_DESIGN §7.5 |
| D-06 | Rounding tie-break | I-3 | **Approved**: per-group allocation-sequence rotation (`allocate_v1`); shared vectors added | DATABASE_SCHEMA §3.2, `contracts/ledger-vectors/v1/` |

## 11. Decision log

| ID | Date | Decision | Decided by | Rationale | Consequences / follow-ups |
|---|---|---|---|---|---|
| D-01 | 2026-12-08 | `asia-south1` (Mumbai) is the planned production region for Firestore `(default)`, Cloud Functions and the default Storage bucket, in all environments | Owner | Primary market is India; Firestore location is permanent; multi-regions exist only in NA/EU and would slow India; global users mitigated by offline-first UI | Revisit trigger (non-India > ~30% MAU and p95 save > 1.5 s); `dataRegion` reserved for regional homing; feature availability to verify before project creation; **no Firebase resources created** |
| D-02 | 2026-12-08 | Google, Apple and email sign-in for all users; phone OTP for India (+91) only at first, through a country allowlist that can be extended; Firebase UID is the only identity | Owner | Works worldwide without SMS cost; phone OTP is familiar in India; allowlist limits SMS fraud and cost | Allowlist enforced in three layers (Firebase SMS region policy, `config/auth` for the client, server check at onboarding); adding a country needs cost, fraud and market review |
| D-03 | 2026-12-08 | Identity Platform upgrade **deferred**. Recommendation: standard Firebase Authentication for the MVP | Owner (deferral); engineering (recommendation) | Verified: SMS region policy works on standard Auth; MFA, blocking functions, App Check for Auth and anonymous auto-clean-up need Identity Platform, and none is required for MVP; MAU cost identical below 50k MAU; SMS dominates cost either way | Compensating controls documented; four upgrade triggers defined; no paid service enabled without approval |
| D-04 | 2026-12-08 | India first; international expansion in stages; EU/UK only after GDPR compliance work | Owner | Focus, lower compliance surface, matches region and SMS allowlist | Store distribution limited to India at launch; architecture stays global (currencies, time zones, locales, `dataRegion`, allowlists); legal review on incidental foreign users of web links |
| D-05 | 2026-12-08 | 18+ only at initial launch, with an age declaration and account-handling rules | Owner | DPDP treats under-18s as children needing verifiable parental consent | Self-declaration is **not** a compliance guarantee; legal review items listed in P-2 and SECURITY §9.1 |
| D-06 | 2026-12-08 | Leftover-unit tie-break by per-group allocation-sequence rotation (`allocate_v1`), replacing lowest-`memberId` | Owner (approach); engineering (exact algorithm) | Bounded, explainable fairness; pure integer arithmetic gives identical Dart/TS behaviour; no crypto dependency; hash ordering only statistically fair | `allocationSeq` stored per expense and reused on edits; previews may differ by ≤ 1 minor unit per member; aliasing limits documented; 31 shared vectors |

## 12. Documentation changed by this review

- **Modified:** PRD.md, ARCHITECTURE.md, DATABASE_SCHEMA.md, SECURITY.md, API_DESIGN.md, DEVELOPMENT_ROADMAP.md, CLAUDE.md, README.md.
- **Created:** this file and `contracts/ledger-vectors/v1/allocation-vectors.json`.
- All changes are uncommitted on top of local commit `2404cac`.
