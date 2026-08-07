# Copilot Instructions — Meridian Field Services capstone

These are the engineering standards for this repository. **Your submission is graded against
them** (see `rubric/SCORING.md`), and several are checked mechanically by `tools/scorecard.py`.

They are also loaded automatically into GitHub Copilot's context. That means Copilot will usually
follow them — but *usually* is not *always*. Verify the output. That is the whole point of
Module 10.

---

## Project context

SQL Server 2022. Database `MeridianFS`. A work order and parts consumption module for a field
services contractor. Read `brief/v1/` before writing anything.

Schemas:

| Schema | Contents |
| --- | --- |
| `ref` | Slow-changing reference and lookup data |
| `ops` | Operational entities — technicians, work orders |
| `stock` | Parts, stocking locations, stock levels, consumption |
| `legacy` | The frozen legacy island. Do not modify what shipped here. |

Add further schemas if your design needs them (`audit` and `rpt` are the obvious candidates).

---

## T-SQL standards

### Naming

- `PascalCase` for tables, columns, views, and functions
- Tables are **singular**: `WorkOrder`, not `WorkOrders`
- Procedures: `usp_<Entity>_<Action>` — `usp_WorkOrder_Create`, `usp_PartsConsumption_Record`
- Scalar/table functions: `ufn_<Thing>` — `ufn_WorkOrderPartsCost`
- Views: `vw_<Thing>` — `vw_WorkOrderPartsConsumed`
- Constraints: `PK_`, `FK_<Child>_<Parent>`, `UQ_`, `CK_`, `DF_`
- Indexes: `IX_<Table>_<Columns>`, `UX_` when unique
- **Always schema-qualify.** `stock.Part`, never bare `Part`.

### Data types

| Use | Not |
| --- | --- |
| `DECIMAL(19,4)` for money | `FLOAT`, `REAL`, `MONEY` |
| `DECIMAL(18,3)` for quantity | `INT`, if the unit of measure permits fractions |
| `datetime2(3)` in UTC via `SYSUTCDATETIME()` | `datetime`, `GETDATE()`, local time |
| `NVARCHAR(n)` for user-facing text | `NVARCHAR(MAX)` where a bound is known |
| `VARCHAR(n)` for codes that are ASCII by definition | mixing `VARCHAR` and `NVARCHAR` across a join |

Match parameter types to the column types they compare against. A mismatch causes an implicit
conversion and kills index usage — there is a live example of this in the legacy procedure.

### Procedure skeleton

Every procedure that writes should look broadly like this:

```sql
CREATE OR ALTER PROCEDURE stock.usp_PartsConsumption_Record
      @WorkOrderId   INT
    , @PartId        INT
    , @LocationId    INT
    , @Quantity      DECIMAL(18,3)
    , @RecordedBy    NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- validate, then act

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
```

Rules:

- `SET NOCOUNT ON;` first line, always
- `SET XACT_ABORT ON;` whenever a transaction is opened
- `TRY`/`CATCH` around every write, with a deterministic rollback
- Guard the rollback with `XACT_STATE()` — a blind `ROLLBACK` in `CATCH` throws if there is no
  open transaction
- `THROW` to re-raise, not `RAISERROR` with a rebuilt message — `THROW` preserves the original
  error number, severity, and line
- Raise your own errors with numbers ≥ 50000 and enough context to identify the work order, part,
  and location
- `CREATE OR ALTER` so scripts are re-runnable (NFR-M7)

### Forbidden

- **Dynamic SQL built by string concatenation.** If you genuinely need dynamic SQL, use
  `sp_executesql` with typed parameters, and `QUOTENAME()` for identifiers. Never concatenate a
  parameter into a statement string.
- `SELECT *` in any persisted object
- `WITH (NOLOCK)` and `SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED`
- `PRINT` for diagnostics — persist it or raise it
- Cursors and `WHILE` loops where a set-based statement will do
- Scalar user-defined functions in `WHERE`, `JOIN`, or `SELECT` over large row counts — inline
  table-valued functions instead
- `EXECUTE AS OWNER` used to work around a missing grant
- Physical `DELETE` of anything referenced by history — use a status flag

### Data integrity

- Enforce referential integrity with foreign keys, not application code
- **Index every foreign key column** (NFR-D4)
- Express business invariants as `CHECK` constraints wherever they can be — a constraint you
  cannot bypass beats a validation you can forget to call
- Make consumption atomic and correct under concurrency. Read-then-write without appropriate
  locking loses updates; `UPDATE ... SET Qty = Qty - @n WHERE ... AND Qty >= @n` and checking
  `@@ROWCOUNT` is one way, `UPDLOCK, HOLDLOCK` is another. Choose deliberately and say why.

### Security

- Assume the caller is hostile. Validate in the database, not only in the caller.
- The application role gets `EXECUTE` on procedures. It gets no table DML. Ever.
- Finance gets `SELECT` on reporting views only, never on base tables.
- Error messages returned to callers must not leak schema names, object names, or row data.

### Auditing

- Every insert, update, and delete on work orders and consumption is audited
- An audit row records who (database principal *and* application user), when (UTC), what (table
  and key), and before/after values
- Audit rows are append-only — nothing in this module updates or deletes them

### Documentation

- Every table, view, procedure, and function carries an `MS_Description` extended property
- Guard `sp_addextendedproperty` with an existence check so redeployment does not fail
- A header comment on each procedure: what it does, its parameters, what it raises

---

## Repository conventions

### Where things go

```
db/schema/            your tables, constraints, indexes  (numbered: 100-, 110-, ...)
db/programmability/   procedures, functions, views, triggers
db/security/          roles, grants
db/data/              your own generate-volume.sql
tests/                tSQLt test classes
docs/                 every written deliverable
```

Scripts deploy in filename order within each directory. Number them so the order is explicit.

### Deliverables

Each challenge names the exact path its deliverable must be written to. The scorecard looks for
those paths. A brilliant answer in the wrong file scores zero.

### The prompt log — non-negotiable

`docs/prompt-log.md` records the prompts you actually used, for every challenge. It is the real
learning artifact and the thing that gets reviewed. If it is missing or empty, your total score
is capped regardless of how good the code is.

Log the prompts that failed as well as the ones that worked. The failures are more interesting.

### Validating AI output

You are expected to treat everything Copilot produces as a draft from a fast, confident, and
occasionally wrong colleague. In particular, check:

- Did it invent a column, table, or function that does not exist?
- Did it silently resolve a requirement conflict instead of surfacing it?
- Did it use `FLOAT` for money because the starter schema did?
- Did it copy an anti-pattern from the legacy procedure because that was the nearest example?
- Does the code it wrote actually run, on this data, and produce the right answer?

Record what it got wrong in `docs/10-validation.md`. That section is worth marks, and "nothing"
is not a credible answer.
