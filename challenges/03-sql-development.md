# Challenge 3 — Develop SQL objects

**Points:** 12 · **Capstone step:** 3 · **Module:** 4

---

## Task

Build the programmable interface to your schema. The application never touches a table directly —
everything goes through these objects (NFR-S3).

You need at least:

| Kind | Minimum | Suggestions |
| --- | --- | --- |
| Stored procedures | 4 | create a work order, assign a technician, record parts consumption, reverse a consumption line, complete a work order |
| Function | 1 | work order parts cost, stock availability, work order number generator |
| View | 1 | `rpt.vw_WorkOrderPartsConsumed` — **required by the contract** |
| Trigger | 1 | audit trail on work orders or consumption |

**`rpt.vw_WorkOrderPartsConsumed` is required** and its column names are fixed. See
[`CONTRACT.md`](CONTRACT.md).

The consumption procedure is the interesting one, and the rest of the capstone leans on it. It has
to:

- Validate the work order exists and is in a state that accepts parts
- Validate the part exists and is not discontinued (BR-02)
- Apply whatever you decided about negative stock
- Apply whatever you decided about cost snapshotting
- Decrement stock and write the consumption line **atomically** (BR-05)
- Be correct when two technicians consume the last unit at the same moment (NFR-D6)
- Update the work order total
- Leave an audit trail

## Deliverable

`db/programmability/*.sql` — numbered, one object per file, `CREATE OR ALTER`.

## Acceptance criteria

- [ ] At least 4 stored procedures, 1 function, 1 view, 1 trigger exist in your schemas
- [ ] All compile and deploy clean, twice
- [ ] `rpt.vw_WorkOrderPartsConsumed` exists with the contract columns
- [ ] Every procedure starts `SET NOCOUNT ON;`
- [ ] Every writing procedure uses `TRY`/`CATCH` and `SET XACT_ABORT ON;`
- [ ] No `SELECT *` in any object
- [ ] No `WITH (NOLOCK)` in any object
- [ ] No `PRINT` in any object
- [ ] Smoke test passes: create a work order, consume a part, and the view returns the line
- [ ] Every object has an `MS_Description` extended property
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./starter/db/deploy.sh
./tools/self-check.sh 03
```
```powershell
.\starter\db\deploy.ps1
.\tools\self-check.ps1 -Challenge 3
```

## Hints

<details>
<summary>Concurrency — the bit that is actually hard</summary>

This is the part Copilot gets wrong most reliably. Ask it for a "safe" stock decrement and you
will usually get:

```sql
SELECT @Available = QtyOnHand FROM stock.PartStock WHERE ...;
IF @Available >= @Quantity
BEGIN
    UPDATE stock.PartStock SET QtyOnHand = QtyOnHand - @Quantity WHERE ...;
END
```

which looks fine, is inside a transaction, and still lets two sessions both pass the `IF` and
both decrement. Under `READ COMMITTED` the shared lock from the `SELECT` is released immediately.

Two ways to fix it:

```sql
-- 1. conditional update - the check and the write are one atomic statement
UPDATE stock.PartStock
SET    QtyOnHand = QtyOnHand - @Quantity
WHERE  PartId = @PartId AND LocationId = @LocationId
  AND  QtyOnHand >= @Quantity;

IF @@ROWCOUNT = 0
    THROW 50010, 'Insufficient stock at the specified location.', 1;
```

```sql
-- 2. take the lock up front and hold it to the end of the transaction
SELECT @Available = QtyOnHand
FROM   stock.PartStock WITH (UPDLOCK, HOLDLOCK)
WHERE  PartId = @PartId AND LocationId = @LocationId;
```

Both are defensible. Pick one, and be able to explain in Challenge 5 why you picked it. If you
decided stock *may* go negative, you still have the lost-update problem — the balance still has to
be right, it is just allowed to be below zero.

You will prove this works in Challenge 6.

</details>

<details>
<summary>Prompting for a procedure that follows the standards</summary>

> Write `stock.usp_PartsConsumption_Record` for SQL Server 2022.
>
> Schema: [paste the CREATE TABLE for your consumption, stock, and work order tables]
>
> Behaviour: [the bullet list from this challenge]
>
> Follow `.github/copilot-instructions.md`. Specifically: SET NOCOUNT ON and SET XACT_ABORT ON,
> a TRY/CATCH with XACT_STATE()-guarded rollback and THROW, error numbers at or above 50000 that
> name the work order and part, no dynamic SQL, no SELECT *, and DECIMAL(19,4) for money.
>
> The stock decrement must be safe when two sessions run this procedure concurrently for the same
> part and location. Explain in a comment which mechanism you used and why.

Then read what comes back with the concurrency question specifically in mind. The rest of it will
usually be fine; that one line often is not.

</details>

<details>
<summary>The audit trigger</summary>

A trigger is required, and an audit trigger is the natural choice. Watch for:

- It must handle multi-row DML. A trigger written as though `inserted` has one row is a bug that
  the tests in Challenge 6 should catch.
- `UPDATE` fires with rows in both `inserted` and `deleted` — join them on the key to get
  before/after.
- It must not swallow errors.
- Recording *who* means both `ORIGINAL_LOGIN()`/`SUSER_SNAME()` and the application user passed
  in by the caller. The database principal alone is `MFS_AppRole` for every row, which tells you
  nothing.

</details>

---

**Previous:** [02 — Design the database](02-database-design.md) ·
**Next:** [04 — Secure coding](04-secure-coding.md)
