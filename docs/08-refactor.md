# 08 — Refactoring the Legacy Procedure

`legacy.usp_ConsumeParts_Legacy` → `legacy.usp_ConsumeParts`.

Signature, return codes and observable behaviour are identical. Nine characterization tests hold
them together.

---

## What the legacy procedure does

**Inputs**

| Parameter | Meaning |
| --- | --- |
| `@WorkOrderNo VARCHAR(20)` | Legacy work order number |
| `@PartNumber NVARCHAR(100)` | Part number. Note the width — the column is `VARCHAR(20)`. |
| `@Qty INT` | Quantity. Whole numbers only on this interface. |
| `@LocationCode VARCHAR(10)` | Stocking location |
| `@IssuedBy VARCHAR(50)` | Issuing user |
| `@Reverse BIT = 0` | 0 issues, 1 reverses |

**Preconditions, in order**

1. Work order exists in `legacy.WorkOrderHeader`. If not: `RAISERROR` *"Work order not found: X"*,
   `RETURN 1`. Nothing written.
2. Part exists in `stock.Part`. If not: `RAISERROR` *"Part not found: X"*, `RETURN 2`.
3. `@Qty > 0`. If not: `RAISERROR` *"Quantity must be greater than zero"*, `RETURN 3`.

Each check is a `RAISERROR` **and** a return code, so a caller sees both. There is no transaction
around any of it.

**Effects — issue path (`@Reverse = 0`)**

1. Reads the part row (`SELECT *` into a temp table) to get the current cost
2. If no `legacy.StockOnHand` row exists for the part and location, inserts one at zero
3. `UPDATE ... SET QtyOnHand = QtyOnHand - @Qty` — no floor, goes negative freely
4. Inserts a `legacy.PartsIssue` row with `UnitCost` = current cost, `LineTotal` = cost × qty
5. `UPDATE legacy.WorkOrderHeader SET TotalPartsCost = TotalPartsCost + @LineTotal`

**Effects — reversal path (`@Reverse = 1`)**

Opens a cursor over unreversed `PartsIssue` rows for the work order, part and location, ordered by
`IssueId`, and loops `WHILE @@FETCH_STATUS = 0 AND @remaining > 0`. Per row: flags it reversed,
adds its *full* quantity back to stock, and subtracts `@issueqty * legacy.fn_PartCost(...)` from
the header total. If quantity remains after the cursor is exhausted, it `PRINT`s a warning and
returns 0 anyway.

**Return codes:** 0 success, 1 work order not found, 2 part not found, 3 invalid quantity.

**Surprising behaviour**

- A missing stock row is created at zero and then driven negative, so the first issue at a new
  location always leaves a negative balance
- Reversal releases **whole issue rows**: asking to reverse 1 of a 4-unit issue reverses all 4
- Reversal costs at *today's* price, not the price on the row being reversed
- No transaction: a failure partway through leaves stock decremented with no issue row
- `#chk` is left undropped on the two early-return paths

## Anti-patterns found

| # | Anti-pattern | Where | Consequence |
| --- | --- | --- | --- |
| 1 | Dynamic SQL by string concatenation | Both validation checks | **Remotely exploitable.** See `docs/04-security.md`. |
| 2 | `SELECT *` into a temp table | Issue path | Reads every column to use one; breaks silently if the table gains a column |
| 3 | `WITH (NOLOCK)` throughout | 5 places | Dirty reads on the values that drive the write |
| 4 | Cursor | Reversal path | Row-by-row where a set-based update works |
| 5 | No transaction anywhere | Whole procedure | Partial failure leaves stock and issues inconsistent (BR-05 violated) |
| 6 | No `TRY`/`CATCH` | Whole procedure | Nothing is recoverable, nothing is logged |
| 7 | Scalar UDF in a `WHERE` clause | `legacy.fn_PartCost(PartNumber) >= 0` | Executed per row; prevents index usage |
| 8 | `NVARCHAR(100)` parameter vs `VARCHAR(20)` column | `WHERE PartNumber = @PartNumber` | Implicit conversion of the **column** — index unusable, scan every time |
| 9 | `RAISERROR` with a built string, no error number | 3 places | Callers cannot branch on the failure; NFR-O1 unmet |
| 10 | `PRINT` as the logging mechanism | 5 places | *"that message goes nowhere"* — workshop 4 |
| 11 | `FLOAT` for money | `UnitCost`, `LineTotal`, `TotalPartsCost` | Rounding drift into the figure Finance reconciles |
| 12 | `GETDATE()` rather than `SYSUTCDATETIME()` | 3 places | Server-local time; NFR-D1 violated |
| 13 | No `SET NOCOUNT ON` | Top | Spurious row-count messages on every statement |
| 14 | Temp table for a single scalar | `#chk` | And leaked on two of five exit paths |
| 15 | A comment reading `2023-02-28 (dont remember - JT)` | Header | Not a code smell. Still the most honest line in the file. |

## Characterization test strategy

Nine tests in `tests/240-tests-characterization.sql`, all in class `MFS`.

**Two identical fixtures.** `MFS.CharFixture` builds `WO-CHR-A`/`CHR-A` and `WO-CHR-B`/`CHR-B` with
identical headers and identical stock. The legacy procedure runs against A, the refactored one
against B, and the resulting state is compared. Building the fixtures identically is the whole
trick — if they diverge, the comparison is worthless.

