# contracts/

Cross-platform contracts shared by Cloud Functions (TypeScript), the Flutter app (Dart) and the web apps. Each app copies or generates code from these files at build time. Never edit a contract in one app only.

| Path | Status | Purpose |
|---|---|---|
| `ledger-vectors/v1/allocation-vectors.json` | Written in Phase 0 | Golden test cases for `allocate_v1` ([DATABASE_SCHEMA.md](../DATABASE_SCHEMA.md) §3.2–3.3). Both the TypeScript and Dart suites must pass every case exactly, and must also re-run each case twice and with reversed entry order and assert identical output |
| `currencies.json` | Phase 1.0 | Pinned ISO 4217 table: exponent, `maxAmountMinor`, enabled flag |
| `error-codes.json` | Phase 1.0 | Stable error reason codes |

Rules:
- Vectors for a released `algorithmVersion` are **never edited or deleted**. A behaviour change means a new version folder (`v2/`).
- The v1 vectors were computed with a throw-away reference script and hand-checked against the specification. They have **not** yet been run against any production implementation; that happens in Phase 1.1.
