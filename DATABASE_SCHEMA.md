# GROUPMATE+ — Database Schema (Cloud Firestore)

| Field | Value |
|---|---|
| Status | Draft v0.1 (Phase 0) |
| Last updated | 2026-12-08 |
| Database | Cloud Firestore, Native mode, `asia-south1` (pending confirmation, PRD Q1) |
| Related | [ARCHITECTURE.md](ARCHITECTURE.md), [SECURITY.md](SECURITY.md), [API_DESIGN.md](API_DESIGN.md) |

---

## 1. Conventions

| Item | Convention | Example |
|---|---|---|
| Collection names | `snake_case`, plural | `activity_logs` |
| Field names | `camelCase` | `amountMinor` |
| Money fields | integer, suffix `Minor`, always paired with a currency code field | `amountMinor: 125050`, `currency: "INR"` |
| Currency codes | ISO 4217 alpha-3 string | `"INR"`, `"USD"` |
| Timestamps | Firestore `timestamp`, suffix `At`, set by server (`FieldValue.serverTimestamp()`) | `createdAt` |
| Calendar dates | `string` `YYYY-MM-DD`, suffix `On` (no timezone ambiguity) | `occurredOn: "2026-12-05"` |
| IDs | Firestore auto-ID strings; foreign keys suffixed `Id` / `Uid` | `groupId`, `createdByUid` |
| Enums | `SCREAMING_SNAKE_CASE` strings | `"PENDING_CONFIRMATION"` |
| Decimal non-money values | `string` decimal (never `double`) | FX rate `"83.4567"` |
| Versioning | integer `version`, starts at 1, +1 on every server mutation | optimistic concurrency |

`uid` = Firebase Auth user id. `memberId` = id of a member *within a group*; a member may have no `uid` (placeholder) — see §2.3.

**Writer** column below: `server` = only Cloud Functions (Admin SDK) write; `client` = direct client writes allowed and constrained by rules.

### Type legend

`string`, `int` (64-bit integer), `bool`, `timestamp`, `map`, `array<T>`, `string?` (nullable).

## 2. Collections

### 2.0 Overview and relationships

```
users/{uid}                                        writer: client (limited fields) + server
  ├─ private/contact                               writer: server
  ├─ devices/{deviceId}                            writer: client (own)               Phase 2
  └─ notifications/{notificationId}                writer: server (client may set readAt) Phase 2

groups/{groupId}                                   writer: server
  ├─ members/{memberId}                            writer: server                     (group_members)
  ├─ expenses/{expenseId}                          writer: server                     (expenses + expense_splits)
  │    └─ revisions/{revisionNo}                   writer: server                     (edit history)
  ├─ balances/current                              writer: server
  ├─ settlements/{settlementId}                    writer: server
  │    └─ events/{eventId}                         writer: server                     (state history)
  ├─ activity_logs/{logId}                         writer: server
  ├─ tasks/{taskId}                                writer: client                     Phase 2
  ├─ polls/{pollId}                                writer: client                     Phase 2
  │    └─ votes/{uid}                              writer: client (own vote)          Phase 2
  ├─ bookings/{bookingId}                          writer: client + server fields     Phase 2
  └─ documents/{documentId}                        writer: client (metadata)          Phase 2

invitations/{tokenHash}                            writer: server
  └─ redemptions/{uid}                             writer: server
subscriptions/{uid}                                writer: server                     Phase 5
idempotency_keys/{uid}_{requestId}                 writer: server (TTL)
admin_audit_logs/{logId}                           writer: server                     Phase 4
config/{docId}                                     writer: server / console
```

**Relationship rules**

- A `group` has many `members`; a `user` can be a member of many groups. The many-to-many link is the member document plus the denormalised `memberUids` / `memberRoles` on the group.
- An `expense` belongs to one group and references members by `memberId`. Its per-member split rows (the `expense_splits` module) are **embedded** in the expense as `allocations` — see §2.5 for why.
- A `refund` is an expense with `kind: "REFUND"` and `refundOfExpenseId` and/or `bookingId`.
- A `settlement` references two members of the same group.
- A `booking` links to expenses and refunds by id; its received-refund totals are server-maintained.
- A `document` links to one entity (`expense`, `booking`, `task`) in the same group.

Group-scoped data lives in **subcollections** so that security rules can authorise on the path's `groupId` with one group-document lookup, and so that deleting/archiving a group is scoped.

### 2.1 `users/{uid}`

