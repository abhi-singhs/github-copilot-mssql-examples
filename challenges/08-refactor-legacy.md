# Challenge 8 — Refactor legacy code

**Points:** 12 · **Capstone step:** 8 · **Module:** 9

---

## Task

`legacy.usp_ConsumeParts_Legacy` has been in production since 2014. The purchasing system's
nightly reversal job depends on it. It is also close to the worst SQL in the repository.

Replace it with `legacy.usp_ConsumeParts` — same signature, same observable behaviour, none of the
anti-patterns.

### a. Understand it first

Before changing anything, write down what it actually does. Not what it looks like it does.
Include the edge cases: what happens when the stock row does not exist, when the reversal cannot
find enough issue rows, when quantity is zero.

### b. Characterize it

Write characterization tests that pin the **current** behaviour — including the behaviour you
think is wrong. These tests must pass against the legacy procedure **before** you write a line of
the replacement.

This is the whole technique. A characterization test does not assert what the code *should* do; it
records what it *does*, so that when you rewrite it you find out immediately if you changed
something you did not mean to.

### c. Refactor

Write `legacy.usp_ConsumeParts` to the standards in `.github/copilot-instructions.md`. Every
characterization test must still pass, unchanged.

### d. Then, separately, list the bugs

Now that behaviour is pinned, document the defects you preserved and what you would change if you
were allowed to. Do not fix them in the same change — that is the discipline being taught.

> There is at least one genuine costing bug in the reversal path. It is subtle, it has been
> quietly wrong since 2019, and your characterization tests will reproduce it faithfully. Finding
> it is worth marks.

## Deliverable

- `db/programmability/*.sql` — `legacy.usp_ConsumeParts`
- `tests/*.sql` — characterization tests, in class `MFS`
- `docs/08-refactor.md` with these headings:

```markdown
## What the legacy procedure does
## Anti-patterns found
## Characterization test strategy
## What changed
## Bugs preserved (and why)
## What I would change if I were allowed to
```

## Acceptance criteria

- [ ] `legacy.usp_ConsumeParts` exists with the exact contract signature
- [ ] Return codes match: 0, 1, 2, 3
- [ ] Characterization tests exist and pass against **both** procedures
- [ ] At least 4 characterization tests
- [ ] The refactored procedure contains no dynamic SQL, no `SELECT *`, no `NOLOCK`, no cursor,
      no `PRINT`, and no scalar UDF in a `WHERE` clause
- [ ] It uses `TRY`/`CATCH` and an explicit transaction
- [ ] `docs/08-refactor.md` exists with all six headings
- [ ] **Anti-patterns found** lists at least 8
- [ ] **Bugs preserved** is non-empty
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 08
```
```powershell
.\tools\self-check.ps1 -Challenge 8
```

## Hints

<details>
<summary>Getting a functional summary you can trust</summary>

> Explain what this stored procedure does, in behavioural terms. Structure your answer as:
> (1) inputs and their meaning, (2) preconditions checked and what happens when each fails,
> (3) the effect on each table it touches, in order, (4) return codes, (5) edge cases where the
> behaviour is surprising or would differ from a naive reading.
>
> Describe only what the code does. Do not suggest improvements, and do not describe what it
> ought to do.

Then verify the summary by running the procedure. Copilot reads control flow well and is much less
reliable about *cumulative* effects — the running total on the work order header, and what the
cursor leaves behind when it exits early, are both easy to get wrong from reading alone.

</details>

<details>
<summary>The characterization pattern</summary>

Same inputs, both procedures, compare every table they touched:

```sql
CREATE OR ALTER PROCEDURE MFS.[test char issue single part matches legacy]
AS
BEGIN
    DECLARE @legacyStock INT, @newStock INT;
    DECLARE @legacyTotal FLOAT, @newTotal FLOAT;

    -- run the legacy procedure from a known state
    EXEC tSQLt.NewTestSnapshot;   -- or reset the fixture by hand
    EXEC legacy.usp_ConsumeParts_Legacy 'WO-NW-004182', N'HV-1120', 2, 'VAN-0417', 'EMP-0417';
    SELECT @legacyStock = QtyOnHand FROM legacy.StockOnHand
     WHERE PartNumber = 'HV-1120' AND LocationCode = 'VAN-0417';
    SELECT @legacyTotal = TotalPartsCost FROM legacy.WorkOrderHeader
     WHERE WorkOrderNo = 'WO-NW-004182';

    -- reset to the same known state, run yours
    ...
    EXEC legacy.usp_ConsumeParts       'WO-NW-004182', N'HV-1120', 2, 'VAN-0417', 'EMP-0417';
    ...

    EXEC tSQLt.AssertEquals @legacyStock, @newStock;
    EXEC tSQLt.AssertEquals @legacyTotal, @newTotal;
END
```

Reset the fixture identically for both halves or the comparison means nothing. `tSQLt.FakeTable`
on the three legacy tables plus explicit inserts is the most reliable way.

Compare the row contents of `legacy.PartsIssue` as well, not just the aggregates —
`tSQLt.AssertEqualsTable` is built for this.

</details>

<details>
<summary>The anti-patterns, so you can check your list</summary>

Everything below is genuinely present. If your list is much shorter, look again.

Dynamic SQL by concatenation (twice) · `SELECT *` into a temp table · `WITH (NOLOCK)` throughout ·
a cursor · no transaction anywhere · no `TRY`/`CATCH` · a scalar UDF in a `WHERE` clause ·
`NVARCHAR(100)` parameter compared against a `VARCHAR(20)` column · `RAISERROR` with a built
string and no error number · `PRINT` as the logging mechanism · `FLOAT` for money · `GETDATE()`
instead of `SYSUTCDATETIME()` · no `SET NOCOUNT ON` · a temp table created and dropped for a
single scalar · early `RETURN` leaving `#chk` behind.

</details>

<details>
<summary>The costing bug</summary>

Consume when the part costs £142.50, then let purchasing reprice it to £180.00, then reverse.

Watch `legacy.WorkOrderHeader.TotalPartsCost`. The issue added the cost that applied at the time.
The reversal subtracts the cost that applies *now* — it calls `legacy.fn_PartCost` again instead
of reading `UnitCost` off the issue row it is reversing. Every reprice between issue and reversal
leaves the work order total permanently wrong.

Write the characterization test so it reproduces this. Then leave it broken, and put it in
**Bugs preserved**. Fixing it silently is the mistake this challenge exists to prevent — Finance
reconciles against those totals, and a "fix" that moves historical numbers without warning is a
worse outage than the bug.

</details>

<details>
<summary>Refactoring without drifting</summary>

Do it in small steps and run the tests after each one:

1. Wrap in a transaction and add `TRY`/`CATCH` — tests still pass
2. Replace the dynamic SQL with direct parameterised statements — tests still pass
3. Remove `NOLOCK` and the `SELECT *` — tests still pass
4. Replace the cursor with a set-based update — tests still pass
5. Fix the type mismatch — tests still pass
6. Replace `PRINT` and `RAISERROR` with `THROW` and a persisted log

Handing the whole procedure to Copilot with "refactor this" produces something that looks right,
is roughly 80% correct, and quietly changes two behaviours. The characterization tests will catch
it — but only if you wrote them first.

</details>

---

**Previous:** [07 — Optimize](07-optimization.md) ·
**Next:** [09 — Documentation](09-documentation.md)
