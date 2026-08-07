# 04 — Secure Coding

---

## a. The legacy procedure is exploitable

`legacy.usp_ConsumeParts_Legacy` builds its part-existence check by concatenation and runs it with
`EXEC()`:

```sql
SET @sql = 'SELECT COUNT(*) FROM stock.Part WITH (NOLOCK) WHERE PartNumber = '''
         + CAST(@PartNumber AS VARCHAR(100)) + '''';
INSERT INTO #chk EXEC (@sql);
```

### The payload

```sql
EXEC legacy.usp_ConsumeParts_Legacy
      @WorkOrderNo  = 'WO-NW-004183'
    , @PartNumber   = N'X''; UPDATE stock.Part SET UnitCost = 0.01; SELECT 1 --'
    , @Qty          = 1
    , @LocationCode = 'VAN-0417'
    , @IssuedBy     = 'attacker';
```

### Captured output

```
BEFORE cost=142.5
Msg 2628, Level 16, State 1, Procedure legacy.usp_ConsumeParts_Legacy, Line 81
Msg 2628, Level 16, State 1, Procedure legacy.usp_ConsumeParts_Legacy, Line 91
Msg 515,  Level 16, State 2, Procedure legacy.usp_ConsumeParts_Legacy, Line 96
AFTER  cost=0.01
NUKED rows=15
```

Every part in the catalogue repriced to £0.01. The entire costing basis of the module destroyed by
one parameter.

### Why the `SELECT 1` matters

The result of the dynamic batch is captured with `INSERT INTO #chk EXEC (@sql)`, and the procedure
then reads a single value out of `#chk` to decide whether the part exists. The injected batch
produces two result sets — `COUNT(*)` returning 0, then `SELECT 1` — and both are inserted. The
code reads the last value, gets 1, concludes the part exists, and carries on past the `RAISERROR`
that should have stopped it.

Without the `SELECT 1` the `UPDATE` still runs. The `SELECT 1` just keeps the procedure quiet
about it.

### Why the damage survives three errors

This is the part worth understanding.

The procedure goes on to fail three times: two `String or binary data would be truncated` errors,
because the payload is longer than `PartNumber VARCHAR(20)`, and a `NOT NULL` violation on
`TotalPartsCost`. It reports failure to the caller.

**The `UPDATE` is already permanent.** There is no transaction anywhere in the procedure, so every
statement autocommits as it executes. By the time the first error fires, the injected `UPDATE` has
committed and nothing will roll it back.

Injection and missing transaction management are usually taught as separate topics. Here they
compound: the vulnerability provides the write, and the absence of a transaction guarantees it
sticks even when the attack looks like it failed.

A `BEGIN TRANSACTION` would not have made the procedure safe — an attacker who can inject can also
inject a `COMMIT` — but it would have rolled back *this* attack, and it would have meant the
failure the caller saw was the truth.

### Fixed

`legacy.usp_ConsumeParts` binds the parameter instead of concatenating it:

```sql
IF NOT EXISTS (SELECT 1 FROM stock.Part WHERE PartNumber = @Part)
```

The payload is now just a part number that does not exist. Return code 2.
Proven by `MFS.[test injection payload is treated as data not code]`.

### Reset

```bash
./starter/db/deploy.sh --reset
```

---

## b. Least privilege

`db/security/300-roles.sql`.

| Role | Has | Does not have |
| --- | --- | --- |
| `MFS_AppRole` | `EXECUTE` on each procedure and scalar function, `SELECT` on the inline TVFs | Any `SELECT`/`INSERT`/`UPDATE`/`DELETE` on any table |
| `MFS_ReportingRole` | `SELECT` on the four `rpt` views | Any permission on any base table |

Ownership chaining does the work. The procedures and the tables share an owner (`dbo`), so
`EXECUTE` on the procedure is sufficient for it to touch the tables, while the caller cannot touch
them directly. No `EXECUTE AS OWNER` anywhere (NFR-S5).

Grants are issued **per object** rather than `GRANT EXECUTE ON SCHEMA::stock`, so a newly created
object is not automatically exposed.