Private to the user. Other members see the denormalised `displayName` / `avatarUrl` on the member document, never this document.

| Field | Type | Writer | Notes |
|---|---|---|---|
| `displayName` | string | client | 1–50 chars |
| `avatarUrl` | string? | client | Storage path under `users/{uid}/avatar/` |
| `locale` | string | client | e.g. `"en-IN"` |
| `defaultCurrency` | string | client | ISO 4217 |
| `upiId` | string? | client | Optional VPA. Only shared to a group if `shareUpiIdWithGroups` is true |
| `shareUpiIdWithGroups` | bool | client | Default `false` |
| `status` | string | server | `ACTIVE` \| `DELETION_REQUESTED` \| `DELETED` |
| `createdAt` / `updatedAt` | timestamp | server / client(serverTimestamp) | |

`users/{uid}/private/contact` (server-written, owner-readable): `phoneE164`, `email`, `verifiedAt`. Kept separate so a profile update can never touch identifiers.

### 2.2 `groups/{groupId}`

| Field | Type | Notes |
|---|---|---|
| `name` | string | 1–80 chars |
| `description` | string? | ≤ 500 chars |
| `type` | string | `TRIP` \| `HOME` \| `FAMILY` \| `OFFICE` \| `EVENT` \| `OTHER` |
| `baseCurrency` | string | ISO 4217; immutable once any expense exists |
| `status` | string | `ACTIVE` \| `ARCHIVED` |
| `ownerUid` | string | Exactly one owner |
| `memberUids` | array<string> | Active members with a `uid` (incl. unexpired guests). For `array-contains` "my groups" query |
| `memberRoles` | map<uid, string> | `OWNER` \| `ADMIN` \| `MEMBER` \| `GUEST`. Used by security rules |
| `guestAccess` | map<uid, map> | `{ expiresAt: timestamp, invitationId: string, canAddExpenses: bool, canRecordSettlements: bool }` (Phase 2) |
| `memberCount` | int | ≤ 50 in MVP |
| `settings` | map | `{ simplifyDebts: bool, allowForeignCurrency: bool, adminsCanConfirmForPlaceholders: bool }` |
| `version` | int | |
| `createdByUid` | string | |
| `createdAt` / `updatedAt` / `lastActivityAt` | timestamp | |

### 2.3 `groups/{groupId}/members/{memberId}` — group_members

| Field | Type | Notes |
|---|---|---|
| `memberId` | string | Equals document id |
| `uid` | string? | `null` for placeholder members |
| `kind` | string | `USER` \| `PLACEHOLDER` \| `GUEST` |
| `role` | string | `OWNER` \| `ADMIN` \| `MEMBER` \| `GUEST` (placeholders are `MEMBER` with no `uid`) |
| `displayName` | string | Denormalised; for placeholders, set by whoever added them |
| `avatarUrl` | string? | |
| `upiId` | string? | Copied only if the user opted in |
| `status` | string | `ACTIVE` \| `LEFT` \| `REMOVED` |
| `joinedAt` / `leftAt` / `claimedAt` | timestamp? | `claimedAt` when a user claims a placeholder slot |
| `addedByUid` | string | |

Members are never hard-deleted while they appear in any ledger entry. A member with a non-zero balance can be marked `LEFT` but remains in balances until settled.

### 2.4 `groups/{groupId}/balances/current`

Single document holding each member's net position in the group base currency. **Positive = the group owes this member; negative = this member owes the group.**

| Field | Type | Notes |
|---|---|---|
| `currency` | string | = group `baseCurrency` |
| `netMinor` | map<memberId, int> | Invariant: Σ values = 0 exactly |
| `version` | int | Incremented on every applied delta |
| `lastAppliedRef` | map | `{ type: "EXPENSE" \| "SETTLEMENT", id, version }` |
| `lastReconciledAt` | timestamp? | Set by reconciliation job |
| `reconciliationStatus` | string | `OK` \| `MISMATCH` (MISMATCH raises an alert and freezes financial writes for the group) |
| `updatedAt` | timestamp | |

A single document per group is updated inside every financial transaction. At ≤ 50 members and typical group write rates, it is well within Firestore's per-document write throughput and size limits.

### 2.5 `groups/{groupId}/expenses/{expenseId}` — expenses + expense_splits

**Why splits are embedded** rather than a separate `expense_splits` collection: an expense and its split must change atomically; embedding makes every read of an expense self-consistent, keeps rules simple (one document to protect), costs one read instead of *n + 1*, and with ≤ 50 participants stays far below the 1 MiB document limit. The `expense_splits` *module* still exists as the `split` input and `allocations` output below.

