# GROUPMATE+ — Architecture

| Field | Value |
|---|---|
| Status | Draft v0.3 (amended by ADRs 0003 and 0006, Phase 1.1 decisions) |
| Last updated | 2026-12-13 |
| Related | [PRD.md](PRD.md), [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md), [SECURITY.md](SECURITY.md), [API_DESIGN.md](API_DESIGN.md) |

---

## 1. Architectural principles

1. **Modular monolith.** One Firebase project per environment, one Cloud Functions codebase, one Flutter app, two small Next.js apps. Modules are separated by folders and interfaces, not by network boundaries. No microservices.
2. **Server is the source of truth for money.** Clients never write financial documents directly. They call Cloud Functions, which validate, compute splits, update balances and write audit records in a single Firestore transaction.
3. **Direct client writes only for low-risk data**, guarded by Firestore Security Rules (tasks, poll votes, bookings metadata; Phase 2). Profiles are server-written through callables ([ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)), so Phase 1 has no direct client writes.
4. **One trust boundary.** Privileged code runs only in Cloud Functions. The Next.js apps and the Flutter app hold no Admin SDK, service account, or secret.
5. **Deterministic, cross-platform ledger math**, verified by shared golden test vectors.
6. **Offline-tolerant**, not offline-authoritative: the device can queue commands, the server decides.
7. **Minimal dependencies.** Every new package needs a stated reason in the PR.

## 2. System architecture

```
                 ┌──────────────────────┐   ┌──────────────────────┐   ┌──────────────────────┐
                 │  Flutter mobile app  │   │  Guest Web Portal    │   │  Admin Web Panel     │
                 │  Android / iOS       │   │  Next.js (static)    │   │  Next.js (static)    │
                 │  Riverpod · GoRouter │   │  Firebase JS SDK     │   │  Firebase JS SDK     │
                 │  Drift (outbox)      │   │  Anonymous auth      │   │  Staff auth + MFA    │
                 └──────────┬───────────┘   └──────────┬───────────┘   └──────────┬───────────┘
                            │ App Check: Play Integrity / App Attest / reCAPTCHA Enterprise
                            ▼                          ▼                          ▼
 ┌─────────────────────────────────────────────────────────────────────────────────────────────┐
 │                              Firebase project (per environment)                             │
 │                                                                                             │
 │  Firebase Auth ──► custom claims (platformRole for staff only)                              │
 │                                                                                             │
 │  Cloud Functions (2nd gen, TypeScript, asia-south1)                                         │
 │   ├─ Callable API  (groups, members, invitations, expenses, settlements, reports, admin)    │
 │   ├─ Firestore triggers (notifications fan-out, activity side effects)                      │
 │   └─ Scheduled jobs (balance reconciliation, invitation expiry, cleanup)                    │
 │                                                                                             │
 │  Cloud Firestore (asia-south1)  ◄── Security Rules (deny financial writes from clients)     │
 │  Cloud Storage   (asia-south1)  ◄── Storage Rules (membership via firestore.get)            │
 │  Cloud Messaging (push)                                                                     │
 │  Firebase Hosting: guest site, admin site (separate sites, separate headers)                │
 └─────────────────────────────────────────────────────────────────────────────────────────────┘
```

### Environments

| Environment | Firebase project | Purpose |
|---|---|---|
| local | Firebase Emulator Suite, project id `demo-groupmate` (never contacts real services) | Day-to-day development and all automated tests, including CI |
| dev | id decided at milestone 1.1 step 8 with PRD Q6 (P11-D3) | Shared integration, test devices |
| staging | id decided with dev; created before the closed beta | Release candidates, production-like rules and App Check enforcement |
| prod | id decided with dev; created before launch | Production |

Project ids are globally unique and can never be renamed, and they appear in the default Hosting domain used by email sign-in links. Projects are created manually by the owner; nothing in this repository creates cloud resources.

## 3. Repository structure

