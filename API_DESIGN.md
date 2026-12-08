# GROUPMATE+ — API Design (Cloud Functions)

| Field | Value |
|---|---|
| Status | Draft v0.1 (Phase 0) |
| Last updated | 2026-12-08 |
| Related | [ARCHITECTURE.md](ARCHITECTURE.md), [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md), [SECURITY.md](SECURITY.md) |

---

## 1. Overview

- **Style:** Firebase **Callable** functions (HTTPS, 2nd gen) for every client-initiated mutation. Callables carry the Firebase ID token and App Check token automatically and map errors to typed codes on all SDKs.
- **Region:** `asia-south1`.
- **Runtime:** Node.js LTS (22 at time of writing), TypeScript strict mode.
- **Validation:** `zod` schemas, one per callable, in `functions/src/modules/<module>/schema.ts`.
- **Naming:** `verbNoun` in camelCase (`createExpense`). Callables are versioned by adding a new name (`createExpenseV2`) only if a breaking change is unavoidable; additive optional fields are non-breaking.
- **No REST/HTTP endpoints** in MVP except webhooks in later phases (store notifications), which verify provider signatures.

## 2. Common request contract

Every mutating callable accepts:

```ts
{
  requestId: string;   // UUID v4, generated once by the client per user intent, reused on retries
  groupId?: string;    // for group-scoped operations
  // ...operation-specific fields
}
```

Every successful response:

```ts
{
  ok: true;
  data: { ... };       // operation-specific
  replayed: boolean;   // true when served from the idempotency record
}
```

Money in requests and responses is **always** `{ amountMinor: number (integer), currency: "INR" }`-style fields; never decimals.

## 3. Authentication requirements

| Requirement | Applies to |
|---|---|
| Signed-in Firebase user (`request.auth` present) | All callables |
| Non-anonymous user | All except `getInvitationPreview`, `redeemInvitation` (guest), and guest-permitted operations |
| Valid App Check token | All callables (`enforceAppCheck: true`) |
| App Check replay protection | `createInvitation`, `redeemInvitation`, `requestAccountDeletion` |
| Group role check (inside transaction) | All group-scoped callables, per matrix in [SECURITY.md](SECURITY.md) §3.1 |
| `platformRole` claim + recent auth (`auth_time` < 15 min) | Admin callables (Phase 4) |
| Account status `ACTIVE` | All mutating callables |

## 4. Handler pipeline

```
1. requireAuth(request)                → UNAUTHENTICATED
2. App Check (framework-enforced)      → UNAUTHENTICATED
3. schema.parse(request.data)          → INVALID_ARGUMENT  (details.fieldErrors)
4. rate limit (per uid / per op)       → RESOURCE_EXHAUSTED
5. db.runTransaction:
   a. read idempotency_keys/{uid}_{requestId}
        exists & same requestHash      → return stored result, replayed: true
        exists & different hash        → FAILED_PRECONDITION IDEMPOTENCY_KEY_REUSED
   b. read group, check status ACTIVE and reconciliationStatus OK, check role
   c. read affected entities (+ expectedVersion check)
   d. compute via ledger/ (pure)
   e. assert invariants
   f. write entity, revision/event, balances, activity_log, idempotency record
6. return result
```

Side effects that must not be retried with the transaction (push notifications) run in Firestore triggers on the written documents, never inside the transaction.

## 5. Error handling

Errors use `HttpsError(code, message, details)`. `message` is safe to display generically; `details.reason` is a stable machine-readable code for client logic and localisation.

| HTTPS code | `details.reason` | Meaning |
|---|---|---|
| `unauthenticated` | `AUTH_REQUIRED` | No/invalid ID token or App Check token |
| `permission-denied` | `NOT_A_MEMBER`, `ROLE_FORBIDDEN`, `GUEST_FORBIDDEN`, `NOT_RECEIVER` | Authorisation failure |
| `invalid-argument` | `VALIDATION_FAILED` (+ `fieldErrors`), `SPLIT_SUM_MISMATCH`, `PAYER_SUM_MISMATCH`, `PERCENT_SUM_INVALID`, `AMOUNT_OUT_OF_RANGE`, `UNKNOWN_MEMBER`, `CURRENCY_NOT_ALLOWED` | Bad input |
| `not-found` | `GROUP_NOT_FOUND`, `EXPENSE_NOT_FOUND`, `SETTLEMENT_NOT_FOUND`, `INVITATION_INVALID` | Missing entity (`INVITATION_INVALID` also covers expired/revoked — no enumeration) |
| `failed-precondition` | `VERSION_CONFLICT`, `GROUP_ARCHIVED`, `GROUP_LEDGER_FROZEN`, `INVALID_STATE_TRANSITION`, `MEMBER_HAS_BALANCE`, `BASE_CURRENCY_LOCKED`, `IDEMPOTENCY_KEY_REUSED`, `GROUP_FULL` | Valid input, wrong state |
| `resource-exhausted` | `RATE_LIMITED` | Too many requests |
| `internal` | `INTERNAL` | Unexpected; logged with `requestId`, no internals leaked |