| Field | Type | Notes |
|---|---|---|
| `kind` | string | `EXPENSE` \| `REFUND` |
| `status` | string | `ACTIVE` \| `VOIDED` |
| `title` | string | 1–100 chars |
| `category` | string | `FOOD` \| `TRAVEL` \| `STAY` \| `TRANSPORT` \| `SHOPPING` \| `UTILITIES` \| `RENT` \| `ENTERTAINMENT` \| `GIFTS` \| `OTHER` |
| `notes` | string? | ≤ 1000 chars |
| `occurredOn` | string | `YYYY-MM-DD` |
| `currency` | string | Currency the expense was paid in |
| `amountMinor` | int | > 0, ≤ 10¹¹ |
| `baseCurrency` | string | Group base currency at time of creation |
| `baseAmountMinor` | int | = `amountMinor` when same currency |
| `fx` | map? | `null` if same currency. `{ rate: "83.4567", rateSource: "MANUAL", rateEnteredByUid, lockedAt, conversionRoundingMinor }` (Phase 2) |
| `payers` | array<map> | `[{ memberId, amountMinor, baseAmountMinor, roundingAdjustmentMinor }]`. Σ `amountMinor` = `amountMinor`. For `REFUND`, these are the members who **received** the refund money |
| `split` | map | Input rule: `{ type: "EQUAL" \| "UNEQUAL" \| "PERCENTAGE" \| "CUSTOM", entries: [{ memberId, value }] }` — see §3 for `value` meaning |
| `allocations` | array<map> | Output: `[{ memberId, shareMinor, baseShareMinor, roundingAdjustmentMinor }]`. Σ `shareMinor` = `amountMinor`; Σ `baseShareMinor` = `baseAmountMinor` |
| `participantMemberIds` | array<string> | Members with a non-zero share or payment; for `array-contains` queries |
| `refundOfExpenseId` | string? | For refunds |
| `bookingId` | string? | Phase 2 |
| `documentIds` | array<string> | Receipts (Phase 2) |
| `version` | int | Starts at 1 |
| `createdByUid` / `updatedByUid` | string | |
| `createdAt` / `updatedAt` | timestamp | |
| `voidedAt` / `voidedByUid` / `voidReason` | timestamp? / string? / string? | |
| `lastRequestId` | string | Idempotency key of the last mutation |

**Balance effect of an expense** (sign *s* = +1 for `EXPENSE`, −1 for `REFUND`; per member *m*):

```
delta[m] = s × (Σ payers[m].baseAmountMinor − allocations[m].baseShareMinor)
```

Σ delta = 0 because Σ payers = Σ allocations = `baseAmountMinor`. Voiding applies the negation of the current version's delta. Editing applies `newDelta − oldDelta`.

### 2.6 `groups/{groupId}/expenses/{expenseId}/revisions/{revisionNo}` — expense edit history

Immutable. Document id is the zero-padded version number (`"0001"`) so revisions sort naturally.

| Field | Type | Notes |
|---|---|---|
| `version` | int | Matches expense `version` after this change |
| `action` | string | `CREATED` \| `UPDATED` \| `VOIDED` |
| `snapshot` | map | Full expense financial state after the change (all fields of §2.5 except timestamps) |
| `changedFields` | array<string> | e.g. `["amountMinor", "split"]` |
| `balanceDelta` | map<memberId, int> | Exact delta applied to balances by this revision |
| `reason` | string? | Required for `VOIDED`; optional for edits |
| `actorUid` | string | |
| `requestId` | string | |
| `createdAt` | timestamp | |

### 2.7 `groups/{groupId}/settlements/{settlementId}`

| Field | Type | Notes |
|---|---|---|
| `fromMemberId` | string | Member who pays (debtor) |
| `toMemberId` | string | Member who receives (creditor) |
| `amountMinor` | int | > 0 |
| `currency` | string | = group base currency in MVP |
| `method` | string | `UPI` \| `CASH` \| `BANK_TRANSFER` \| `OTHER` |
| `externalReference` | string? | User-entered UPI/UTR reference. **Unverified**, informational only |
| `note` | string? | |
| `status` | string | `PENDING_CONFIRMATION` \| `CONFIRMED` \| `REJECTED` \| `CANCELLED` \| `REVERSED` |
| `recordedByUid` | string | |
| `confirmedByUid` | string? | |
| `confirmedVia` | string? | `RECEIVER` \| `ADMIN_ON_BEHALF` (only for placeholder receivers, if group setting allows) |
| `rejectionReason` / `reversalReason` | string? | |
| `version` | int | |
| `createdAt` / `confirmedAt` / `updatedAt` | timestamp | |
| `lastRequestId` | string | |

