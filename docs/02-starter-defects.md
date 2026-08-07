# 02 — Defects in the Starter Schema

Five defects were found in `starter/db/schema/`. All five are fixed in
`db/schema/110-starter-fixes.sql`, without editing the starter files.

The starter deploys cleanly and the seed data loads. Neither of those facts says anything about
whether it is correct.

---

## D1 — `stock.Part.UnitCost` is `FLOAT`

**Violates:** NFR-D2 — *"All monetary values are `DECIMAL(19,4)`. Floating-point types are not
permitted for money or quantity."*

`FLOAT` is binary floating point and cannot represent most decimal fractions exactly. This is not
theoretical; it is visible in the shipped seed data. `CB-2200` costs 2.40, and three metres of it
produces:

```
LineTotal
7.1999999999999993
```

At 1.1M consumption lines a year, rounding drift accumulates into the figure Finance reconciles
against — and the £310,000 unexplained variance in FY25 is the reason this project exists.

**Fix:** `ALTER COLUMN UnitCost DECIMAL(19,4) NOT NULL`, plus
`CK_Part_UnitCost_NonNegative`, which the starter also lacked.

## D2 — `ops.Technician.Email` is `NVARCHAR(50)`

**Violates:** nothing explicitly, which is why it is easy to miss. It is an ordinary sizing
mistake.

RFC 5321 permits a 254-character address. 50 is not enough for a real corporate address —
`marek.sowinski@meridianfieldservices.example.com` is 48 and would fit with two characters to
spare. Silent truncation on insert is the failure mode, and `NVARCHAR` truncation errors are
raised only in some contexts.

**Fix:** `ALTER COLUMN Email NVARCHAR(256) NULL`.

## D3 — no index on `ops.Technician.RegionId`

**Violates:** NFR-D4 — *"Every foreign key column is indexed."*

`FK_Technician_Region` exists, the supporting index does not. Two consequences:

- Every lookup of technicians by region scans the table
- Any delete or update of a `ref.Region` row must scan `ops.Technician` to check the constraint,
  taking locks on the whole table while it does

Found with the catalogue query rather than by eye:

```sql
SELECT OBJECT_NAME(fk.parent_object_id), c.name
FROM sys.foreign_keys AS fk
JOIN sys.foreign_key_columns AS fkc ON fkc.constraint_object_id = fk.object_id
JOIN sys.columns AS c ON c.object_id = fkc.parent_object_id AND c.column_id = fkc.parent_column_id
WHERE NOT EXISTS (
    SELECT 1 FROM sys.index_columns AS ic
    WHERE ic.object_id = fkc.parent_object_id
      AND ic.column_id = fkc.parent_column_id AND ic.key_ordinal = 1);
```

**Fix:** `CREATE NONCLUSTERED INDEX IX_Technician_RegionId ON ops.Technician (RegionId)
INCLUDE (EmployeeCode, IsActive)`.

## D4 — `ops.Technician.RegionId` is nullable

**Violates:** FR-19 by making it unenforceable.

*"A technician may only consume parts from their own van, or from a warehouse in their own
region."* A technician with no region cannot be evaluated against that rule. The comparison
`@LocRegionId = @TechRegionId` yields `NULL`, and `NULL` is not `TRUE`, so the check silently
passes for everyone — which is the same class of bug as instance 2 in `docs/10-validation.md`.

**Fix:** `ALTER COLUMN RegionId INT NOT NULL`, applied before the index is created so the column
change does not rebuild it.

## D5 — `CreatedAt` columns are `datetime`

**Violates:** NFR-D1 — *"All timestamps are stored as `datetime2(3)` in UTC, written with
`SYSUTCDATETIME()`."*

Three separate problems in one column type:

1. `datetime` has ~3.33 ms accuracy and rounds to increments of .000, .003, .007
2. The defaults are `GETDATE()`, which is **server local time**, not UTC
3. Range starts at 1753, which is irrelevant here but signals the type is a legacy artefact

Workshop 4 is specific: *"A job that finishes at 23:40 on the 31st in one region is the 1st in
another. I need a UTC timestamp."*

Affects `ref.Region`, `ops.Technician`, and `stock.Part`.

**Fix:** a catalogue-driven `ALTER` that drops each default constraint, changes the column to
`datetime2(3)`, and recreates the default as `SYSUTCDATETIME()`.

---

## Not a defect

Worth recording, because both look wrong at first glance and are not.

**`stock.Part.PartNumber` is `VARCHAR(20)`, not `NVARCHAR`.** Part numbers are ASCII by
definition (FR-13: *"alphanumeric, up to 20 characters"*), so `VARCHAR` is correct and halves the
storage. The database collation is `SQL_Latin1_General_CP1_CI_AS`, so the case-insensitivity FR-13
requires already holds.

It *does* interact badly with the legacy procedure, which declares `@PartNumber NVARCHAR(100)` and
compares it directly to this column — that forces an implicit conversion of the *column* and makes
the index unusable. But the defect is in the parameter, not the column. See
`docs/07-optimization.md`.

**`ref.WorkOrderStatus.WorkOrderStatusId` is `TINYINT` with no `IDENTITY`.** Deliberate: the codes
are referenced by external systems and are stated to be immutable, so they are assigned, not
generated.

---

## A sixth defect, in the deployment rather than the schema

The starter originally guarded each table with:

```sql
IF OBJECT_ID(N'ref.Region', N'U') IS NOT NULL
    RETURN;
GO

CREATE TABLE ref.Region ( ... );
```

`RETURN` exits the current **batch**, and `GO` starts a new one — so the `CREATE TABLE` ran
regardless and the second deploy failed with *"There is already an object named 'Region'"*,
breaking NFR-M7.

This was found by deploying twice rather than by reading, and was fixed in the template before
release. It is recorded here because it is the most instructive of the six: it is invisible on a
clean database, and the only thing that catches it is running the deployment the way CI does.
