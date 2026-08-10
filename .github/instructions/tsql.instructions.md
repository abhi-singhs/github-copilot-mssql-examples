---
applyTo: "**/*.sql"
---

# T-SQL instructions

Applies to every `.sql` file in this repository. Full standards in
[`../copilot-instructions.md`](../copilot-instructions.md).

## Always

- `SET NOCOUNT ON;` as the first statement of every procedure
- `SET XACT_ABORT ON;` whenever a transaction is opened
- `TRY`/`CATCH` around every write, with `IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;` then `THROW;`
- Schema-qualify every object reference
- `CREATE OR ALTER` for programmability; existence guards for schema objects
- `DECIMAL(19,4)` for money, `datetime2(3)` UTC via `SYSUTCDATETIME()`
- Match parameter types to the column types they are compared against
- An `MS_Description` extended property on every object, guarded by an existence check

## Never

- Dynamic SQL built by string concatenation — `sp_executesql` with typed parameters, or nothing
- `SELECT *` in a persisted object
- `WITH (NOLOCK)` or `READ UNCOMMITTED`
- `PRINT` for diagnostics
- A cursor or `WHILE` loop where a set-based statement works
- A scalar UDF in `WHERE`, `JOIN`, or a `SELECT` list over large row counts
- `FLOAT`, `REAL`, `MONEY`, or `datetime`

## Stock decrements

A read-then-write decrement loses updates under concurrency, even inside a transaction. Use a
conditional `UPDATE ... WHERE QtyOnHand >= @Quantity` and check `@@ROWCOUNT`, or take
`UPDLOCK, HOLDLOCK` on the read. Say in a comment which you chose and why.

## The legacy schema

Anything under `starter/legacy/` that shipped with the template is frozen. Do not modify
`legacy.usp_ConsumeParts_Legacy`, `legacy.StockOnHand`, `legacy.PartsIssue`, or
`legacy.WorkOrderHeader`. New work goes in `legacy.usp_ConsumeParts`.