**Compared:** `StockOnHand.QtyOnHand`, `WorkOrderHeader.TotalPartsCost`, and the full contents of
`PartsIssue` via `tSQLt.AssertEqualsTable` — not just aggregates, because an aggregate hides a
wrong `UnitCost` on the row.

**Written first.** All nine passed against the legacy procedure before a line of the replacement
existed. That is what makes them characterization tests rather than unit tests: they assert what
the code *does*, not what it should.

Return codes are compared via `TRY`/`CATCH` on both sides. Both procedures raise **and** return, so
a caller with a `TRY` block sees the error rather than the code; what the tests assert is that both
behave the same way.

## What changed

| Was | Now |
| --- | --- |
| `EXEC(@sql)` on a concatenated string | Direct parameterised `EXISTS` checks |
| `SELECT *` into `#part` | A scalar subquery for the one column needed |
| `WITH (NOLOCK)` × 5 | Removed; default isolation |
| Cursor over issue rows | One set-based `UPDATE` driven by a window function |
| No transaction | Explicit transaction around the writes |
| No error handling | `TRY`/`CATCH` with an `XACT_STATE()`-guarded rollback |
| `legacy.fn_PartCost()` in `WHERE` | Removed; the cost is read once into a variable |
| `NVARCHAR(100)` vs `VARCHAR(20)` | One explicit narrowing cast, then `VARCHAR`-to-`VARCHAR` throughout |
| No `SET NOCOUNT ON` | Added, plus `SET XACT_ABORT ON` |
| `#chk` temp table | Gone |

**Replacing the cursor while preserving its behaviour** was the only genuinely fiddly part. The
cursor reversed whole rows until the requested quantity was met, which means a row straddling the
boundary is still reversed in full. A naive `WHERE RunningTotal <= @Qty` changes that. The
equivalent set-based form computes the running total over *preceding* rows only:

```sql
RunningBefore = ISNULL(SUM(pi.Qty) OVER (
    ORDER BY pi.IssueId
    ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)
...
WHERE c.RunningBefore < @Qty
```

`MFS.[test char reversal returns whole issue rows]` is the test that catches getting this wrong.

**The one thing deliberately not preserved** is the absence of a transaction. The original could
leave stock decremented with no issue row. That is not behaviour worth keeping — it is the defect
that made the module untrustworthy — and no characterization test pins it, because no test can
observe a partial failure that never happens on the happy path. Called out here because it is a
genuine deviation.

## Bugs preserved (and why)

### 1. Reversal costs at the current price, not the price on the line

The bug. Wrong since the reversal support was added in 2019.

```sql
SET @cost = legacy.fn_PartCost(@PartNumber);          -- today's price
UPDATE legacy.WorkOrderHeader
SET    TotalPartsCost = TotalPartsCost - (@issueqty * @cost);
```

It should subtract `PartsIssue.LineTotal` — the cost actually charged. Issue a part at £142.50,
let purchasing reprice it to £182.50, reverse it, and the work order total ends at **−£80.00**
instead of zero. Every reprice between issue and reversal leaves a permanently wrong total.

Preserved because Finance reconciles against these totals monthly. Silently correcting them would
move historical numbers with no announcement and no audit trail — a worse outage than the bug,
and impossible to explain afterwards. Fixing it is a data-correction project with a communication
plan, not a refactor.

Pinned by `MFS.[test char reversal uses current cost not issue cost]`, which asserts both
procedures are wrong in the same direction and by the same amount.

### 2. Stock goes negative

No floor, no constraint. The **new** module refuses this (decision C1,
`CK_PartStock_NonNegative`); the legacy island still permits it, because the purchasing job
depends on the behaviour and the legacy tables have no such constraint.

Two different answers to the same question, on purpose. Recorded here so nobody later "fixes" the
inconsistency.

### 3. Reversal releases whole issue rows

Reverse 1 of a 4-unit issue and all 4 come back. Arguably wrong; the purchasing job's nightly run
relies on it.

### 4. A missing stock row is created at zero, then driven negative

So the first issue at a new location always produces a negative balance rather than failing.

### 5. Error messages carry no error number

`RAISERROR` with a built string, as before. NFR-O1 wants numbered errors — but the purchasing
job parses the message text, so changing it is a contract change requiring coordination with
another team, not a refactor.

## What I would change if I were allowed to

In priority order, each as its own announced change:

1. **Fix the reversal costing bug.** Subtract `PartsIssue.LineTotal`. Needs a data-correction
   script for affected historical work orders, a list of which ones moved, and Finance sign-off
   before it runs.
2. **Number the errors.** `THROW 50201/50202/50203` with the existing text preserved as the
   message, so number-aware callers can branch and text-parsing callers keep working. Coordinate
   with the purchasing team, then deprecate the text parsing.
3. **Support partial reversal.** Split an issue row when the requested quantity is less than the
   row's. Changes behaviour, so it needs a flag or a new entry point.
4. **Move money off `FLOAT`.** `legacy.PartsIssue.UnitCost`, `LineTotal` and
   `WorkOrderHeader.TotalPartsCost` to `DECIMAL(19,4)`. Mechanically simple, and it will change
   values in the last decimal place on existing rows — which is exactly why it needs announcing.
5. **Retire the island.** Migrate the purchasing reversal path onto
   `stock.usp_PartsConsumption_Reverse` and delete `legacy` entirely. The right answer, and the
   most expensive.
