# Non-Functional Requirements

**Document:** MFS-NFR-2026-014
**Applies to:** Work Order & Parts Consumption module

These are the targets your implementation is measured against. The scorecard checks several of
them mechanically — see `rubric/SCORING.md`.

---

## 1. Performance

| ID | Requirement | Target |
| --- | --- | --- |
| NFR-P1 | `usp_ConsumeParts` end-to-end | p95 under **200 ms** at 1M consumption rows |
| NFR-P2 | Work order search by number, site, or technician | under **500 ms** |
| NFR-P3 | Parts-consumed-by-work-order report | under **500 ms** |
| NFR-P4 | Consumption-by-technician report over a 90-day range | under **2 s** |
| NFR-P5 | Any query on the hot path | **no table scans** on tables above 100,000 rows |

Measurement method: `SET STATISTICS IO, TIME ON`, warm cache, executed against the volume dataset
produced by `starter/data/generate-volume.sql`. Record logical reads and elapsed time before and
after your changes.

> The scorecard's performance gate runs against whatever `db/data/generate-volume.sql` put in your
> database, with a fixed logical-reads threshold — nothing is scaled for you. Generate at least
> 100,000 rows. The full 1M-row targets above are what you measure and report in
> `docs/07-optimization.md`.

## 2. Security

| ID | Requirement |
| --- | --- |
| NFR-S1 | **No dynamic SQL built by string concatenation.** If dynamic SQL is genuinely required, use `sp_executesql` with typed parameters and `QUOTENAME()` for identifiers. |
| NFR-S2 | Every stored procedure parameter is strongly typed and length-bounded. No `NVARCHAR(MAX)` where a bounded length is known. |
| NFR-S3 | **Least privilege.** The application connects as a role that has `EXECUTE` on procedures only. No `SELECT`, `INSERT`, `UPDATE`, or `DELETE` granted directly on any table. |
| NFR-S4 | A read-only role exists for Finance with `SELECT` on reporting views only — not on base tables. |
| NFR-S5 | No `EXECUTE AS OWNER` used to escalate around a missing grant. |
| NFR-S6 | Error messages returned to callers must not leak schema names, object names, or row data. |
| NFR-S7 | Input validation happens in the database, not only in the caller. Assume the caller is hostile. |

Reference: OWASP Top 10 (A03 Injection, A01 Broken Access Control) and CWE-89.

## 3. Auditability

| ID | Requirement |
| --- | --- |
| NFR-A1 | Every insert, update, and delete against work orders and consumption lines is recorded in an audit table. |
| NFR-A2 | An audit row captures **who** (database and application principal), **when** (UTC), **what** (table and key), and **before/after** values for changed columns. |
| NFR-A3 | Audit rows are **append-only**. No process in this module may update or delete them. |
| NFR-A4 | Audit data is retained for **7 years**. |
| NFR-A5 | The audit trail must survive a rollback of the *business* transaction only where the business transaction actually committed — audit must not report writes that never happened. |

## 4. Data integrity

| ID | Requirement |
| --- | --- |
| NFR-D1 | All timestamps are stored as `datetime2(3)` in **UTC**, written with `SYSUTCDATETIME()`. Local time is a presentation concern. |
| NFR-D2 | All monetary values are `DECIMAL(19,4)`. Floating-point types are not permitted for money or quantity. |
| NFR-D3 | Referential integrity is enforced by foreign keys, not by application code. |
| NFR-D4 | Every foreign key column is indexed. |
| NFR-D5 | Business invariants that can be expressed as `CHECK` constraints must be, rather than being enforced only in procedures. |
| NFR-D6 | Consumption is atomic and correct under concurrency: no lost updates, no double-spend of the last unit in stock. Demonstrate this, don't assert it. |
| NFR-D7 | Soft-delete or status flags rather than physical deletes for anything referenced by history. |

## 5. Maintainability

| ID | Requirement |
| --- | --- |
| NFR-M1 | All object names are schema-qualified. Nothing lives in `dbo` by default without a reason. |
| NFR-M2 | Every procedure begins `SET NOCOUNT ON;` and uses `SET XACT_ABORT ON;` where it opens a transaction. |
| NFR-M3 | Every procedure that writes uses `TRY`/`CATCH` with a deterministic rollback path. |
| NFR-M4 | No `SELECT *` in any persisted object. |
| NFR-M5 | No `WITH (NOLOCK)` — if a read needs to tolerate dirty data, say so explicitly and justify it. |
| NFR-M6 | Every table, view, procedure, and function carries a description as an extended property. |
| NFR-M7 | Scripts are idempotent and re-runnable. Deploying twice must not fail. |

## 6. Testability

| ID | Requirement |
| --- | --- |
| NFR-T1 | Unit tests use tSQLt and run without external dependencies. |
| NFR-T2 | Tests are deterministic — no dependence on the current date, on identity seed values, or on execution order. |
| NFR-T3 | Negative paths and security paths are tested, not just the happy path. |
| NFR-T4 | The refactored `usp_ConsumeParts` is covered by characterization tests that pass against **both** the legacy and the refactored implementation. |

## 7. Operability

| ID | Requirement |
| --- | --- |
| NFR-O1 | Failures raise a numbered error (≥ 50000) with enough context to identify the work order, part, and location involved. |
| NFR-O2 | No diagnostic output via `PRINT`. Anything worth knowing at 02:00 is worth persisting. |
| NFR-O3 | The module deploys from scripts in a fixed, documented order with no manual steps. |