> `GRANT EXECUTE` is invalid on an inline table-valued function — those are queried, not executed,
> and take `SELECT`. Found by deploying, not by reading.

The grant loop is the one place in `db/` that uses `sp_executesql`. Object names cannot be
parameterised, so it uses `QUOTENAME()` and takes no user input at all. Called out here because it
is the exception to NFR-S1 and should be scrutinised rather than waved through.

## c. Audit

`audit.ChangeLog`, populated by `ops.trg_WorkOrder_Audit` and
`stock.trg_PartsConsumption_Audit`.

| NFR | How |
| --- | --- |
| A1 | Both triggers fire on `INSERT`, `UPDATE`, `DELETE` |
| A2 | Database principal, application user, UTC timestamp, table, key, column, before and after |
| A3 | `DENY UPDATE, DELETE` to the roles, plus `audit.trg_ChangeLog_AppendOnly` which rolls back and raises 50090 — that catches `db_owner`, which a role-level `DENY` does not |
| A4 | No FK to `ops.WorkOrder`, so the 18-month purge cannot cascade in. Proven by `MFS.[test the audit trail survives a work order purge]`. |
| A5 | Audit rows are written inside the business transaction, so a rolled-back change leaves no audit trace — correct, because the trail must not report writes that never happened |

**Identifying the actual user.** The database principal is `MFS_AppRole` for every row, which tells
you nothing. `audit.usp_SetApplicationUser` puts the end user into `SESSION_CONTEXT` and both
triggers read it. Without that, every row in a pooled-connection application is attributed to the
service account.

Both triggers are set-based against `inserted`/`deleted` and handle multi-row DML. `UPDATE` writes
one row per changed column, using `EXISTS (SELECT old EXCEPT SELECT new)` for NULL-safe comparison
— `old <> new` is `NULL` when either side is `NULL`, and silently records nothing.

## d. Injection tests

Seven security tests in `tests/230-tests-security.sql`:

| Test | Asserts |
| --- | --- |
| `injection payload is treated as data not code` | The working exploit does nothing against the refactored procedure |
| `injection payload in the location code does not execute` | A payload in `@RecordedBy` deletes no rows |
| `app role has no table level DML permission` | Zero table grants to `MFS_AppRole` |
| `reporting role cannot read base tables` | Zero base-table grants, and at least one view grant |
| `roles are not in fixed database roles` | Not in `db_datareader`/`db_datawriter`/`db_owner` |
| `audit log rejects an update` | The guard trigger is enabled for `UPDATE` and `DELETE`, and the `DENY`s exist |
| `no persisted object uses dynamic SQL on a parameter` | No module in `ops`/`stock`/`audit`/`rpt` executes a constructed string |

The last one is a `sys.sql_modules` scan, so it covers objects nobody thought to test — including
any added later.

> **A limitation worth stating.** `audit log rejects an update` asserts the protection
> *structurally* rather than by attempting the `UPDATE`. The trigger has to `ROLLBACK` to stop the
> write, and a trigger's `ROLLBACK` unwinds the outermost transaction — which is the one tSQLt is
> using to isolate the test. Running the update would destroy the harness rather than fail the
> test. The destructive path was verified manually. Knowing what your test harness cannot express
> is part of testing.

## NFR-S coverage

| NFR | Status | Evidence |
| --- | --- | --- |
| S1 no concatenated dynamic SQL | Met | Scorecard static scan; `MFS.[test security no persisted object uses dynamic SQL on a parameter]` |
| S2 typed, bounded parameters | Met | No `NVARCHAR(MAX)` parameter anywhere; `@SerialNumber VARCHAR(50)`, `@RecordedBy NVARCHAR(128)` |
| S3 `EXECUTE` only for the app | Met | `MFS.[test security app role has no table level DML permission]` |
| S4 read-only role on views only | Met | `MFS.[test security reporting role cannot read base tables]` |
| S5 no `EXECUTE AS OWNER` | Met | Absent from `db/`; ownership chaining used instead |
| S6 errors leak nothing | Met | 50115 names the part and location by **id**, never a schema name or row data |
| S7 validate in the database | Met | All eleven validations are in `usp_PartsConsumption_Record`, not the caller |