```
GROUPMATE-PLUS/
├── apps/
│   ├── mobile/                 # Flutter app (Android + iOS)
│   ├── guest_web/              # Next.js Guest Web Portal
│   └── admin_web/              # Next.js Admin Web Panel
├── functions/                  # Cloud Functions (TypeScript) — the only privileged code
│   └── src/
│       ├── modules/            # groups, members, invitations, expenses, settlements, ...
│       ├── ledger/             # pure deterministic money & split math (no Firebase imports)
│       └── shared/             # validation, errors, idempotency, auth guards, logging
├── firebase/
│   ├── firestore.rules
│   ├── firestore.indexes.json
│   ├── storage.rules
│   └── tests/                  # Security rules tests (emulator)
├── contracts/                  # Cross-platform contracts consumed by functions, mobile and web
│   ├── currencies.json         # Pinned ISO 4217 table: exponent, maxAmountMinor, enabled
│   ├── error-codes.json        # Stable error reason codes
│   └── ledger-vectors/         # Golden ledger input/output vectors, per algorithmVersion
├── tests/
│   └── e2e/                    # Cross-app end-to-end tests (later phases)
├── scripts/                    # Dev tooling only (emulator seed, checks). No prod mutations.
├── docs/
│   ├── adr/                    # Architecture Decision Records
│   └── diagrams/
├── firebase.json               # At repo root: Firebase CLI convention (created in Phase 1)
├── .firebaserc                 # Project aliases only — no secrets (created in Phase 1)
├── .gitignore  .gitattributes  .editorconfig
└── README.md  CLAUDE.md  PRD.md  ARCHITECTURE.md  DATABASE_SCHEMA.md
    SECURITY.md  API_DESIGN.md  DEVELOPMENT_ROADMAP.md
```

### Changes from the initially proposed structure, and why

| Change | Reason |
|---|---|
| Added `functions/src/ledger/` as a pure module | Money math must be testable without Firebase, and is the one piece that must be bit-for-bit deterministic |
| Added top-level `contracts/` (currencies, error codes, ledger golden vectors) | Flutter computes split **previews** in Dart; the server computes the authoritative result in TypeScript. One shared set of JSON vectors is run by both test suites so the implementations cannot drift. The currency table and error codes are **runtime** data every app needs, so they cannot live under `tests/`; a currency-exponent disagreement between platforms would misstate amounts by 10× or 100× (PHASE_0_REVIEW GL-1). Each app copies or generates from these files at build time |
| **No** shared `packages/` TypeScript workspace | Firebase deploys `functions/` in isolation and does not resolve local workspace packages cleanly. The web apps do not compute money (they display server-computed values), so there is nothing worth sharing yet. Revisit if duplication appears |
| `guest_web` and `admin_web` kept as **separate** apps | Admin code, routes and bundles are never shipped to guests; they deploy to separate Hosting sites with separate headers and can be access-restricted independently |
| `firebase.json` at repo root, rules in `firebase/` | Root `firebase.json` is the Firebase CLI default; rules and their tests live together under `firebase/` |
| `firebase/tests/` for rules tests | Rules are security code and get their own test suite run against the emulator |

Directories are created in Phase 1 by the respective toolchains (`flutter create`, `create-next-app`, `firebase init`), not as empty placeholders now.

## 4. Flutter application architecture

### 4.1 Layers (per feature)

```
presentation  →  application  →  domain  ←  data
(widgets,        (Riverpod        (entities,    (repositories impl,
 screens,         notifiers,       value         Firestore/Functions/
 GoRouter         use cases)       objects,      Drift data sources,
 routes)                           repository    DTO ↔ entity mappers)
                                   interfaces)
```

- `domain` has no Flutter or Firebase imports. Pure Dart. Contains `Money`, `CurrencyCode`, `SplitRule`, and the **preview** split calculator.
- `data` is the only layer that imports `cloud_firestore`, `cloud_functions`, `firebase_storage`, `drift`.
- `application` exposes Riverpod providers/notifiers; widgets never call repositories directly.
- `presentation` is Material 3, uses `ThemeData` with a single color scheme seed, `go_router` for navigation and deep links.

### 4.2 Folder layout

```
apps/mobile/lib/
├── main.dart                       # bootstrap per flavor
├── app/                            # MaterialApp.router, theme, router, flavors
├── core/                           # cross-cutting: money, errors, result types, logging,
│                                   # connectivity, l10n, firebase init, outbox engine
└── features/
    ├── auth/
    ├── profile/
    ├── groups/
    ├── members/
    ├── invitations/
    ├── expenses/
    ├── balances/
    ├── settlements/
    ├── activity/
    ├── tasks/          # Phase 2
    ├── polls/          # Phase 2
    ├── bookings/       # Phase 2
    ├── documents/      # Phase 2
    └── notifications/  # Phase 2
        each with: data/  domain/  application/  presentation/
```

