# ADR 0004 — Vitest for Cloud Functions and security-rules tests

| Field | Value |
|---|---|
| Status | Accepted |
| Date | 2026-12-13 |
| Decision | P11-D8 ([docs/phase-1.1/06-decisions.md](../phase-1.1/06-decisions.md)) |
| Approved by | Owner, in chat, 2026-12-13 |
| Changes | [CLAUDE.md](../../CLAUDE.md) technology stack; [DEVELOPMENT_ROADMAP.md](../../DEVELOPMENT_ROADMAP.md) 1.1 |

## Context

CLAUDE.md left the TypeScript test runner open ("Jest/Vitest for functions (decide in Phase 1 ADR)"). It runs:
- the pure ledger tests, which need ≥ 95% line coverage and shared golden vectors;
- functions unit and emulator integration tests;
- Firestore and Storage rules tests with `@firebase/rules-unit-testing`.

## Decision

Use **Vitest** for all TypeScript tests in `functions/` and `firebase/tests/`.

## Consequences

- Native TypeScript and ESM support without a separate transform setup, a Jest-compatible API, and built-in coverage reporting for the ledger target.
- Most Firebase samples use Jest or Mocha. `@firebase/rules-unit-testing` and `firebase-functions-test` are runner-agnostic, so this only affects how samples are adapted.
- Switching runners later is mechanical because the APIs are close.
- The Vitest dependency itself is added with the implementation step that first needs it, with its reason stated in that commit (CLAUDE.md rule 11).
