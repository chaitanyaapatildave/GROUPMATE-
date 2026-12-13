# contracts/

Cross-platform contracts shared by Cloud Functions (TypeScript), the Flutter app (Dart) and the web apps. Each app copies or generates code from these files at build time. Never edit a contract in one app only.

| Path | Status | Purpose |
|---|---|---|
| `ledger-vectors/v1/allocation-vectors.json` | Written in Phase 0 | Golden test cases for `allocate_v1` ([DATABASE_SCHEMA.md](../DATABASE_SCHEMA.md) §3.2–3.3). Both the TypeScript and Dart suites must pass every case exactly, and must also re-run each case twice and with reversed entry order and assert identical output |
| `currencies.json` | Written in milestone 1.1 | Pinned ISO 4217 table: exponent, `maxAmountMinor`, enabled flag |
| `error-codes.json` | Written in milestone 1.1 | Stable error reason codes ([API_DESIGN.md](../API_DESIGN.md) §5) |

Rules:
- Vectors for a released `algorithmVersion` are **never edited or deleted**. A behaviour change means a new version folder (`v2/`).
- The v1 vectors were computed with a throw-away reference script and hand-checked against the specification. They have **not** yet been run against any production implementation; that happens in milestone 1.2, the ledger core ([ADR 0001](../docs/adr/0001-phase-numbering.md)).
- Every JSON contract carries an integer `contractVersion` (the vectors use `algorithmVersion` instead). It increases by 1 on every change to the file, so each app can record which version it was built with.

## `currencies.json`

| Field | Meaning |
|---|---|
| `maxAmountMinorUpperBound` | `10000000000000` (10¹³). No currency's `maxAmountMinor` may exceed it, which keeps intermediate ledger products and balances in range ([DATABASE_SCHEMA.md](../DATABASE_SCHEMA.md) §3.1) |
| `currencies[].code` | ISO 4217 alpha-3 code, upper case. Entries are sorted by `code` |
| `currencies[].exponent` | ISO 4217 minor-unit exponent: the number of decimal digits in the minor unit (INR 2: ₹1 = 100 paise). Used for display and, in Phase 2, for currency conversion (§3.5). Never taken from locale libraries |
| `currencies[].maxAmountMinor` | Largest allowed single amount in minor units. INR: `100000000000` (10¹¹ paise = ₹1,00,00,00,000, PRD §5) |
| `currencies[].enabled` | `true` if new money values may use this currency. A disabled or missing code is rejected with `CURRENCY_NOT_ALLOWED` |

Only INR is listed: the MVP uses the group base currency, INR by default, and foreign-currency expenses are Phase 2 (PRD §4–5). The other codes named in DATABASE_SCHEMA §3.5 (USD, JPY, KWD) are exponent examples only. They are added with their own `maxAmountMinor` when Phase 2 multi-currency is approved.

Change rules:
- **An existing currency's `exponent` never changes**, because stored amounts are interpreted with it.
- A currency is never removed once any amount may use it; set `enabled: false` instead. Disabling stops new values only; stored amounts stay valid.
- Adding a currency or changing `maxAmountMinor` is a product decision that needs owner approval and the matching PRD/DATABASE_SCHEMA update. `maxAmountMinor` must stay ≤ `maxAmountMinorUpperBound`.
- The `allocate_v1` vectors carry no currency; their largest total (`equal-max-inr`, `100000000000`) equals the INR `maxAmountMinor`. Lowering that limit would turn that vector into an out-of-range case, so it needs a new vector version.

## `error-codes.json`

| Field | Meaning |
|---|---|
| `clientRetryPolicy` | Which HTTPS codes clients retry automatically (jittered backoff, **same** `requestId`) and which never ([API_DESIGN.md](../API_DESIGN.md) §5). Codes without a reason (`unavailable`, `deadline-exceeded`, `aborted`) come from the platform |
| `errors[].reason` | Stable `details.reason` string, `SCREAMING_SNAKE_CASE`. Clients branch and localise on it, never on `message` |
| `errors[].httpsCode` | The `HttpsError` code the reason is always returned with |
| `errors[].description` | Developer-facing meaning. Not user-facing text; user messages are localised in each app |
| `errors[].details` | Optional. Extra `details` fields documented for this reason (e.g. `fieldErrors`) |
| `errors[].clientHandling` | Optional. Overrides the retry policy for this reason. `KEEP_QUEUED_UNTIL_UNFROZEN`: the outbox keeps the command queued until the group is unfrozen |

Entries are grouped by `httpsCode` in the order of the API_DESIGN §5 table.

Change rules:
- A `reason` is **never renamed or removed**, and its `httpsCode` never changes: installed app versions depend on both. A reason that is no longer produced stays listed.
- New reasons are added together with the API_DESIGN §5 table in the same change.
- Every `error` value in the ledger vectors must be a `reason` in this file.
