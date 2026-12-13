# ADR 0006 — Backups stay in-region; second-region copy is a separate export

| Field | Value |
|---|---|
| Status | Accepted (wording now; export mechanism deferred to the pre-launch checklist) |
| Date | 2026-12-13 |
| Decision | P11-D11, as modified by the owner ([docs/phase-1.1/06-decisions.md](../phase-1.1/06-decisions.md)) |
| Approved by | Owner, in chat, 2026-12-13 |
| Changes | [ARCHITECTURE.md](../../ARCHITECTURE.md) §6; [DATABASE_SCHEMA.md](../../DATABASE_SCHEMA.md) §3.9, §6; [SECURITY.md](../../SECURITY.md) §9, §10; [DEVELOPMENT_ROADMAP.md](../../DEVELOPMENT_ROADMAP.md) Phase 5 |

## Context

Phase 0 documents say prod has "daily managed backups/exports retained 35 days, with a copy in `asia-south2`". Firebase documentation (verified 2026-12-13) states that Firestore managed backups are stored in the same location as the database. A managed backup therefore cannot have a copy in another region. A second-region copy has to be a separate **export** to a Cloud Storage bucket in that region.

SECURITY §9 also promises users, before they delete their account, that "backups expire within 35 days". Any second copy of the data must keep that promise.

## Decision

1. **Wording, now:** managed backups and PITR stay in `asia-south1`. A second-region copy, if built, is called an **export copy**, never a "backup copy".
2. **Mechanism, deferred:** a prod-only scheduled Firestore export to a bucket in `asia-south2` is decided and built as an item on the pre-launch checklist (roadmap Phase 5), not in Phase 1.
3. **Retention rule, binding now:** any export (to any region) must be deleted within the same 35-day limit as backups, for example with a bucket lifecycle rule. Its bucket gets restricted IAM access and no public access.
4. If the export is not built, the documents must say plainly that no copy outside `asia-south1` exists.

## Consequences

- The documents now describe what Firestore actually does.
- The 35-day promise to deleting users holds for every copy of their data.
- Exports add read operations and bucket storage in prod only; the cost is verified before launch.
- Until the export exists, a regional outage in `asia-south1` has no second-region copy to restore from.