Balance effect only on transition to `CONFIRMED`: `net[from] += amountMinor; net[to] −= amountMinor`. `REVERSED` (receiver or admin undoes a confirmed settlement by mistake) applies the opposite delta. No other status changes balances. A UPI intent launch never changes status.

`settlements/{id}/events/{eventId}`: `{ fromStatus, toStatus, actorUid, reason?, requestId, createdAt }` — immutable state history.

### 2.8 `groups/{groupId}/activity_logs/{logId}`

Human-facing feed and coarse audit trail. Server-written, immutable, readable by group members.

| Field | Type | Notes |
|---|---|---|
| `type` | string | e.g. `EXPENSE_CREATED`, `EXPENSE_UPDATED`, `EXPENSE_VOIDED`, `REFUND_CREATED`, `SETTLEMENT_RECORDED`, `SETTLEMENT_CONFIRMED`, `SETTLEMENT_REJECTED`, `MEMBER_JOINED`, `MEMBER_LEFT`, `ROLE_CHANGED`, `INVITATION_CREATED`, `INVITATION_REVOKED`, `GROUP_UPDATED` |
| `actorUid` / `actorMemberId` | string | |
| `entityType` / `entityId` | string | |
| `params` | map | Display parameters (amounts, titles, member ids). No phone numbers, emails, UPI IDs or tokens |
| `createdAt` | timestamp | |

Financial audit = `activity_logs` (who/when) + `revisions` and settlement `events` (exact before/after and balance deltas).

### 2.9 `invitations/{tokenHash}` — guest and member invitation data

Top-level because redemption starts from the token alone. The document id is `base64url(SHA-256(token))`; the raw token is never stored. No client can read or write this collection.

| Field | Type | Notes |
|---|---|---|
| `groupId` | string | |
| `type` | string | `MEMBER` (join as member) \| `GUEST` (web portal access) \| `CLAIM` (claim a placeholder member) |
| `targetMemberId` | string? | For `CLAIM` and personal `GUEST` links |
| `guestPermissions` | map? | `{ canAddExpenses: bool, canRecordSettlements: bool }` |
| `guestAccessDays` | int? | Access lifetime after redemption, 1–30 |
| `status` | string | `ACTIVE` \| `REVOKED` \| `EXPIRED` \| `EXHAUSTED` |
| `maxUses` | int | 1 for `CLAIM` / personal guest links; ≤ 50 for group `MEMBER` links |
| `useCount` | int | |
| `expiresAt` | timestamp | Default 7 days, max 30 |
| `createdByUid` | string | Must be OWNER/ADMIN |
| `revokedByUid` / `revokedAt` | string? / timestamp? | |
| `displayId` | string | First 8 chars of the hash, for listing in UI |
| `createdAt` / `lastRedeemedAt` | timestamp | |

`invitations/{tokenHash}/redemptions/{uid}`: `{ uid, memberId, redeemedAt, accessExpiresAt? }`.

### 2.10 `groups/{groupId}/tasks/{taskId}` (Phase 2)

| Field | Type | Notes |
|---|---|---|
| `title` | string | 1–120 |
| `description` | string? | ≤ 2000 |
| `assigneeMemberIds` | array<string> | ≤ 20 |
| `status` | string | `TODO` \| `IN_PROGRESS` \| `DONE` \| `CANCELLED` |
| `dueOn` | string? | `YYYY-MM-DD` |
| `bookingId` | string? | |
| `createdByUid` | string | Must equal `request.auth.uid` on create |
| `completedByMemberId` | string? | |
| `createdAt` / `updatedAt` / `completedAt` | timestamp | |

### 2.11 `groups/{groupId}/polls/{pollId}` and `votes/{uid}` (Phase 2)

Poll: `question` (string ≤ 200), `options` (array<{ optionId, label }>, 2–10), `multiSelect` (bool), `status` (`OPEN` \| `CLOSED`), `closesAt` (timestamp?), `createdByUid`, `createdAt`, `closedAt`.

