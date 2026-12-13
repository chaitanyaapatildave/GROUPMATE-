# GROUPMATE+ — Database Schema (Cloud Firestore)

| Field | Value |
|---|---|
| Status | Draft v0.3 (amended by ADRs 0003, 0006 and Phase 1.1 decision P11-D12) |
| Last updated | 2026-12-13 |
| Database | Cloud Firestore, Native mode, `asia-south1` (pending confirmation, PRD Q1) |
| Related | [ARCHITECTURE.md](ARCHITECTURE.md), [SECURITY.md](SECURITY.md), [API_DESIGN.md](API_DESIGN.md) |

---

## 1. Conventions

| Item | Convention | Example |
|---|---|---|
| Collection names | `snake_case`, plural | `activity_logs` |
| Field names | `camelCase` | `amountMinor` |
| Money fields | integer, suffix `Minor`, always paired with a currency code field | `amountMinor: 125050`, `currency: "INR"` |
| Currency codes | ISO 4217 alpha-3 string, must be enabled in the pinned table `contracts/currencies.json` (code, ISO minor-unit exponent, `maxAmountMinor`). Exponents are **never** taken from platform locale libraries | `"INR"`, `"USD"` |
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
users/{uid}                                        writer: server (ADR 0003)
  ├─ devices/{deviceId}                            writer: client (own)               Phase 2
  └─ notifications/{notificationId}                writer: server (client may set readAt) Phase 2