Rules: a feature may depend on `core/` and on another feature's `domain/` only. No imports of another feature's `data/` or `presentation/`. Enforced in review and, later, with a lint/import check script.

### 4.3 Key choices

| Concern | Choice | Notes |
|---|---|---|
| State | Riverpod (with code generation only if it earns its keep) | Decide `riverpod_generator` in Phase 1 ADR |
| Navigation | GoRouter | Auth-guarded redirects; deep links `/groups/:groupId`, `/join` |
| Immutable models | `freezed` + `json_serializable` | Standard, avoids hand-written equality |
| Local DB | Drift (SQLite) | Outbox + drafts only (see §8) |
| Flavors | `dev`, `staging`, `prod` | Separate Firebase configs. Android `applicationId` and iOS bundle id are the **same lowercase, domain-based identifier** (prod), with `.dev` / `.staging` suffixes; the identifier is decided at milestone 1.1 step 8, before any Firebase app registration (P11-D4) |
| Crash reporting | Firebase Crashlytics | No PII in custom keys |
| Phone input | libphonenumber-based package (Phase 1 ADR) | E.164 only; no 10-digit assumption |
| Formatting | Locale-driven number/currency formatting; digit counts from `contracts/currencies.json` | Lakh grouping appears naturally for `en-IN`/`hi-IN`; never hard-coded |
| Layout direction | `start`/`end` (directional) everywhere | Keeps RTL locales possible later |

## 5. Next.js architecture

Both web apps are **thin clients** over the same Callable API and Firestore rules as mobile.

| Aspect | Guest Web Portal | Admin Web Panel |
|---|---|---|
| Users | Invited guests (anonymous Firebase Auth bound to an invitation) | Staff with `platformRole` custom claim + MFA |
| Rendering | Static export (`output: 'export'`) on Firebase Hosting | Static export on a separate Hosting site |
| Data access | Callable functions; limited Firestore reads allowed by guest rules | Admin callables only; **no direct Firestore writes** |
| Money math | None — displays server-computed amounts | None |
| Privileged credentials | None | None — admin power comes from claims checked server-side |
| Firestore cache | Memory-only (nothing persists after revocation or tab close) | Memory-only |
| Third-party scripts | None on `/join`; none elsewhere in MVP | None |
| Security headers | Hash-based CSP generated at build time (no `'unsafe-inline'`; see [SECURITY.md](SECURITY.md) §6), `Referrer-Policy: no-referrer`, HSTS, `X-Frame-Options: DENY` | Same, plus `noindex` |

Layout (each app):

```
apps/guest_web/
├── src/app/            # App Router routes
├── src/features/       # feature folders mirroring mobile names
├── src/lib/firebase/   # client SDK init, callable wrappers, App Check
└── src/lib/format/     # INR/currency display formatting from minor units
```

**Why static export and no server-side Admin SDK:** keeping the web apps free of server credentials means there is exactly one privileged runtime (Cloud Functions) to secure and audit. If SSR becomes necessary (SEO is irrelevant for both apps), revisit with Firebase App Hosting and an ADR.

**Known constraint:** static export cannot use nonce-based CSP, and Next.js emits inline bootstrap scripts. A build step therefore hashes every inline script per page and writes the hashes into Hosting headers. If that proves impractical, the guest portal moves to App Hosting (nonces) by ADR (PHASE_0_REVIEW G-3).

## 6. Firebase architecture