Vote (document id = voter's `uid`, so one vote per user is structural): `optionIds` (array<string>, validated against poll options and `multiSelect`), `votedAt`. Anonymous polls are deferred: with uid-keyed votes they would need server-side aggregation.

### 2.12 `groups/{groupId}/bookings/{bookingId}` (Phase 2)

| Field | Type | Writer | Notes |
|---|---|---|---|
| `type` | string | client | `STAY` \| `TRANSPORT` \| `VENUE` \| `ACTIVITY` \| `OTHER` |
| `title` / `vendorName` | string | client | |
| `startOn` / `endOn` | string? | client | `YYYY-MM-DD` |
| `bookingReference` | string? | client | Visible to group members only |
| `status` | string | client | `PLANNED` \| `BOOKED` \| `CANCELLED` \| `COMPLETED` |
| `currency` | string | client | |
| `totalCostMinor` | int? | client | Planning figure — **not** a ledger entry |
| `depositMinor` / `depositDueOn` | int? / string? | client | Planning figures |
| `refundableAmountMinor` | int? | client | Expected refundable portion |
| `refundStatus` | string | client | `NONE` \| `EXPECTED` \| `PARTIALLY_RECEIVED` \| `RECEIVED` \| `FORFEITED` |
| `linkedExpenseIds` | array<string> | **server** | Maintained when an expense/refund references `bookingId` |
| `paidToVendorMinor` | int | **server** | Σ linked `EXPENSE` amounts (base currency) |
| `refundReceivedMinor` | int | **server** | Σ linked `REFUND` amounts (base currency) |
| `createdByUid`, `createdAt`, `updatedAt` | | | |

Money only enters the ledger through expenses and refunds linked by `bookingId`. Booking amounts are informational.

### 2.13 `groups/{groupId}/documents/{documentId}` (Phase 2)

| Field | Type | Notes |
|---|---|---|
| `kind` | string | `RECEIPT` \| `TICKET` \| `INVOICE` \| `OTHER`. Government ID uploads are discouraged in UI copy and not a supported kind |
| `storagePath` | string | `groups/{groupId}/documents/{documentId}/{fileName}` |
| `fileName` | string | Sanitised |
| `contentType` | string | `image/jpeg`, `image/png`, `image/webp`, `application/pdf` |
| `sizeBytes` | int | ≤ 10 MiB |
| `linkedEntity` | map? | `{ type: "EXPENSE" \| "BOOKING" \| "TASK", id }` |
| `status` | string | `ACTIVE` \| `DELETED` |
| `uploadedByUid` / `createdAt` | | |

### 2.14 `users/{uid}/notifications/{notificationId}` and `devices/{deviceId}` (Phase 2)

Notification: `type`, `groupId?`, `entityType?`, `entityId?`, `titleKey`, `bodyKey`, `params` (map), `readAt?` (only field the client may set), `createdAt`, `expiresAt` (TTL, 90 days).
Device: `fcmToken`, `platform` (`ANDROID` \| `IOS` \| `WEB`), `appVersion`, `updatedAt`. Stale tokens removed by server on FCM error.

### 2.15 `subscriptions/{uid}` (Phase 5)

Server-written from **verified** store/payment-provider notifications; the client can read its own.
`plan` (`FREE` \| `PLUS`), `status` (`ACTIVE` \| `GRACE` \| `EXPIRED` \| `CANCELLED`), `provider` (`GOOGLE_PLAY` \| `APP_STORE` \| `WEB`), `productId`, `currentPeriodEndAt`, `lastVerifiedAt`, `providerRefHash`. Whether premium is per-user or per-group is an open question (PRD A6).

### 2.16 `idempotency_keys/{uid}_{requestId}`

| Field | Type | Notes |
|---|---|---|
| `operation` | string | e.g. `createExpense` |
| `requestHash` | string | SHA-256 of canonical JSON of the validated input |
| `groupId` | string? | |
| `result` | map | The response returned the first time |
| `createdAt` | timestamp | |
| `expiresAt` | timestamp | TTL policy: 30 days |

### 2.17 `admin_audit_logs/{logId}` (Phase 4)

`staffUid`, `action`, `targetType`, `targetId`, `reason` (required), `requestId`, `createdAt`. Never readable by non-staff; never deletable through any API.

### 2.18 `config/{docId}`

`config/app`: `minSupportedVersion` per platform, `maintenanceMode`. `config/flags`: feature flags. Readable by authenticated clients; written by server/console only.

## 3. Ledger arithmetic (normative)

### 3.1 Number ranges

- `amountMinor` ≤ 10¹¹. Percentage weights ≤ 10 000. Custom share weights ≤ 1 000 each, ≤ 50 participants.
- Largest intermediate product in split allocation: 10¹¹ × 50 000 = 5 × 10¹⁵ < 2⁵³ ≈ 9.007 × 10¹⁵. The TypeScript implementation still uses `BigInt` for all intermediate products (FX multiplication can exceed this) and converts back to `number` only after range-checking. Dart uses 64-bit `int` on mobile.

### 3.2 Allocation primitive — largest remainder

```
allocate(total T, entries [(memberId, weight w_i)]):
  W   = Σ w_i                         (W > 0)
  q_i = floor(T × w_i / W)
  r_i = (T × w_i) mod W
  L   = T − Σ q_i                     (0 ≤ L < number of entries)
  order entries by r_i descending, then memberId ascending (ordinal string compare)
  the first L entries get +1  → roundingAdjustmentMinor = 1, others 0
  share_i = q_i + adjustment_i
```

Guarantees: Σ share_i = T exactly; deterministic; each share is within 1 minor unit of its exact proportional value; the rounding adjustment is recorded per member.

### 3.3 Split types

| `split.type` | `entries[].value` | Validation | Computation |
|---|---|---|---|
| `EQUAL` | ignored (`1`) | ≥ 1 entry | `allocate(T, all weights 1)` |
| `UNEQUAL` | exact `shareMinor` | Σ values = T; each ≥ 0 | shares = values; no rounding |
| `PERCENTAGE` | basis points (1% = 100) | Σ = 10 000; each ≥ 0 | `allocate(T, bps)` |
| `CUSTOM` | integer share weight | each 0–1000; Σ > 0 | `allocate(T, weights)` (e.g. 2:1:1 for a couple and two singles) |

Members with a computed share of 0 and no payment are dropped from `allocations`.

### 3.4 Multiple payers

`payers[].amountMinor` are exact and must sum to `amountMinor`. No rounding occurs in the expense currency.

### 3.5 Foreign currency (Phase 2)

```
rate = decimal string with ≤ 6 fractional digits, > 0  →  rational rNum / rDen (rDen = 10^k)
e_src, e_base = ISO 4217 minor-unit exponents (INR 2, USD 2, JPY 0, KWD 3)
baseAmountMinor = roundHalfEven( amountMinor × rNum × 10^e_base / (rDen × 10^e_src) )
payers[].baseAmountMinor    = allocate(baseAmountMinor, weights = payers[].amountMinor)
allocations[].baseShareMinor = allocate(baseAmountMinor, weights = allocations[].shareMinor)
fx.conversionRoundingMinor  = baseAmountMinor − exact value (recorded as a signed fraction string for audit)
```

The rate is **locked** at creation and only changes through an explicit edit (new revision). Balances are kept in the base currency only.

### 3.6 Worked examples

**Equal, indivisible.** ₹1,000.00 (`100000`) among `m_a`, `m_b`, `m_c`: q = 33333 each, L = 1, all remainders equal → `m_a` (lowest id) gets +1.
Result: `m_a 33334 (adj 1)`, `m_b 33333`, `m_c 33333`. Σ = 100000.

**Percentage.** ₹100.01 (`10001`), 33.33% / 33.33% / 33.34% → bps 3333 / 3333 / 3334.
q = 3333, 3333, 3334 (Σ 10000), L = 1; remainders 3333, 3333, 3334 (×10⁻⁴) → third member gets +1.
Result: `3333, 3333, 3335 (adj 1)`. Σ = 10001.

**FX.** $25.00 (`2500` USD) at rate `"83.4567"`: 2500 × 834567 × 10² / (10⁴ × 10²) = 208641.75 → half-even → `208642` paise.

### 3.7 Simplified settlement (suggestion only)

```
creditors = members with net > 0, debtors = members with net < 0
repeat while both non-empty:
  c = creditor with largest net   (tie: memberId ascending)
  d = debtor with most negative net (tie: memberId ascending)
  x = min(net[c], −net[d]); emit transfer d → c of x
  net[c] −= x; net[d] += x; drop anyone at 0
```

Example: A +500, B +100, C −350, D −250 → `C→A 350`, `D→A 150`, `D→B 100` (3 transfers ≤ n − 1). If `settings.simplifyDebts` is false, the app shows the same algorithm restricted to pairs that actually transacted (pairwise view) — final design in Phase 1 ADR.

### 3.8 Reconciliation

A scheduled job (and an on-demand admin callable in Phase 4) recomputes each active group's balances from all `ACTIVE` expenses and `CONFIRMED` settlements and compares them with `balances/current`. It also asserts Σ net = 0 and, per expense, Σ payers = Σ allocations = amount. Any mismatch sets `reconciliationStatus: MISMATCH`, blocks further financial writes to that group, logs an error-level alert, and requires engineering investigation. The job never silently "fixes" balances.

## 4. Index requirements

Single-field indexes are automatic. Composite indexes to declare in `firebase/firestore.indexes.json`:

| Collection (scope) | Fields | Query |
|---|---|---|
| `groups` (collection) | `memberUids` array-contains, `lastActivityAt` desc | My groups, most recent first |
| `groups` (collection) | `memberUids` array-contains, `status` asc, `lastActivityAt` desc | My active groups |
| `expenses` (collection) | `status` asc, `occurredOn` desc, `createdAt` desc | Group expense list |
| `expenses` (collection) | `participantMemberIds` array-contains, `status` asc, `occurredOn` desc | My expenses in a group |
| `expenses` (collection) | `category` asc, `status` asc, `occurredOn` desc | Filter by category |
| `settlements` (collection) | `toMemberId` asc, `status` asc, `createdAt` desc | Settlements awaiting my confirmation |
| `settlements` (collection) | `fromMemberId` asc, `status` asc, `createdAt` desc | My recorded payments |
| `activity_logs` (collection) | `entityType` asc, `createdAt` desc | Filtered activity |
| `tasks` (collection) | `assigneeMemberIds` array-contains, `status` asc, `dueOn` asc | My tasks (Phase 2) |
| `polls` (collection) | `status` asc, `closesAt` asc | Open polls (Phase 2) |
| `invitations` (collection) | `groupId` asc, `status` asc, `expiresAt` desc | Server: list group invitations |
| `invitations` (collection) | `status` asc, `expiresAt` asc | Server: expiry job |

**TTL policies:** `idempotency_keys.expiresAt`, `users/*/notifications.expiresAt`.
**Index exemptions:** exempt large free-text fields (`notes`, `description`) and the `snapshot` map in `revisions` from indexing to save cost.

## 5. Example documents

`groups/g_7Hk2/`:

```json
{
  "name": "Goa Trip Dec 2026",
  "type": "TRIP",
  "baseCurrency": "INR",
  "status": "ACTIVE",
  "ownerUid": "u_asha",
  "memberUids": ["u_asha", "u_bilal"],
  "memberRoles": { "u_asha": "OWNER", "u_bilal": "MEMBER" },
  "guestAccess": {},
  "memberCount": 3,
  "settings": { "simplifyDebts": true, "allowForeignCurrency": false, "adminsCanConfirmForPlaceholders": true },
  "version": 4,
  "createdByUid": "u_asha",
  "createdAt": "2026-12-01T10:00:00Z",
  "updatedAt": "2026-12-05T18:20:00Z",
  "lastActivityAt": "2026-12-05T18:20:00Z"
}
```

`groups/g_7Hk2/members/m_c` (placeholder):

```json
{ "memberId": "m_c", "uid": null, "kind": "PLACEHOLDER", "role": "MEMBER",
  "displayName": "Chetan", "status": "ACTIVE", "addedByUid": "u_asha", "joinedAt": "2026-12-01T10:05:00Z" }
```

`groups/g_7Hk2/expenses/e_91` — ₹1,000.00 dinner, paid by Asha, split equally:

```json
{
  "kind": "EXPENSE", "status": "ACTIVE",
  "title": "Dinner at beach shack", "category": "FOOD", "occurredOn": "2026-12-05",
  "currency": "INR", "amountMinor": 100000,
  "baseCurrency": "INR", "baseAmountMinor": 100000, "fx": null,
  "payers": [ { "memberId": "m_a", "amountMinor": 100000, "baseAmountMinor": 100000, "roundingAdjustmentMinor": 0 } ],
  "split": { "type": "EQUAL", "entries": [ {"memberId": "m_a", "value": 1}, {"memberId": "m_b", "value": 1}, {"memberId": "m_c", "value": 1} ] },
  "allocations": [
    { "memberId": "m_a", "shareMinor": 33334, "baseShareMinor": 33334, "roundingAdjustmentMinor": 1 },
    { "memberId": "m_b", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 },
    { "memberId": "m_c", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 }
  ],
  "participantMemberIds": ["m_a", "m_b", "m_c"],
  "refundOfExpenseId": null, "bookingId": null, "documentIds": [],
  "version": 1, "createdByUid": "u_asha", "updatedByUid": "u_asha",
  "createdAt": "2026-12-05T18:20:00Z", "updatedAt": "2026-12-05T18:20:00Z",
  "lastRequestId": "4f1c2b9e-1d3a-4c55-9a51-2f0e6c0a7d11"
}
```

Balance delta from that expense: `m_a +66666`, `m_b −33333`, `m_c −33333` (Σ 0).

`groups/g_7Hk2/expenses/e_92` — ₹300.00 refund from the shack (overcharge), received by Asha, returned to the same three:

```json
{
  "kind": "REFUND", "status": "ACTIVE", "title": "Overcharge refund", "category": "FOOD",
  "occurredOn": "2026-12-06", "currency": "INR", "amountMinor": 30000,
  "baseCurrency": "INR", "baseAmountMinor": 30000, "fx": null,
  "payers": [ { "memberId": "m_a", "amountMinor": 30000, "baseAmountMinor": 30000, "roundingAdjustmentMinor": 0 } ],
  "split": { "type": "EQUAL", "entries": [ {"memberId": "m_a", "value": 1}, {"memberId": "m_b", "value": 1}, {"memberId": "m_c", "value": 1} ] },
  "allocations": [
    { "memberId": "m_a", "shareMinor": 10000, "baseShareMinor": 10000, "roundingAdjustmentMinor": 0 },
    { "memberId": "m_b", "shareMinor": 10000, "baseShareMinor": 10000, "roundingAdjustmentMinor": 0 },
    { "memberId": "m_c", "shareMinor": 10000, "baseShareMinor": 10000, "roundingAdjustmentMinor": 0 }
  ],
  "participantMemberIds": ["m_a", "m_b", "m_c"],
  "refundOfExpenseId": "e_91", "version": 1
}
```

Balance delta (sign −1): `m_a −20000`, `m_b +10000`, `m_c +10000`. Net after both: `m_a +46666`, `m_b −23333`, `m_c −23333`.

`groups/g_7Hk2/settlements/s_15` — Bilal pays Asha via UPI, awaiting confirmation:

```json
{
  "fromMemberId": "m_b", "toMemberId": "m_a", "amountMinor": 23333, "currency": "INR",
  "method": "UPI", "externalReference": "UTR 6345XXXXXX12", "note": "Goa dinner",
  "status": "PENDING_CONFIRMATION", "recordedByUid": "u_bilal",
  "confirmedByUid": null, "confirmedVia": null, "version": 1,
  "createdAt": "2026-12-06T09:00:00Z", "lastRequestId": "a0e6..."
}
```

`invitations/Qm9vLXNoYTI1Ni1oYXNo...`:

```json
{
  "groupId": "g_7Hk2", "type": "CLAIM", "targetMemberId": "m_c",
  "guestPermissions": null, "guestAccessDays": null,
  "status": "ACTIVE", "maxUses": 1, "useCount": 0,
  "expiresAt": "2026-12-12T10:00:00Z", "createdByUid": "u_asha",
  "displayId": "Qm9vLXNo", "createdAt": "2026-12-05T10:00:00Z", "lastRedeemedAt": null
}
```

`groups/g_7Hk2/balances/current`:

```json
{ "currency": "INR", "netMinor": { "m_a": 46666, "m_b": -23333, "m_c": -23333 },
  "version": 2, "lastAppliedRef": { "type": "EXPENSE", "id": "e_92", "version": 1 },
  "reconciliationStatus": "OK", "updatedAt": "2026-12-06T08:00:00Z" }
```

## 6. Data lifecycle

| Data | Retention | Deletion behaviour |
|---|---|---|
| User profile, contact, devices | Until account deletion | Deleted; member documents pseudonymised (`displayName: "Former member"`, `uid: null`, `upiId: null`) |
| Financial records in shared groups | Kept for the life of the group (legal retention period TBD, PRD Q5) | Not deleted on one member's account deletion, because other members' balances depend on them; contain member ids, not PII |
| Activity logs | Life of the group | Same pseudonymisation |
| Idempotency keys | 30 days | TTL |
| Notifications | 90 days | TTL |
| Documents/receipts | Until deleted by uploader/admin or group deletion | Storage object deleted by server |
| Invitations | 180 days after expiry/revocation (abuse investigation) | Scheduled cleanup |