Example error:

```json
{
  "error": {
    "status": "INVALID_ARGUMENT",
    "message": "The split does not add up to the expense amount.",
    "details": {
      "reason": "SPLIT_SUM_MISMATCH",
      "expectedMinor": 100000,
      "actualMinor": 99900
    }
  }
}
```

Client rules: retry only `unavailable`, `deadline-exceeded`, `internal` (with backoff, same `requestId`); never auto-retry `invalid-argument`, `permission-denied`, `failed-precondition`.

## 6. Idempotency for financial operations

- **Mandatory** `requestId` on every mutating callable; financial callables reject requests without it.
- Key = `idempotency_keys/{uid}_{requestId}` (scoped per user so one user cannot collide with or probe another's keys).
- `requestHash` = SHA-256 of canonical JSON (sorted keys) of the **validated** input excluding `requestId`.
- The idempotency record is written **in the same transaction** as the financial change, so either both exist or neither does.
- Same key + same hash → stored response, `replayed: true`. Same key + different hash → `IDEMPOTENCY_KEY_REUSED`.
- TTL 30 days. The mobile outbox discards commands older than 7 days (user is asked to re-submit), so a replay is always within the TTL window.
- Optimistic concurrency (`expectedVersion`) is separate from idempotency: idempotency prevents duplicates; versions prevent lost updates.

## 7. Callable catalogue

### 7.1 Groups and members (Phase 1)

| Callable | Role | Purpose |
|---|---|---|
| `createGroup` | any user | Create group; caller becomes OWNER and first member |
| `updateGroup` | OWNER/ADMIN | Name, description, type, settings; `baseCurrency` only before first expense |
| `archiveGroup` | OWNER | Read-only afterwards |
| `addPlaceholderMember` | OWNER/ADMIN | Add a named member without an account |
| `removeMember` | OWNER/ADMIN | Fails with `MEMBER_HAS_BALANCE` unless balance is zero; otherwise status `REMOVED` |
| `leaveGroup` | self | Same balance rule |
| `changeMemberRole` | OWNER (ADMIN for ADMIN↔MEMBER) | |
| `transferOwnership` | OWNER | |

### 7.2 Invitations

| Callable | Role | Phase |
|---|---|---|
| `createInvitation` | OWNER/ADMIN | 1 (`MEMBER`, `CLAIM`), 2 (`GUEST`) |
| `listInvitations` | OWNER/ADMIN | 1 |
| `revokeInvitation` | OWNER/ADMIN | 1 |
| `getInvitationPreview` | signed-in (incl. anonymous) | 1 — returns group name, inviter display name, member count; nothing else |
| `redeemInvitation` | signed-in (anonymous allowed for `GUEST`) | 1 |

### 7.3 Expenses (Phase 1)

| Callable | Role | Purpose |
|---|---|---|
| `createExpense` | member (guest if permitted) | Create `EXPENSE` or `REFUND` |
| `updateExpense` | creator or OWNER/ADMIN | New version + revision; requires `expectedVersion` |
| `voidExpense` | creator or OWNER/ADMIN | Status `VOIDED`, reverses balance effect; requires `reason` |
| `previewSplit` | member | Optional: server-computed allocation without writing (used by web, and by mobile to double-check edge cases) |

### 7.4 Settlements (Phase 1)

| Callable | Role | Transition |
|---|---|---|
| `recordSettlement` | payer member (or admin recording for a placeholder payer) | → `PENDING_CONFIRMATION` |
| `confirmSettlement` | receiver (or admin on behalf of placeholder receiver, if allowed) | `PENDING_CONFIRMATION` → `CONFIRMED` (applies balance) |
| `rejectSettlement` | receiver | `PENDING_CONFIRMATION` → `REJECTED` |
| `cancelSettlement` | recorder | `PENDING_CONFIRMATION` → `CANCELLED` |
| `reverseSettlement` | receiver or OWNER/ADMIN | `CONFIRMED` → `REVERSED` (applies opposite delta); requires `reason` |
| `getSettlementPlan` | member/guest | Simplified transfers from current balances (read-only) |

### 7.5 Account

| Callable | Phase |
|---|---|
| `requestAccountDeletion` | 1 |
| `exportMyData` | 2 |

### 7.6 Later phases

`generateGroupReport` (2), `createPollResults` for anonymous polls (later), `parseReceipt` / `parseExpenseText` / `summarizeGroup` (3, suggestions only — never write financial data), `admin*` callables (4), store webhooks `onPlayNotification` / `onAppStoreNotification` (5).

### 7.7 Triggers and scheduled jobs

| Function | Type | Purpose | Phase |
|---|---|---|---|
| `reconcileBalances` | scheduled (daily, + after N writes) | Recompute and verify balances (§3.8 of schema) | 1 |
| `expireInvitations` | scheduled (hourly) | Mark expired invitations; remove expired guest uids from group maps | 1 |
| `onUserDeleted` | Auth trigger | Pseudonymise member docs, delete profile data | 1 |
| `onSettlementWritten` | Firestore trigger | Notify receiver/payer | 2 |
| `onExpenseWritten` | Firestore trigger | Notify participants; update booking aggregates | 2 |
| `onDocumentUploaded` | Storage trigger | Magic-byte check, mark verified | 2 |

## 8. Request and response examples

### 8.1 `createExpense` — equal split

Request:

```json
{
  "requestId": "4f1c2b9e-1d3a-4c55-9a51-2f0e6c0a7d11",
  "groupId": "g_7Hk2",
  "kind": "EXPENSE",
  "title": "Dinner at beach shack",
  "category": "FOOD",
  "occurredOn": "2026-12-05",
  "currency": "INR",
  "amountMinor": 100000,
  "payers": [ { "memberId": "m_a", "amountMinor": 100000 } ],
  "split": {
    "type": "EQUAL",
    "entries": [ { "memberId": "m_a", "value": 1 }, { "memberId": "m_b", "value": 1 }, { "memberId": "m_c", "value": 1 } ]
  },
  "notes": null
}
```

Response:

```json
{
  "ok": true,
  "replayed": false,
  "data": {
    "expenseId": "e_91",
    "version": 1,
    "baseAmountMinor": 100000,
    "allocations": [
      { "memberId": "m_a", "shareMinor": 33334, "baseShareMinor": 33334, "roundingAdjustmentMinor": 1 },
      { "memberId": "m_b", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 },
      { "memberId": "m_c", "shareMinor": 33333, "baseShareMinor": 33333, "roundingAdjustmentMinor": 0 }
    ],
    "balanceDelta": { "m_a": 66666, "m_b": -33333, "m_c": -33333 }
  }
}
```

### 8.2 `createExpense` — percentage split, two payers

```json
{
  "requestId": "0b7a...", "groupId": "g_7Hk2", "kind": "EXPENSE",
  "title": "Villa booking", "category": "STAY", "occurredOn": "2026-12-02",
  "currency": "INR", "amountMinor": 4500000,
  "payers": [ { "memberId": "m_a", "amountMinor": 3000000 }, { "memberId": "m_b", "amountMinor": 1500000 } ],
  "split": { "type": "PERCENTAGE", "entries": [
    { "memberId": "m_a", "value": 4000 }, { "memberId": "m_b", "value": 3000 }, { "memberId": "m_c", "value": 3000 } ] }
}
```

### 8.3 `createExpense` — refund

```json
{
  "requestId": "9c2d...", "groupId": "g_7Hk2", "kind": "REFUND",
  "refundOfExpenseId": "e_91", "title": "Overcharge refund", "category": "FOOD",
  "occurredOn": "2026-12-06", "currency": "INR", "amountMinor": 30000,
  "payers": [ { "memberId": "m_a", "amountMinor": 30000 } ],
  "split": { "type": "EQUAL", "entries": [ { "memberId": "m_a", "value": 1 }, { "memberId": "m_b", "value": 1 }, { "memberId": "m_c", "value": 1 } ] }
}
```

For `REFUND`, `payers` are the members who received the refund money. Validation: if `refundOfExpenseId` is set, the referenced expense must be `ACTIVE`, same group, and the total of all active refunds against it must not exceed its `amountMinor` (else `AMOUNT_OUT_OF_RANGE`).

### 8.4 `updateExpense`

```json
{
  "requestId": "d41e...", "groupId": "g_7Hk2", "expenseId": "e_91", "expectedVersion": 1,
  "changes": { "amountMinor": 120000, "payers": [ { "memberId": "m_a", "amountMinor": 120000 } ] },
  "reason": "Forgot the dessert"
}
```

Response includes the new `version`, new `allocations` and the `balanceDelta` applied (`newDelta − oldDelta`). If the stored version ≠ `expectedVersion` → `failed-precondition / VERSION_CONFLICT` with `details.currentVersion`.

### 8.5 `voidExpense`

```json
{ "requestId": "77aa...", "groupId": "g_7Hk2", "expenseId": "e_91", "expectedVersion": 2, "reason": "Duplicate entry" }
```

### 8.6 `recordSettlement` → `confirmSettlement`

```json
{ "requestId": "a0e6...", "groupId": "g_7Hk2", "fromMemberId": "m_b", "toMemberId": "m_a",
  "amountMinor": 23333, "currency": "INR", "method": "UPI",
  "externalReference": "UTR 6345XXXXXX12", "note": "Goa dinner" }
```

```json
{ "ok": true, "replayed": false,
  "data": { "settlementId": "s_15", "status": "PENDING_CONFIRMATION", "version": 1,
            "upiIntent": { "available": true, "payeeVpaPresent": true } } }
```

The client builds the `upi://pay?...` intent locally from the receiver's opted-in UPI ID; the server never treats launching it as payment. Receiver then:

```json
{ "requestId": "c3f9...", "groupId": "g_7Hk2", "settlementId": "s_15", "expectedVersion": 1 }
```

```json
{ "ok": true, "replayed": false,
  "data": { "settlementId": "s_15", "status": "CONFIRMED", "version": 2,
            "balanceDelta": { "m_b": 23333, "m_a": -23333 } } }
```

### 8.7 `createInvitation` / `redeemInvitation`

```json
{ "requestId": "5e1b...", "groupId": "g_7Hk2", "type": "GUEST",
  "maxUses": 1, "expiresInDays": 7, "guestAccessDays": 14,
  "guestPermissions": { "canAddExpenses": false, "canRecordSettlements": true }, "targetMemberId": "m_c" }
```

```json
{ "ok": true, "replayed": false,
  "data": { "invitationDisplayId": "Qm9vLXNo", "url": "https://<guest-host>/join#t=<43-char-token>",
            "expiresAt": "2026-12-15T10:00:00Z" } }
```

The raw token appears **only** in this one response; on idempotent replay the server cannot return it again (it stores only the hash), so replay returns `{ tokenUnavailable: true }` and the client keeps the URL from the first response or creates a new invitation.

```json
{ "requestId": "8f20...", "token": "<43-char-token>" }
```

```json
{ "ok": true, "replayed": false,
  "data": { "groupId": "g_7Hk2", "memberId": "m_c", "role": "GUEST", "accessExpiresAt": "2026-12-22T10:00:00Z" } }
```

## 9. Input validation rules (selected)

| Field | Rule |
|---|---|
| `requestId` | UUID v4 string |
| `groupId`, `memberId`, `expenseId` | 1–40 chars `[A-Za-z0-9_-]` |
| `title` | trimmed, 1–100 chars, no control characters |
| `notes` | ≤ 1000 chars |
| `currency` | ISO 4217 code in the server's supported list; = group base currency unless `allowForeignCurrency` (Phase 2) |
| `amountMinor` | integer, `1 ≤ x ≤ 10^11` (`Number.isSafeInteger`) |
| `occurredOn` | valid `YYYY-MM-DD`, not more than 1 day in the future (IST), not before 2000-01-01 |
| `payers` | 1–50 entries, unique active members, amounts ≥ 1 integer, Σ = `amountMinor` |
| `split.entries` | 1–50 unique active members; values per type ([DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) §3.3) |
| `fromMemberId` ≠ `toMemberId` | both active members of the group |
| `reason` | required for void/reverse, 3–200 chars |
| Unknown fields | rejected (`zod` `.strict()`) |

## 10. Rate limits (initial)

| Scope | Limit |
|---|---|
| Financial mutations per user | 60 / minute, 2 000 / day |
| `createInvitation` per group | 50 / day |
| `redeemInvitation` per uid | 10 / hour; per IP 30 / hour |
| `getInvitationPreview` per uid | 30 / hour |

Implemented with counter documents (TTL) in Firestore for MVP; revisit if cost or contention appears.