groups/{groupId}                                   writer: server
  ├─ members/{memberId}                            writer: server                     (group_members)
  ├─ expenses/{expenseId}                          writer: server                     (expenses + expense_splits)
  │    └─ revisions/{revisionNo}                   writer: server                     (edit history)
  ├─ ledger_entries/{entryId}                      writer: server                     (immutable journal)
  ├─ balances/current                              writer: server                     (cache of Σ journal)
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
rate_limits/{counterId}                            writer: server (TTL; callable rate-limit counters)
processed_events/{eventId}                         writer: server (TTL; trigger idempotency markers)
admin_audit_logs/{logId}                           writer: server                     Phase 4
config/{docId}                                     writer: server / console
```

**Relationship rules**

- A `group` has many `members`; a `user` can be a member of many groups. The many-to-many link is the member document plus the denormalised `memberUids` (OWNER, ADMIN and MEMBER only) and `memberRoles` (every role, including `GUEST`) on the group ([ADR 0007](docs/adr/0007-memberuids-excludes-guests.md)).
- An `expense` belongs to one group and references members by `memberId`. Its per-member split rows (the `expense_splits` module) are **embedded** in the expense as `allocations` — see §2.5 for why.
- A `refund` is an expense-collection document with `kind: "REFUND"`, positive amounts, `receivers` instead of `payers`, and a required `refundOf` reference (original expense or booking, with version). Amounts are never stored negative.
- Every financial effect on balances is one immutable `ledger_entries` document; `balances/current` is a cache of the journal.
- A `settlement` references two members of the same group.
- A `booking` links to expenses and refunds by id; its received-refund totals are server-maintained.
- A `document` links to one entity (`expense`, `booking`, `task`) in the same group.

Group-scoped data lives in **subcollections** so that security rules can authorise on the path's `groupId` with one group-document lookup, and so that deleting/archiving a group is scoped.

### 2.1 `users/{uid}`

Private to the user. Other members see the denormalised `displayName` / `avatarUrl` on the member document, never this document.

**Server-written only** ([ADR 0003](docs/adr/0003-server-written-profiles-and-avatars.md)). `completeOnboarding` creates the document; `updateProfile` changes the user-editable fields below and updates the user's member documents in the same transaction. Clients have no write access. "user" in the Writer column means the value comes from the user's input to `updateProfile`.

| Field | Type | Writer | Notes |
|---|---|---|---|
| `displayName` | string | server (user via `updateProfile`) | 1–50 chars |
| `avatarUrl` | string? | — | **Reserved, never set in the MVP** (initials only). Phase 2: Storage path of the server-sanitised photo under `users/{uid}/avatar/` |
| `locale` | string | server (user via `updateProfile`) | e.g. `"en-IN"` |
| `defaultCurrency` | string | server (user via `updateProfile`) | ISO 4217 |
| `upiId` | string? | server (user via `updateProfile`) | Optional VPA. Only shared to a group if `shareUpiIdWithGroups` is true. A change writes `UPI_ID_CHANGED` to the activity log of each group it is shared with |
| `shareUpiIdWithGroups` | bool | server (user via `updateProfile`) | Default `false` |
| `status` | string | server | `ONBOARDING` (new account; no group data may be created) \| `ACTIVE` \| `DELETION_REQUESTED` \| `DELETED`. Set to `ACTIVE` only by `completeOnboarding` |
| `ageConfirmedAdult` | bool | server | `true` once the user declared they are 18+ (D-05). The date of birth used on the age screen is **never stored or sent** |
| `ageDeclaredAt` | timestamp? | server | When the declaration was made |
| `termsVersion` / `privacyPolicyVersion` | string | server | Versions accepted at onboarding |
| `signupCountryCode` | string? | server | ISO 3166-1 alpha-2 of the verified phone number's country, if signed up by phone; used to enforce the OTP allowlist |
| `createdAt` / `updatedAt` | timestamp | server | |

Phone numbers and email addresses are **not** stored in Firestore. They live only in Firebase Authentication (and in the verified ID token), so there is one copy to protect, export and delete (PHASE_0_REVIEW A-2).

### 2.2 `groups/{groupId}`

| Field | Type | Notes |
|---|---|---|
| `name` | string | 1–80 chars |
| `description` | string? | ≤ 500 chars |
| `type` | string | `TRIP` \| `HOME` \| `FAMILY` \| `OFFICE` \| `EVENT` \| `OTHER` |
| `baseCurrency` | string | ISO 4217; immutable once any ledger entry exists |
| `timeZone` | string | IANA id (e.g. `"Asia/Kolkata"`); defaults from creator's device; used for reports and reminders |
| `dataRegion` | string | Immutable; `"asia-south1"` for all groups today. Reserved for future regional homing (named databases) |
| `status` | string | `ACTIVE` \| `ARCHIVED` |
| `ownerUid` | string | Exactly one owner |
| `memberUids` | array<string> | uids of active `OWNER`, `ADMIN` and `MEMBER` members. **Guests are never included** ([ADR 0007](docs/adr/0007-memberuids-excludes-guests.md)): a guest reads its one group by id through `memberRoles` and `guestAccess`, and never lists groups. Invariant, asserted by the server in every transaction that changes membership: `memberUids` = the uids whose `memberRoles` value is `OWNER`, `ADMIN` or `MEMBER`. Used only by the `array-contains` "my groups" query |
| `memberRoles` | map<uid, string> | `OWNER` \| `ADMIN` \| `MEMBER` \| `GUEST`. Used by security rules. The only place a guest's uid appears on the group, together with `guestAccess` |
| `guestAccess` | map<uid, map> | `{ expiresAt: timestamp, invitationId: string, canAddExpenses: bool, canRecordSettlements: bool }` (Phase 2) |
| `memberCount` | int | ≤ 50 in MVP |
| `settings` | map | `{ simplifyDebts: bool, allowForeignCurrency: bool, adminsCanConfirmForPlaceholders: bool }` |
| `version` | int | |
| `createdByUid` | string | |
| `createdAt` / `updatedAt` / `lastActivityAt` | timestamp | `lastActivityAt` is updated by a trigger on new ledger entries, at most once per 60 s, **never inside a financial transaction** (keeps the group document cold) |

### 2.3 `groups/{groupId}/members/{memberId}` — group_members

| Field | Type | Notes |
|---|---|---|
| `memberId` | string | Equals document id |
| `uid` | string? | `null` for placeholder members |
| `kind` | string | `USER` \| `PLACEHOLDER` \| `GUEST` |
| `role` | string | `OWNER` \| `ADMIN` \| `MEMBER` \| `GUEST` (placeholders are `MEMBER` with no `uid`) |
| `displayName` | string | Denormalised; for placeholders, set by whoever added them |
| `avatarUrl` | string? | Reserved, never set in the MVP (initials only); copied from the profile once uploads exist (Phase 2) |
| `upiId` | string? | Copied only if the user opted in |
| `status` | string | `ACTIVE` \| `LEFT` \| `REMOVED` \| `MERGED` |
| `mergedIntoMemberId` | string? | Set when a duplicate slot (e.g. a placeholder claimed by an existing member) is merged; history keeps the old id and display resolves through this field |
| `joinedAt` / `leftAt` / `claimedAt` | timestamp? | `claimedAt` when a user claims a placeholder slot |
| `addedByUid` | string | |

Members are never hard-deleted while they appear in any ledger entry. A member with a non-zero balance can be marked `LEFT` but remains in balances until settled.

### 2.4 `groups/{groupId}/balances/current`

Single document holding each member's net position in the group base currency. **Positive = the group owes this member; negative = this member owes the group.**

| Field | Type | Notes |
|---|---|---|
| `currency` | string | = group `baseCurrency` |
| `netMinor` | map<memberId, int> | Invariant: Σ values = 0 exactly |
| `lastSeq` | int | `seq` of the last applied ledger entry; next entry uses `lastSeq + 1` |
| `lastAllocationSeq` | int | Last `allocationSeq` given to an expense or refund in this group (§3.2); starts at 0 |
| `lastEntryHash` | string | `hash` of the last ledger entry (head of the hash chain) |
| `reconciledSeq` | int | Highest `seq` verified by reconciliation |
| `lastReconciledAt` | timestamp? | Set by reconciliation job |
| `reconciliationStatus` | string | `OK` \| `MISMATCH` (MISMATCH raises an alert and freezes financial writes for the group) |
| `updatedAt` | timestamp | |

`balances/current` is a **cache** of Σ `ledger_entries.lines`; the journal is authoritative for applied effects. A single document per group is updated inside every financial transaction. Server transactions lock it pessimistically, so financial writes within one group serialise. This is intentional (strong consistency, invariant checks at write time) and sized for ≤ 50 members; the expected burst case (several members flushing offline queues together) is covered by client backoff and a Phase 1.3 load test (PHASE_0_REVIEW L-1). Fallback if the load test fails: journal-only writes plus a single-writer aggregator (not built).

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
| `amountMinor` | int | > 0, ≤ the currency's `maxAmountMinor` (≤ 10¹³) |
| `baseCurrency` | string | Group base currency at time of creation |
| `baseAmountMinor` | int | = `amountMinor` when same currency; ≤ base currency's `maxAmountMinor` |
| `fx` | map? | `null` if same currency. `{ rate: "83.4567", rateDirection: "BASE_PER_SOURCE", rateSource: "MANUAL", rateEnteredByUid, lockedAt, conversionRemainder: "0.75" }` (Phase 2). `rate`: decimal string, > 0, ≤ 15 significant digits, ≤ 12 fractional digits |
| `payers` | array<map> | **`kind: EXPENSE` only.** `[{ memberId, amountMinor, baseAmountMinor, roundingAdjustmentMinor }]`. Σ `amountMinor` = `amountMinor` |
| `receivers` | array<map> | **`kind: REFUND` only.** Same shape as `payers`: the members who **received** the refund money. Exactly one of `payers` / `receivers` is present |
| `split` | map | Input rule: `{ type: "EQUAL" \| "UNEQUAL" \| "PERCENTAGE" \| "CUSTOM", entries: [{ memberId, value }] }` — see §3 for `value` meaning |
| `allocations` | array<map> | Output: `[{ memberId, shareMinor, baseShareMinor, roundingAdjustmentMinor }]`. Σ `shareMinor` = `amountMinor`; Σ `baseShareMinor` = `baseAmountMinor` |
| `algorithmVersion` | int | Version of the allocation algorithm that produced `allocations` (starts at 1). Old versions stay reproducible for reconciliation |
| `allocationSeq` | int | Per-group allocation number assigned once at creation (`balances.lastAllocationSeq + 1`); drives the rounding rotation (§3.2). Never changes, including on edits |
| `participantMemberIds` | array<string> | Members with a non-zero share, payment or receipt; for `array-contains` queries |
| `refundOf` | map? | **Required for `REFUND`.** `{ type: "EXPENSE" \| "BOOKING", id, version }` — the original and its version at refund time. MVP: `EXPENSE` only |
| `allocationMode` | string? | `REFUND` only: `PROPORTIONAL_TO_ORIGINAL` (default: allocate by the original's current `baseShareMinor` weights) \| `CUSTOM` (requires `customAllocationReason`) |
| `customAllocationReason` | string? | 3–200 chars |
| `refundedMinor` | int | `EXPENSE` only, server-maintained: Σ `amountMinor` of active refunds against it. Invariant: ≤ `amountMinor` |
| `activeRefundIds` | array<string> | `EXPENSE` only, server-maintained |
| `currentLedgerEntryId` | string | Ledger entry holding this version's effect (§2.19) |
| `bookingId` | string? | Phase 2 |
| `documentIds` | array<string> | Receipts (Phase 2) |
| `version` | int | Starts at 1 |
| `createdByUid` / `updatedByUid` | string | |
| `createdAt` / `updatedAt` | timestamp | |
| `voidedAt` / `voidedByUid` / `voidReason` | timestamp? / string? / string? | |
| `lastRequestId` | string | Idempotency key of the last mutation |

**Effect (journal lines) of one version** (per member *m*, all amounts positive in storage; sign applied only here):

```
EXPENSE:  effect[m] = payers[m].baseAmountMinor    − allocations[m].baseShareMinor
REFUND:   effect[m] = allocations[m].baseShareMinor − receivers[m].baseAmountMinor
```

Σ effect = 0 because Σ payers (or receivers) = Σ allocations = `baseAmountMinor`.

- **Create:** ledger entry lines = `effect(v1)`.
- **Edit:** lines = `effect(vNew) − storedLines(current entry's effect)`. The previous effect is **read from the stored ledger entry, never recomputed** with current code (PHASE_0_REVIEW L-4).
- **Void:** lines = `− storedEffect(current version)`.

**Refund rules:** refund currency = original currency; Σ active refunds ≤ original `amountMinor`; an original with active refunds cannot be voided (`HAS_ACTIVE_REFUNDS`) or reduced below `refundedMinor` (`REFUND_EXCEEDS_ORIGINAL`). Reports compute net spend = Σ `EXPENSE` − Σ `REFUND`.

### 2.6 `groups/{groupId}/expenses/{expenseId}/revisions/{revisionNo}` — expense edit history

Immutable. Document id is the zero-padded version number (`"0001"`) so revisions sort naturally.

| Field | Type | Notes |
|---|---|---|
| `version` | int | Matches expense `version` after this change |
| `action` | string | `CREATED` \| `UPDATED` \| `VOIDED` |
| `snapshot` | map | Full expense financial state after the change (all fields of §2.5 except timestamps) |
| `changedFields` | array<string> | e.g. `["amountMinor", "split"]` |
| `ledgerEntryId` | string | The journal entry that applied this revision's balance change (§2.19) |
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
| `currency` | string | = group base currency in MVP. Phase 2 (reserved): `originalCurrency`, `originalAmountMinor`, `fx` for settlements made in another currency; the journal always uses the base amount |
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

Balance effect only on transition to `CONFIRMED` (ledger entry `STL_{id}_CONFIRMED`, lines `from +amountMinor`, `to −amountMinor`). `REVERSED` (receiver or admin undoes a confirmed settlement by mistake) writes `STL_{id}_REVERSED` with the opposite lines. No other status changes balances. A UPI intent launch never changes status.

`settlements/{id}/events/{eventId}`: `{ fromStatus, toStatus, actorUid, reason?, requestId, ledgerEntryId?, createdAt }` — immutable state history.

### 2.8 `groups/{groupId}/activity_logs/{logId}`

Human-facing feed and coarse audit trail. Server-written, immutable, readable by group members.

| Field | Type | Notes |
|---|---|---|
| `type` | string | e.g. `EXPENSE_CREATED`, `EXPENSE_UPDATED`, `EXPENSE_VOIDED`, `REFUND_CREATED`, `SETTLEMENT_RECORDED`, `SETTLEMENT_CONFIRMED`, `SETTLEMENT_REJECTED`, `MEMBER_JOINED`, `MEMBER_LEFT`, `ROLE_CHANGED`, `UPI_ID_CHANGED` (the UPI ID itself is never in `params`; SECURITY T15), `INVITATION_CREATED`, `INVITATION_REVOKED`, `GROUP_UPDATED` |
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
| `targetMemberId` | string? | **Required** for `CLAIM` and `GUEST` (guest links are always personal; no group-wide guest links) |
| `guestPermissions` | map? | `{ canAddExpenses: bool, canRecordSettlements: bool }` |
| `guestAccessDays` | int? | Access lifetime after redemption, 1–30 |
| `status` | string | `ACTIVE` \| `REVOKED` \| `EXPIRED` \| `EXHAUSTED` |
| `maxUses` | int | `CLAIM`: 1. `GUEST`: default 5, max 10 — each redemption **supersedes** the previous guest session for that member slot (previous anonymous uid removed, its tokens revoked, `GUEST_DEVICE_CHANGED` logged). `MEMBER`: ≤ 50 |
| `activeGuestUid` | string? | `GUEST` only: the uid currently holding the slot |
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
| `linkedExpenseIds` | array<string> | **server** | Expenses with this `bookingId` and refunds with `refundOf.type == "BOOKING"` |
| `paidToVendorMinor` | int | **server** | Σ linked active `EXPENSE` amounts (base currency); **recomputed** from linked documents by an idempotent trigger, never incremented |
| `refundReceivedMinor` | int | **server** | Σ linked active `REFUND` amounts (base currency); recomputed, never incremented |
| `createdByUid`, `createdAt`, `updatedAt` | | | |

Money only enters the ledger through expenses and refunds linked by `bookingId`. Booking amounts are informational.

### 2.13 `groups/{groupId}/documents/{documentId}` (Phase 2)

| Field | Type | Notes |
|---|---|---|
| `kind` | string | `RECEIPT` \| `TICKET` \| `INVOICE` \| `OTHER`. Government ID uploads are discouraged in UI copy and not a supported kind |
| `storagePath` | string | `groups/{groupId}/documents/{documentId}/{fileName}` |
| `fileName` | string | Sanitised |
| `contentType` | string | `image/jpeg`, `image/png`, `image/webp`. `application/pdf` only after server-side malware scanning exists |
| `sizeBytes` | int | ≤ 10 MiB |
| `sanitizedAt` | timestamp? | Set by the Storage trigger after server-side re-encoding (strips EXIF/GPS); unsanitised originals are deleted. Not readable by clients until set |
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

`config/auth` (decision D-02): phone-OTP country allowlist. Readable **without** sign-in (the sign-in screen needs it; it contains nothing sensitive, and App Check still applies to Firestore). Written only by staff via console/script.

```json
{ "phoneOtpCountries": [ { "iso": "IN", "callingCode": "+91", "enabledAt": "2026-12-08" } ],
  "minimumAge": 18, "termsVersion": "2026-12", "privacyPolicyVersion": "2026-12" }
```

The allowlist is enforced in three layers that must be changed together:
1. **Firebase Auth SMS region policy** (allowlist mode) — the authoritative control on which countries can receive SMS.
2. `config/auth.phoneOtpCountries` — drives the client country picker.
3. **Server check at onboarding**: `completeOnboarding` rejects a phone-verified account whose number's country is not allowlisted (`NOT_ELIGIBLE`) and deletes it — defence in case layer 1 is misconfigured.

Adding a country requires a per-SMS cost review, a fraud review (verified/sent success ratio), and a market/legal check (D-04).

### 2.19 `groups/{groupId}/ledger_entries/{entryId}` — immutable journal

Every change to balances is exactly one ledger entry, written in the same transaction as the business document. Entries are never updated or deleted.

**Document id is derived from the source**, and written with `transaction.create()` (fails if it already exists), so the same effect can never be applied twice:

| Source | `entryId` |
|---|---|
| Expense or refund version *v* (create, edit, void) | `EXP_{expenseId}_v{v}` |
| Settlement confirmed / reversed | `STL_{settlementId}_CONFIRMED` / `STL_{settlementId}_REVERSED` |
| Member merge | `MRG_{sourceMemberId}` |
| Engineering adjustment (incident) | `ADJ_{incidentId}_{n}` |

| Field | Type | Notes |
|---|---|---|
| `seq` | int | Contiguous per group: `balances.lastSeq + 1`. Gaps are detectable |
| `type` | string | `EXPENSE_CREATED` \| `EXPENSE_UPDATED` \| `EXPENSE_VOIDED` \| `REFUND_CREATED` \| `REFUND_UPDATED` \| `REFUND_VOIDED` \| `SETTLEMENT_CONFIRMED` \| `SETTLEMENT_REVERSED` \| `MEMBER_MERGED` \| `ADJUSTMENT` |
| `sourceType` / `sourceId` / `sourceVersion` | string / string / int? | The business document this entry belongs to |
| `currency` | string | Group base currency |
| `lines` | array<map> | `[{ memberId, deltaMinor }]`, non-zero deltas only, Σ `deltaMinor` = 0 (asserted) |
| `effectAfter` | map<memberId, int>? | Expense/refund entries: the full effect of the new version (what a later edit/void reverses). Empty for voids |
| `relatedEntryIds` | array<string> | e.g. refund → the original expense's current entry; edit → the entry it supersedes |
| `algorithmVersion` | int? | For expense/refund entries |
| `reason` | string? | Required for voids, reversals, merges, adjustments |
| `approvals` | array<string>? | `ADJUSTMENT` only: two staff uids |
| `actorUid` / `requestId` | string | |
| `prevHash` / `hash` | string | `hash = SHA-256(prevHash ‖ JCS(entry without hash))`; first entry uses `prevHash = ""`. Makes after-the-fact edits evident |
| `createdAt` | timestamp | |

### 2.20 `rate_limits/{counterId}` — callable rate-limit counters

Implements API_DESIGN §10. The collection and its fields are approved (decision P11-D12). Server-only: no client read or write. One document per scope, subject and fixed time window.

**Proposed, pending owner approval** (not part of P11-D12): the document id format and the scope names below. They are settled before the first rate-limited callable is built (milestone 1.3).

`counterId` = `{scope}_{subjectId}_{windowStart}`, for example `FIN_MIN_{uid}_202612131005` or `INV_CREATE_DAY_{groupId}_20261213`. `windowStart` is the UTC start of the window, formatted as digits only. Subjects are uids, group ids or invitation token hashes, **never IP addresses, phone numbers or emails**.

| Field | Type | Notes |
|---|---|---|
| `scope` | string | Proposed values: `FIN_MIN` \| `FIN_DAY` \| `INV_CREATE_DAY` \| `INV_REDEEM_UID_HOUR` \| `INV_REDEEM_TOKEN_DAY` \| `INV_PREVIEW_UID_HOUR` (limits in API_DESIGN §10) |
| `count` | int | Requests counted in this window. Updated in its own small transaction at pipeline step 4, before the business transaction |
| `windowStart` | timestamp | |
| `expiresAt` | timestamp | TTL: end of the window + 1 day |

A single counter document absorbs at most about one write per second (financial mutations: 60/minute per user), within Firestore's sustained per-document write rate. Counters are an abuse brake, not an accounting record; if contention or cost appears, API_DESIGN §10 says to revisit the mechanism.

### 2.21 `processed_events/{eventId}` — trigger idempotency markers

Server-only. `eventId` is the CloudEvent id of the trigger invocation. A trigger creates the marker with `create()` in the same transaction as its effect; if the marker already exists, the event was already handled and the retry does nothing.

| Field | Type | Notes |
|---|---|---|
| `eventType` | string | e.g. `ledgerEntryCreated` |
| `processedAt` | timestamp | |
| `expiresAt` | timestamp | TTL: 7 days, longer than the trigger retry window |

## 3. Ledger arithmetic (normative)

### 3.1 Number ranges

- `amountMinor` and `baseAmountMinor` ≤ the currency's `maxAmountMinor` from `contracts/currencies.json` (every value ≤ 10¹³; INR: 10¹¹). Percentage weights ≤ 10 000. Custom share weights ≤ 1 000 each, ≤ 50 participants.
- Intermediate products (e.g. 10¹³ × 50 000) can exceed 2⁵³, so the TypeScript implementation uses `BigInt` for **all** intermediate products and converts back to `number` only after range-checking. Dart uses 64-bit `int` (mobile only).
- After applying any ledger entry, every `balances.netMinor` value must satisfy `Number.isSafeInteger` (|x| < 2⁵³), otherwise the transaction aborts with `AMOUNT_OUT_OF_RANGE`. This keeps values exact for JavaScript clients, whose Firestore SDK returns `number`.

### 3.2 Allocation primitive — largest remainder with sequence rotation (`algorithmVersion` 1)

Decision D-06 ([PHASE_0_REVIEW.md](PHASE_0_REVIEW.md) §11): leftover minor units rotate deterministically using a per-group **allocation sequence**, instead of always going to the lowest `memberId`.

**Allocation sequence.** `balances/current.lastAllocationSeq` is a per-group counter. Inside the transaction that **creates** an expense or refund, the server sets `allocationSeq = lastAllocationSeq + 1` on the new document and stores the new counter value. The number is **never changed afterwards**: edits, voids and every recomputation of that expense reuse its stored `allocationSeq`. Settlements, merges and adjustments do not consume allocation numbers. (This is deliberately a separate counter from the journal `seq`, so that interleaved settlements and edits do not disturb the rotation.)

**Exact algorithm.** Inputs: total `T` (integer ≥ 1), `entries` `[(memberId, w)]` (unique ids, integer `w ≥ 0`, Σw > 0), `allocationSeq` (integer ≥ 1). All arithmetic is exact integer arithmetic (TypeScript `BigInt`; Dart `int` on 64-bit mobile).

```
allocate_v1(T, entries, allocationSeq):
  W  = Σ w over all entries                                      (W > 0)
  P  = entries with w > 0, sorted by memberId ascending           (UTF-16 code-unit order)
  n  = |P|
  k  = allocationSeq mod n                                        (0 ≤ k < n)
  for each position j = 0 … n−1 in P:
      rank_j = (j − k) mod n                                      (always 0 … n−1)
      q_j    = floor(T × w_j / W)
      r_j    = (T × w_j) mod W
  L  = T − Σ q_j                                                  (0 ≤ L < number of j with r_j > 0)
  order P by r_j descending, then rank_j ascending                (no further tie possible: ranks are distinct)
  the first L entries in that order: share = q_j + 1, roundingAdjustmentMinor = 1
  all other entries in P:            share = q_j,     roundingAdjustmentMinor = 0
  entries with w = 0:                share = 0,       roundingAdjustmentMinor = 0
  return one result per input entry, sorted by memberId ascending
```

In words: members are arranged in a circle in `memberId` order; the circle's starting point moves forward by one position for every new expense in the group. Among members whose remainders are equal, the one closest to the starting point (going forward) gets the leftover unit first.

**Guarantees.**

- Σ shares = T exactly. Each share is within one minor unit of its exact proportional value, and the rounding unit is recorded per member.
- Σ(T·w_j) = T·W, so Σ r_j = W·L: L is an integer and smaller than the number of entries with a non-zero remainder. A zero-weight member therefore never receives a rounding unit.
- **Deterministic and repeatable:** the result depends only on `T`, the entries and `allocationSeq`, all stored on the expense. Input entry order does not matter (P is sorted). Recomputing the same expense always yields identical results.
- **Cross-platform:** `memberId` is restricted to `[A-Za-z0-9_-]`; Dart `String.compareTo` and JavaScript `<` both compare UTF-16 code units, so P has the same order in both. No hashing, floating point or locale-dependent operation is involved.

**Fairness.** For a fixed set of participants and consecutive expenses, every member holds each rank exactly once in each run of *n* expenses. So when the leftover count is the same each time (typical for repeated equal splits), every member receives exactly the same number of leftover units per run. Limits, stated honestly:

- **Varying participant sets** change *n*, so rotation is round-robin only within runs of the same participant set; there is no systematic bias, but there is no exact per-member guarantee across mixed sets.
- **Periodic patterns can alias** with the rotation. Example: if every second expense in a two-person rent split is the only indivisible one, the same member could always be first. When only some members tie, the next tied member after the starting point wins, so with ties among a subset, gaps in the circle make some tied members win more often (see vectors `custom-tie-seq4/5/6`).
- The amount at stake is under one minor unit per member per expense.

**Alternative considered — hash ordering** (`SHA-256(seed ‖ memberId)`):

- No aliasing with periodic patterns.
- Fairness is only *statistical*: per-member counts follow a random distribution with no bounded deviation, so one member can be unlucky for a long time.
- Needs identical byte-level hashing in Dart and TypeScript, plus a crypto dependency on mobile.

Rejected in favour of the bounded, explainable rotation (D-06).

**Client previews.** The final `allocationSeq` is assigned by the server, so an offline or concurrent preview may assign leftover units to a different member than the server does. A preview uses `lastAllocationSeq + 1 +` (number of earlier queued creations for the group). It may differ by at most one minor unit per member, is labelled provisional, and is replaced by the server result.

**Shared test vectors.** [`contracts/ledger-vectors/v1/allocation-vectors.json`](contracts/ledger-vectors/v1/allocation-vectors.json) holds 31 cases covering:

- equal splits (including the rotation series with `allocationSeq` 1–4), unequal, percentage and custom splits
- `PROPORTIONAL` (refund) allocation
- zero weights, a single member, maximum INR amount, mixed-case ids, unordered input
- validation errors.

Every case must pass unchanged in both the TypeScript and Dart test suites. Each suite also re-runs every case twice and with reversed entry order, and asserts identical output.

This algorithm is `algorithmVersion: 1`. Any behaviour change gets a new version; vectors are kept per version and never deleted.

### 3.3 Split types

| `split.type` | `entries[].value` | Validation (error) | Computation |
|---|---|---|---|
| `EQUAL` | must be `1` | ≥ 1 entry (`VALIDATION_FAILED`) | `allocate_v1(T, weights 1, allocationSeq)` |
| `UNEQUAL` | exact `shareMinor` | each ≥ 0; Σ values = T (`SPLIT_SUM_MISMATCH`) | shares = values; no rounding; `allocationSeq` still assigned and stored |
| `PERCENTAGE` | basis points (1% = 100) | each ≥ 0; Σ = 10 000 (`PERCENT_SUM_INVALID`) | `allocate_v1(T, bps, allocationSeq)` |
| `CUSTOM` | integer share weight | each 0–1000; Σ > 0 (`VALIDATION_FAILED`) | `allocate_v1(T, weights, allocationSeq)` (e.g. 2:1:1 for a couple and two singles) |
| `PROPORTIONAL` | weight = original's `baseShareMinor` | **server-derived only** (refunds in `PROPORTIONAL_TO_ORIGINAL` mode); clients cannot submit it; no 1000 cap | `allocate_v1(T, weights, allocationSeq)` |

Common validation: 1–50 entries, unique `memberId` matching `[A-Za-z0-9_-]{1,40}`, integer values, `1 ≤ T ≤` currency max, `allocationSeq ≥ 1`. `allocate_v1` returns every input entry; the stored expense omits members whose share is 0 and who did not pay or receive.

### 3.4 Multiple payers

`payers[].amountMinor` are exact and must sum to `amountMinor`. No rounding occurs in the expense currency.

### 3.5 Foreign currency (Phase 2)

```
rate = decimal string, > 0, ≤ 15 significant digits, ≤ 12 fractional digits,
       direction BASE_PER_SOURCE  →  exact rational rNum / rDen (rDen = 10^k), BigInt
e_src, e_base = minor-unit exponents from contracts/currencies.json (e.g. INR 2, USD 2, JPY 0, KWD 3)
baseAmountMinor = roundHalfEven( amountMinor × rNum × 10^e_base / (rDen × 10^e_src) )
payers[].baseAmountMinor    = allocate_v1(baseAmountMinor, weights = payers[].amountMinor, allocationSeq)   (receivers[] for refunds)
allocations[].baseShareMinor = allocate_v1(baseAmountMinor, weights = allocations[].shareMinor, allocationSeq)
fx.conversionRemainder      = exact value − floor(exact value), as a decimal string, for audit
```

The rate is **locked** at creation and only changes through an explicit edit (new revision). Balances are kept in the base currency only.

### 3.6 Worked examples

**Equal, indivisible, rotating.** ₹1,000.00 (`100000`) among `m_a`, `m_b`, `m_c`: q = 33333 each, L = 1, all remainders equal, so the rotation decides. n = 3:

| `allocationSeq` | k = seq mod 3 | ranks (m_a, m_b, m_c) | Gets +1 |
|---|---|---|---|
| 1 | 1 | 2, 0, 1 | `m_b` |
| 2 | 2 | 1, 2, 0 | `m_c` |
| 3 | 0 | 0, 1, 2 | `m_a` |
| 4 | 1 | 2, 0, 1 | `m_b` |

Result for `allocationSeq` 1: `m_a 33333`, `m_b 33334 (adj 1)`, `m_c 33333`. Σ = 100000. (Vectors `equal-3way-indivisible-seq1…4`.)

**Percentage.** ₹100.01 (`10001`), 33.33% / 33.33% / 33.34% → bps 3333 / 3333 / 3334.
q = 3333, 3333, 3334 (Σ 10000), L = 1; remainders 3333, 3333, 3334 (×10⁻⁴) → third member gets +1.
Result: `3333, 3333, 3335 (adj 1)`. Σ = 10001. Remainders differ, so the rotation is not used. (Vector `percentage-largest-remainder`.)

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

### 3.8 Zero-sum by operation, and reconciliation

| Operation | Journal lines | Σ |
|---|---|---|
| Create expense | `paid − share` per member | 0 |
| Create refund | `share − received` per member | 0 |
| Edit expense/refund | `effect(new) − storedEffect(current)` | 0 |
| Void | `− storedEffect(current)` | 0 |
| Settlement confirm / reverse | `from ±a`, `to ∓a` | 0 |
| Member merge | `source −n`, `target +n` (moves the source's net balance) | 0 |
| Adjustment | supplied lines, validated zero-sum | 0 |
| Member leave/remove, placeholder claim, role change | no entry (leave/remove only at zero balance) | — |

Zero-sum alone cannot detect an effect applied twice; deterministic entry ids (§2.19) prevent that, and the checks below detect anything else.

**Reconciliation** (scheduled; incremental for groups with `lastSeq > reconciledSeq` after ≥ 10 minutes without writes, plus a weekly full sweep):

- **Check A — journal integrity:** `seq` is contiguous from 1 to `lastSeq`; hash chain verifies; every entry sums to zero; Σ lines per member = `balances.netMinor`.
- **Check B — source integrity:** for every `ACTIVE` expense/refund, recomputing its current version with its `algorithmVersion` reproduces the stored `allocations` and base amounts, and those reproduce `effectAfter` of `currentLedgerEntryId`; Σ payers/receivers = Σ allocations = amount; refunds ≤ originals; every `CONFIRMED`/`REVERSED` settlement has exactly its entries.

If A fails, the cause is an application bug or tampering; if B fails, the cause is a computation bug or bad data. Either sets `reconciliationStatus: MISMATCH`, which:

- blocks financial writes to that group (`GROUP_LEDGER_FROZEN`); reads continue and the app shows "This group's balances are being verified";
- keeps mobile outbox commands queued;
- raises an error-level alert.

The job never silently "fixes" anything.

### 3.9 Corrections and recovery

| Situation | Handling |
|---|---|
| Validation or permission failure | Nothing written (no idempotency record). The outbox marks the command `FAILED`; the user edits it (new `requestId`) or discards it |
| Transaction conflict | Admin SDK retries; the client backs off and retries with the **same** `requestId` |
| Timeout / lost response | Retry with the same `requestId`: replay if it committed, fresh execution if it did not |
| Invariant violation inside a transaction | Aborted; `internal` error; alert. A bug, never retried into success |
| Post-commit side effect fails | Event-trigger retry with idempotent handlers |
| User error in an expense | Edit (new version + entry) or void and recreate |
| Mistaken confirmed settlement | `reverseSettlement` with reason |
| Duplicate member slot | Member merge entry |
| Software bug corrupted balances | Runbook below |

**Recovery runbook** (never edits or deletes an existing entry):

1. Group is frozen by reconciliation (or manually by staff).
2. Export the group's documents.
3. Locate the first bad `seq` using checks A and B.
4. Fix the code.
5. Either rebuild `balances/current` from the journal (if only the cache is wrong) or append zero-sum `ADJUSTMENT` entries with reason, incident id and two staff approvals recorded in `admin_audit_logs`.
6. Re-run reconciliation; unfreeze on success.
7. Notify members whose balances changed.

**Backups:** PITR (7-day window) for recent mass corruption (restore to a new database, then targeted, audited copy-back); daily managed backups retained 35 days, stored in `asia-south1` (managed backups stay in the database's location); a restore drill before launch. A prod-only scheduled **export copy** to a bucket in `asia-south2` is decided on the pre-launch checklist; any export is deleted within the same 35 days ([ADR 0006](docs/adr/0006-backup-and-second-region-export.md)).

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
| `ledger_entries` (collection) | `sourceId` asc, `seq` asc | All entries for one expense/settlement |

`ledger_entries` ordered by `seq` uses the automatic single-field index.

**TTL policies:** `idempotency_keys.expiresAt`, `users/*/notifications.expiresAt`, `rate_limits.expiresAt` (§2.20), `processed_events.expiresAt` (§2.21, trigger idempotency markers).

**Index exemptions** (single-field indexing disabled; these are never queried and uid/memberId-keyed maps would otherwise create index entries per key on every write):
`groups.memberRoles`, `groups.guestAccess`, `balances.netMinor`, `expenses.split`, `expenses.allocations`, `expenses.payers`, `expenses.receivers`, `expenses.notes`, `revisions.snapshot`, `ledger_entries.lines`, `ledger_entries.effectAfter`, `groups.description`.
`memberUids` and `participantMemberIds` stay indexed because they are queried.

## 5. Example documents

`groups/g_7Hk2/`:

```json
{
  "name": "Goa Trip Dec 2026",
  "type": "TRIP",
  "baseCurrency": "INR",
  "timeZone": "Asia/Kolkata",
  "dataRegion": "asia-south1",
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
    { "memberId": "m_a", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 },
    { "memberId": "m_b", "shareMinor": 33334, "baseShareMinor": 33334, "roundingAdjustmentMinor": 1 },
    { "memberId": "m_c", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 }
  ],
  "participantMemberIds": ["m_a", "m_b", "m_c"],
  "algorithmVersion": 1, "allocationSeq": 1,
  "refundOf": null, "refundedMinor": 30000, "activeRefundIds": ["e_92"],
  "currentLedgerEntryId": "EXP_e_91_v1",
  "bookingId": null, "documentIds": [],
  "version": 1, "createdByUid": "u_asha", "updatedByUid": "u_asha",
  "createdAt": "2026-12-05T18:20:00Z", "updatedAt": "2026-12-06T08:00:00Z",
  "lastRequestId": "4f1c2b9e-1d3a-4c55-9a51-2f0e6c0a7d11"
}
```

(`refundedMinor` / `activeRefundIds` shown after the refund below was recorded; server-maintained fields do not change `version`.)

`groups/g_7Hk2/ledger_entries/EXP_e_91_v1`:

```json
{
  "seq": 1, "type": "EXPENSE_CREATED",
  "sourceType": "EXPENSE", "sourceId": "e_91", "sourceVersion": 1, "currency": "INR",
  "lines": [ {"memberId": "m_a", "deltaMinor": 66667}, {"memberId": "m_b", "deltaMinor": -33334}, {"memberId": "m_c", "deltaMinor": -33333} ],
  "effectAfter": { "m_a": 66667, "m_b": -33334, "m_c": -33333 },
  "relatedEntryIds": [], "algorithmVersion": 1, "reason": null,
  "actorUid": "u_asha", "requestId": "4f1c2b9e-1d3a-4c55-9a51-2f0e6c0a7d11",
  "prevHash": "", "hash": "9b1f…", "createdAt": "2026-12-05T18:20:00Z"
}
```

`groups/g_7Hk2/expenses/e_92` — ₹300.00 refund from the shack (overcharge), received by Asha, credited back in proportion to the original split:

```json
{
  "kind": "REFUND", "status": "ACTIVE", "title": "Overcharge refund", "category": "FOOD",
  "occurredOn": "2026-12-06", "currency": "INR", "amountMinor": 30000,
  "baseCurrency": "INR", "baseAmountMinor": 30000, "fx": null,
  "receivers": [ { "memberId": "m_a", "amountMinor": 30000, "baseAmountMinor": 30000, "roundingAdjustmentMinor": 0 } ],
  "refundOf": { "type": "EXPENSE", "id": "e_91", "version": 1 },
  "allocationMode": "PROPORTIONAL_TO_ORIGINAL",
  "split": { "type": "PROPORTIONAL", "entries": [ {"memberId": "m_a", "value": 33333}, {"memberId": "m_b", "value": 33334}, {"memberId": "m_c", "value": 33333} ] },
  "allocations": [
    { "memberId": "m_a", "shareMinor": 10000, "baseShareMinor": 10000, "roundingAdjustmentMinor": 1 },
    { "memberId": "m_b", "shareMinor": 10000, "baseShareMinor": 10000, "roundingAdjustmentMinor": 0 },
    { "memberId": "m_c", "shareMinor": 10000, "baseShareMinor": 10000, "roundingAdjustmentMinor": 1 }
  ],
  "participantMemberIds": ["m_a", "m_b", "m_c"],
  "algorithmVersion": 1, "allocationSeq": 2, "currentLedgerEntryId": "EXP_e_92_v1", "version": 1
}
```

With `PROPORTIONAL_TO_ORIGINAL` the server derives the weights from the original's `baseShareMinor` (here 33333 : 33334 : 33333, W = 100000) and records them as a server-only `PROPORTIONAL` split for audit (no 1 000 weight cap; products are BigInt). Exact shares are 9999.9, 10000.2, 9999.9 → floors 9999, 10000, 9999 (Σ 29998, L = 2). The two largest remainders (`m_a`, `m_c`) both get +1, so the rotation (`allocationSeq` 2) only orders them → 10000 each. (Vector `proportional-refund`.)

Ledger entry `EXP_e_92_v1` (`seq` 2, `REFUND_CREATED`, `relatedEntryIds: ["EXP_e_91_v1"]`): lines `m_a −20000`, `m_b +10000`, `m_c +10000` (share − received). Net after both: `m_a +46667`, `m_b −23334`, `m_c −23333` (Σ 0).

`groups/g_7Hk2/settlements/s_15` — Bilal pays Asha via UPI, awaiting confirmation:

```json
{
  "fromMemberId": "m_b", "toMemberId": "m_a", "amountMinor": 23334, "currency": "INR",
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
{ "currency": "INR", "netMinor": { "m_a": 46667, "m_b": -23334, "m_c": -23333 },
  "lastSeq": 2, "lastAllocationSeq": 2, "lastEntryHash": "4c07…", "reconciledSeq": 2,
  "reconciliationStatus": "OK", "updatedAt": "2026-12-06T08:00:00Z" }
```

## 6. Data lifecycle

| Data | Retention | Deletion behaviour |
|---|---|---|
| User profile, avatar (Phase 2), devices, Auth record (phone/email) | Until account deletion; deletion completed within 30 days of request | Deleted; tokens revoked; member documents pseudonymised (`displayName: "Former member"`, `uid: null`, `upiId: null`) |
| Groups the deleting user owns | — | Ownership must be transferred; otherwise auto-transferred to the longest-standing ADMIN, else MEMBER (logged). A group with no other user members is deleted with the account |
| Financial records in shared groups | Kept for the life of the group (legal retention period TBD, PRD Q5) | Not deleted on one member's account deletion, because other members' balances depend on them; contain member ids, not PII. Free text other members wrote (titles, notes) remains — disclosed before deletion |
| Ledger entries | Life of the group | Never edited; contain member ids only |
| Backups and export copies (PITR, managed backups, any scheduled export) | PITR 7 days; backups and exports 35 days | Deleted data persists in backups and exports until they expire — disclosed in the privacy notice |
| Activity logs | Life of the group | Same pseudonymisation |
| Idempotency keys | 30 days | TTL |
| Notifications | 90 days | TTL |
| Documents/receipts | Follow their linked expense/booking; until deleted by uploader/admin or group deletion | Storage object deleted by server; only sanitised copies are ever stored |
| Invitations | 180 days after expiry/revocation (abuse investigation) | Scheduled cleanup |