| Service | Use | Key configuration |
|---|---|---|
| Authentication (standard tier; Identity Platform deferred, D-03) | Google, Apple, email (all countries); phone OTP via country allowlist, India (+91) at launch (D-02); Anonymous (guest web); admin (Phase 4): Google Workspace sign-in with Workspace-enforced 2-Step Verification | SMS region policy in allowlist mode, mirrored by `config/auth` and an onboarding server check; onboarding gate (18+, terms) instead of blocking functions; App Check not enforced on the Auth API on this tier |
| Firestore | Primary database | Native mode, `(default)` database in `asia-south1`; PITR in prod; daily managed backups retained 35 days, stored in `asia-south1` (backups stay in the database's location). A prod-only **export copy** to `asia-south2` is decided on the pre-launch checklist and follows the same 35-day limit ([ADR 0006](docs/adr/0006-backup-and-second-region-export.md)); index exemptions for uid-keyed maps |
| Functions | All financial and privileged operations | 2nd gen, Node.js LTS: Node 24 if Cloud Functions supports it when the functions skeleton is built, otherwise Node 22 with a dated upgrade task before its end of life (P11-D13), region set once via `setGlobalOptions({ region: "asia-south1" })` and checked in CI; `enforceAppCheck: true` on callables; `minInstances: 0` in dev/staging; prod `minInstances: 1` only for the hottest callables if latency data justifies the cost; `maxInstances` caps everywhere |
| Storage | Receipts and booking documents (Phase 2); uploaded avatars in Phase 2, initials only in the MVP ([ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)) | Default bucket created in `asia-south1`; size and MIME limits in rules; server-side image re-encoding |
| Messaging | Push notifications | Tokens stored per device under the user |
| App Check | Attest genuine clients | Play Integrity, App Attest (DeviceCheck fallback), reCAPTCHA Enterprise on web; enforced on Functions, Firestore, Storage |
| Hosting | Guest and admin sites | Two sites, security headers in `firebase.json` |
| Crashlytics / Performance | Mobile quality | |

### Region decision (approved — decision D-01, 2026-12-08)

- **Choice:** `asia-south1` (Mumbai) is the **planned production region** for Firestore, Functions and Storage, and is used in all environments so dev and staging behave like prod. The Firestore location **cannot be changed** after creation. No Firebase resources have been created yet; the owner creates them in milestone 1.1 (dev) and later (staging, prod).
- **India latency:** rough estimate 10–50 ms round trip (unmeasured).
- **Global latency:** rough estimates (unmeasured): Europe 110–160 ms, US 190–260 ms. Reads come from the cache and listeners, and writes go through the outbox with optimistic UI. Each callable costs one client↔function round trip; Functions and Firestore are co-located, so the transaction itself is local.
- **Why not a multi-region location:** Firestore multi-regions exist only in North America and Europe; they would add ~150–250 ms for the primary market.
- **Why not `asia-south2` (Delhi) as primary:** it is the candidate location for the prod export copy instead (not a managed-backup copy; ADR 0006); Mumbai has the broader service footprint.
- **Before creating the prod project:** verify that TTL, PITR, managed backups and App Check enforcement are available in the location.
- **Revisit trigger:** non-India users exceed ~30% of monthly active users **and** p95 save latency outside India exceeds 1.5 s.
- **Future path:** each group carries an immutable `dataRegion`. New groups could be homed in Firestore *named databases* in other locations; a group lives entirely in one database, so no cross-database transactions are needed. Users, invitations and a group index stay in the default database. Nothing of this is built now.

### Cloud Functions internal structure

```
functions/src/
├── index.ts                    # exports only; no logic
├── modules/
│   ├── groups/       handlers.ts  service.ts  schema.ts
│   ├── members/
│   ├── invitations/
│   ├── expenses/
│   ├── settlements/
│   ├── balances/                # apply deltas, reconcile job
│   ├── activity/
│   ├── notifications/           # Phase 2
│   ├── reports/                 # Phase 2
│   └── admin/                   # Phase 4
├── ledger/                      # pure: money, allocation, splits, fx, simplify
└── shared/                      # auth guards, zod schemas, errors, idempotency, logger, clock
```

Each handler: **authenticate → App Check → validate input (zod) → authorise (role lookup) → idempotency check → transaction (read, compute via `ledger/`, write entity + revision + balance delta + activity + idempotency record) → respond.**

## 7. Data flow

### 7.1 Create expense (online)

```
Mobile                          Cloud Function createExpense                 Firestore
  │ build draft, preview split     │                                            │
  │ (Dart ledger, same rules)      │                                            │
  │── callable {requestId, ...} ──►│ auth, App Check, zod validate              │
  │                                │ BEGIN TRANSACTION                          │
  │                                │  read idempotency/{uid}_{requestId} ──────►│
  │                                │  read group (roles, status)    ───────────►│
  │                                │  read balances/current (lastSeq, hash) ───►│
  │                                │  compute allocations (ledger/)             │
  │                                │  assert Σpaid = Σshares = total            │
  │                                │  create ledger_entries/EXP_{id}_v1 ───────►│
  │                                │   (seq = lastSeq+1, lines Σ = 0, hash)     │
  │                                │  write expense v1, revision 1  ───────────►│
  │                                │  update balances (net, lastSeq, hash) ────►│
  │                                │  write activity_log, idempotency record ──►│
  │                                │  (group document is NOT written)           │
  │                                │ COMMIT                                     │
  │                                │ trigger: lastActivityAt (≤ 1 / 60 s)       │
  │◄── {expenseId, version, alloc} │                                            │
  │ snapshot listeners update UI ◄─┼────────────────────────────────────────────│
```

If the server result differs from the client preview (e.g. a member was removed meanwhile), the server result wins and the UI shows the server allocation.

### 7.2 Create expense (offline)

1. Draft saved to Drift; command `{uid, requestId, name: createExpense, payload}` appended to the **outbox** with status `PENDING`. The outbox is partitioned per `uid`: commands are only ever sent while the same account is signed in.
2. UI shows the expense as "Waiting to sync" from the outbox, not from Firestore.
3. On connectivity, the outbox worker sends commands **one at a time per group**, in FIFO order, with jittered exponential backoff on `aborted`, `resource-exhausted`, `unavailable` and `deadline-exceeded`. Retries reuse the same `requestId`, so duplicates are impossible. This also limits contention on the group's balance document when several members reconnect at once.
4. On success, the outbox row is deleted; Firestore listeners show the real document.
5. On a permanent error (validation, permission, member removed), the row is marked `FAILED` and surfaced to the user to edit (which assigns a **new** `requestId`) or discard. Never retried silently. `GROUP_LEDGER_FROZEN` keeps the command queued.
6. Commands older than 7 days are not sent automatically; the user is asked to review them.

### 7.3 Settlement

```
Payer: recordSettlement (status PENDING_CONFIRMATION, balances untouched)
   └─ optional: open UPI app via upi:// intent  (no state change from this)
Receiver: confirmSettlement → transaction creates ledger entry STL_{id}_CONFIRMED, updates balances, writes audit
          or rejectSettlement → no balance change
```

### 7.4 Guest access (Phase 2)

```
Organizer → createInvitation(type GUEST, targetMemberId) → link https://<guest-host>/join#t=<token>
Guest browser → /join (no third-party scripts) reads fragment, history.replaceState
             → anonymous sign-in → user taps "Join" → redeemInvitation(token)
             → server binds anon uid to the member slot, superseding any previous guest uid
               (previous uid removed + its anonymous account deleted, GUEST_DEVICE_CHANGED logged)
             → group.memberRoles[uid] = GUEST, guestAccess[uid].expiresAt (never memberUids, ADR 0007)
             → guest reads allowed subset by direct get; guests cannot list groups
Revocation → revokeInvitation → server removes uid from group maps, revokes and deletes the
             anonymous user; rules deny immediately; guest web uses a memory-only Firestore cache
```

## 8. Offline-first strategy

| Data | Offline mechanism | Rationale |
|---|---|---|
| Reads (groups, expenses, balances, activity) | Firestore SDK persistent cache | Already built-in; do **not** duplicate Firestore into SQLite |
| Financial commands (create/edit/void expense, record/confirm settlement) | Drift **outbox** + callable on reconnect | Callables do not work offline; commands must survive app kills; idempotency key makes retries safe |
| Expense drafts | Drift | User can start an expense without connectivity and finish later |
| Low-risk direct writes (tasks, poll votes; Phase 2) | Firestore SDK offline write queue | Rules validate when synced |
| Profile edits | None: `updateProfile` callable, requires connectivity | Rare; server keeps member copies consistent and logs UPI ID changes (ADR 0003) |
| Balances while offline | Show last synced server balance + a "pending" overlay computed from outbox previews | Clearly labelled as provisional |
| Balance listeners | Attached only while a group screen is open | Each balance update costs one read per listening client |

Conflict rules:

- **Expense edits** carry `expectedVersion`. If the server version moved, the server rejects with `VERSION_CONFLICT`; the app shows both versions and asks the user to reapply.
- **Settlements** cannot conflict on balances because they only apply on confirmation, server-side.
- **Tasks/polls**: last-write-wins per field is acceptable; poll votes are one document per voter.

## 9. Module responsibilities

| Module | Owns | Writes via | Phase |
|---|---|---|---|
| auth | Sign-in, session, account deletion request | Firebase Auth + callable `requestAccountDeletion` | 1 |
| profile | Display name, initials avatar (uploaded photo in Phase 2), optional UPI ID, preferences | Callables `completeOnboarding`, `updateProfile` | 1 |
| groups | Group lifecycle, settings, base currency | Callables | 1 |
| members | Membership, roles, placeholder members, claiming | Callables | 1 |
| invitations | Token issue, preview, redeem, revoke, expiry | Callables + scheduled job | 1 (members) / 2 (guests) |
| expenses | Expenses, refunds, splits, revisions | Callables only | 1 |
| balances | Net balances, reconciliation, simplification | Server only (inside expense/settlement transactions) | 1 |
| settlements | Record, confirm, reject, cancel | Callables only | 1 |
| activity | Activity feed and financial audit trail | Server only | 1 |
| tasks | Tasks and assignments | Direct (rules) | 2 |
| polls | Polls; votes | Poll create/close via direct (rules); votes direct, one doc per voter | 2 |
| bookings | Booking records, deposits, refundable amounts; links to expenses | Direct (rules) for metadata; money only through linked expenses/refunds | 2 |
| documents | Receipts and attachments metadata + Storage | Direct metadata (rules) + Storage rules | 2 |
| notifications | In-app notifications, FCM fan-out | Server only | 2 |
| reports | Final group report generation | Callable | 2 |
| ai | OCR, NL entry, summaries | Callable; suggestions only, user confirms before any financial write | 3 |
| admin | Support tooling, abuse handling | Admin callables, audited | 4 |
| subscriptions | Entitlements from verified store receipts | Server only | 5 |

## 10. Ledger algorithms (summary)

Full definitions and examples live in [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3. Summary:

- **Allocation primitive (`allocate_v1`):** largest-remainder allocation of an integer total across integer weights. Equal remainders are ordered by a deterministic **rotation**: members are arranged by `memberId`, and the starting point is `allocationSeq mod n`, where `allocationSeq` is a per-group number assigned once when the expense is created and reused on every edit (decision D-06). Every split type reduces to this primitive. Shared vectors: `contracts/ledger-vectors/v1/`.
- **Equal:** weights all 1. **Percentage:** weights in basis points (sum = 10 000). **Custom:** integer share weights. **Unequal:** exact amounts, must sum to total (no rounding).
- **Multi-payer:** payer amounts are exact and must sum to total.
- **FX (Phase 2):** `convertedTotal = round_half_even(total × rate)` computed with integer arithmetic; payer and share allocations are both re-allocated from `convertedTotal`, so they sum to it exactly.
- **Refunds:** positive amounts with `receivers` and a required `refundOf` reference; by default allocated in proportion to the original's shares; capped at the original amount. Sign is applied only when building journal lines.
- **Journal:** every balance change is one immutable `ledger_entries` document with a deterministic id (no double application), a contiguous per-group `seq` and a hash chain. `balances/current` caches Σ journal. Edits and voids reverse the **stored** effect of the previous version; each expense records its `algorithmVersion`.
- **Simplified settlement:** deterministic greedy matching of largest debtor to largest creditor (tie-break by `memberId`; no money is allocated here, so no fairness issue), producing at most *n − 1* transfers. It is a suggestion and does not change the ledger.
- **Arithmetic:** TypeScript uses `BigInt` for intermediate products; Dart uses 64-bit `int` (mobile only; Flutter web is not a target). Currency exponents and limits come only from `contracts/currencies.json`; balances are kept within JavaScript's safe-integer range.

## 11. Cross-cutting concerns

- **Errors:** typed error codes shared across platforms (see [API_DESIGN.md](API_DESIGN.md) §5).
- **Logging:** structured JSON logs; log `groupId`, `requestId`, operation, outcome; never phone numbers, names, UPI IDs, tokens.
- **Time:** server timestamps for all audit fields; client-provided `occurredOn` (expense date) is a calendar date string, not a timestamp, validated against UTC+14 (no India-specific bound). Each group has an IANA `timeZone` used for reports, reminders and "today" boundaries; per-user display uses the device time zone.
- **IDs:** Firestore auto-IDs for entities; `requestId` is a client-generated UUID v4.
- **Feature flags:** a server-written `config/flags` document read by clients; no third-party flag service in MVP.
