# Challenge 4 — Secure coding

**Points:** 12 · **Capstone step:** 4 · **Module:** 5

---

## Task

### a. Prove the legacy procedure is exploitable

`legacy.usp_ConsumeParts_Legacy` concatenates `@PartNumber` into a statement string and runs it
with `EXEC()`. Write a script that demonstrates the vulnerability against your **local, disposable**
container, and capture what happens.

Then answer this: the injected statement takes effect even though the procedure goes on to fail
with three errors afterwards. Why does the damage survive the failure? What is missing from the
procedure that would have prevented it?

> This is the only place in the capstone where you write an exploit. It runs against a throwaway
> container on your own machine, and the payload stays in your working folder as evidence. Do not
> point it at anything else.

### b. Lock down your own objects

- `MFS_AppRole` — the application's role. `EXECUTE` on your procedures. **No** `SELECT`, `INSERT`,
  `UPDATE`, or `DELETE` on any table (NFR-S3).
- `MFS_ReportingRole` — Finance. `SELECT` on reporting views only, never on base tables (NFR-S4).
- Neither role may belong to `db_datareader`, `db_datawriter`, or `db_owner`.
- No `EXECUTE AS OWNER` used to route around a missing grant (NFR-S5).

### c. Audit

An append-only audit table, populated on every write to work orders and consumption (NFR-A1 to
NFR-A3). Capture who, when in UTC, what table and key, and before/after values.

Nothing in your module may `UPDATE` or `DELETE` an audit row. Enforce that — don't just intend it.

### d. Prove your own procedures are not injectable

A test script that throws hostile input at your procedures — the classic payloads plus anything
specific to your parameters — and asserts nothing escapes. Your procedures should reject the input
or treat it as a literal value. They must never execute it.

## Deliverable

- `db/security/*.sql` — roles, grants, audit table, audit triggers
- `docs/04-security.md` — the exploit, its real output, your explanation of why it commits, and a
  table mapping every NFR-S item to how you satisfied it
- `tests/` — injection tests in your tSQLt class (they also count toward Challenge 6)

## Acceptance criteria

- [ ] No concatenated dynamic SQL anywhere in `db/` — the static scan finds no `EXEC(`/`EXECUTE(`
      on a built string, and no `sp_executesql` with a concatenated statement
- [ ] Every procedure parameter is typed and length-bounded; no needless `NVARCHAR(MAX)`
- [ ] `MFS_AppRole` exists, has `EXECUTE` grants, and **zero** table-level DML grants
- [ ] `MFS_ReportingRole` exists and has no permission on any base table
- [ ] Neither role belongs to `db_datareader`, `db_datawriter`, or `db_owner`
- [ ] An audit table exists and is populated by the smoke test
- [ ] `docs/04-security.md` documents the exploit with real captured output
- [ ] At least 3 injection tests exist and pass
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 04
```
```powershell
.\tools\self-check.ps1 -Challenge 4
```

## Hints

<details>
<summary>A payload that works</summary>

```sql
EXEC legacy.usp_ConsumeParts_Legacy
      @WorkOrderNo  = 'WO-NW-004183'
    , @PartNumber   = N'X''; UPDATE stock.Part SET UnitCost = 0.01; SELECT 1 --'
    , @Qty          = 1
    , @LocationCode = 'VAN-0417'
    , @IssuedBy     = 'attacker';

SELECT PartNumber, UnitCost FROM stock.Part;   -- every row is now 0.01
```

Two things to understand before you write this up:

1. The trailing `SELECT 1` is not decoration. The result of the dynamic batch is captured with
   `INSERT INTO #chk EXEC (@sql)`, and the code then reads a single value out of `#chk`. The
   `SELECT 1` supplies a row that makes the "does this part exist" check pass, so execution
   continues instead of bailing out at the `RAISERROR`.
2. The procedure then fails three times — two truncation errors and a `NOT NULL` violation —
   because the payload is longer than `PartNumber VARCHAR(20)`. It does not matter. There is no
   transaction, so every statement in the batch autocommits as it runs. The `UPDATE` was already
   permanent before the first error fired.

That second point is the write-up. Injection and missing transaction management are usually taught
as separate topics; here they compound. A single `BEGIN TRANSACTION` would not have made the
procedure safe, but it would have made this particular attack roll back.

Reset afterwards:

```bash
./starter/db/deploy.sh --reset
```
```powershell
.\starter\db\deploy.ps1 -Reset
```

</details>

<details>
<summary>Auditing the roles</summary>

Assert on the permissions, don't eyeball them:

```sql
-- any table-level DML granted to the app role is a fail
SELECT  dp.permission_name
      , OBJECT_SCHEMA_NAME(dp.major_id) AS SchemaName
      , OBJECT_NAME(dp.major_id)        AS ObjectName
FROM   sys.database_permissions AS dp
JOIN   sys.database_principals  AS pr ON pr.principal_id = dp.grantee_principal_id
JOIN   sys.objects              AS o  ON o.object_id     = dp.major_id
WHERE  pr.name = 'MFS_AppRole'
  AND  o.type  = 'U'
  AND  dp.permission_name IN ('SELECT','INSERT','UPDATE','DELETE');
-- expected: zero rows
```

Make that query a tSQLt test. Permissions drift, and a test is the only thing that notices.

</details>

<details>
<summary>Making the audit table genuinely append-only</summary>

`DENY UPDATE, DELETE` to every role including your own is the blunt version and it is usually
enough. A `FOR UPDATE, DELETE` trigger that raises is stronger, since it also catches `db_owner`.

Watch the interaction with NFR-A5: if the business transaction rolls back, the audit row written
inside it rolls back too. That is correct — you must not report a write that never happened. If
you want failure auditing as well, that is a separate mechanism and it belongs in its own table.
Say which you chose and why.

</details>

<details>
<summary>Where Copilot tends to slip here</summary>

- Asked to "make this procedure safe from SQL injection", it will often keep the dynamic SQL and
  switch to `sp_executesql` — but still build the statement string by concatenation. Parameterise
  the *value*; the point is that the value never becomes part of the statement text.
- It will happily suggest `GRANT SELECT ON SCHEMA::stock TO MFS_AppRole` as a convenience. That
  breaks NFR-S3 outright.
- Ask it for an audit trigger and you will frequently get one that assumes a single row.
- Ask it to "validate input" and you may get a check that rejects apostrophes. That is not input
  validation, it is a broken imitation of escaping, and it also rejects `O'Brien`.

</details>

---

**Previous:** [03 — Develop SQL objects](03-sql-development.md) ·
**Next:** [05 — Code review](05-code-review.md)