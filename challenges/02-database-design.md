# Challenge 2 — Design the database

**Points:** 12 · **Capstone step:** 2 · **Module:** 3

---

## Task

Design and build the schema for the module, based on the decisions you made in Challenge 1.

Two halves to this:

### a. Review what you were given

`starter/db/schema/` contains four tables. They deploy, and the seed data loads, and they are
still wrong in several ways. Find the defects and fix them in **your** scripts under `db/schema/`
— do not edit the starter files, because the grader compares the two.

> There are **five** deliberate defects in the starter schema. Three of them violate a specific
> NFR; you can find those by reading `NON-FUNCTIONALS.md` with the schema open beside it. The
> other two are ordinary design mistakes.

### b. Build the rest

At minimum you need to model: work orders, stocking locations, stock on hand, parts consumption,
stock movements, and audit. Your Challenge 1 decisions determine the details — if you decided
quantity can be fractional, the column type has to reflect that.

Requirements:

- Foreign keys on every relationship, and an index on every FK column (NFR-D4)
- `CHECK` constraints for invariants you can express declaratively (NFR-D5)
- Correct types throughout — `DECIMAL(19,4)` for money, `datetime2(3)` UTC for time (NFR-D1, D2)
- Indexes to support the access paths in FR-21 to FR-24
- Everything schema-qualified, everything documented with an extended property
- Idempotent and re-runnable (NFR-M7)

### c. Draw it

A Mermaid ER diagram in `docs/02-erd.md`. It must match what actually deploys — a diagram that
disagrees with the schema is worse than no diagram.

## Deliverable

- `db/schema/*.sql` — numbered so deployment order is explicit (`100-`, `110-`, …)
- `docs/02-erd.md` — Mermaid `erDiagram`, plus a short note on each significant design decision
- `docs/02-starter-defects.md` — the defects you found in the starter schema, what is wrong with
  each, and how you fixed it

## Acceptance criteria

- [ ] `db/schema/` deploys clean into an empty database
- [ ] Deploying a **second** time also succeeds (idempotency)
- [ ] At least 8 tables exist across your schemas
- [ ] Every foreign key column is covered by an index
- [ ] At least 4 `CHECK` constraints exist
- [ ] No `FLOAT`, `REAL`, or `MONEY` column anywhere in your schema
- [ ] No `datetime` column — `datetime2` only
- [ ] Every table has an `MS_Description` extended property
- [ ] `docs/02-erd.md` contains a Mermaid `erDiagram` block
- [ ] `docs/02-starter-defects.md` identifies at least 4 of the 5 planted defects
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
docker compose -f starter/db/docker-compose.yml up -d
./starter/db/deploy.sh --reset
./starter/db/deploy.sh            # second pass must also succeed
./tools/self-check.sh 02
```
```powershell
docker compose -f starter/db/docker-compose.yml up -d
.\starter\db\deploy.ps1 -Reset
.\starter\db\deploy.ps1           # second pass must also succeed
.\tools\self-check.ps1 -Challenge 2
```

## Hints

<details>
<summary>Getting a first draft out of Copilot</summary>

Give it the analysis you already wrote rather than the raw requirement. It has far less room to
invent things when it is working from your decisions:

> Using the attached `docs/01-analysis.md` as the specification, generate SQL Server 2022 DDL for
> the tables listed under "Entities".
>
> Follow the standards in `.github/copilot-instructions.md` exactly — in particular the type
> rules, the naming conventions, and the requirement that every foreign key column is indexed.
>
> For each table emit, in this order: the CREATE TABLE wrapped in an existence guard, its
> constraints, its indexes, and its extended property. One file per table, named `1NN-<schema>-<Table>.sql`.
>
> Do not use FLOAT, MONEY, or datetime anywhere. Do not invent columns that are not in the
> analysis — if something is missing, list it at the end as a question instead of adding it.

That last paragraph is the one that saves you time. Without it you will get a `ModifiedBy` column
on every table and a `Notes NVARCHAR(MAX)` you did not ask for.

</details>

<details>
<summary>Finding the starter defects</summary>

Ask a targeted question rather than "review this schema", which produces generic advice:

> Compare the attached starter schema files against the attached NON-FUNCTIONALS.md. List every
> column or missing object that violates a specific NFR. Cite the NFR ID for each. Ignore
> stylistic issues.

Then check the answer yourself with a query. Copilot is good at spotting the type violations and
consistently misses at least one of the structural ones.

```sql
-- FK columns with no supporting index
SELECT  OBJECT_SCHEMA_NAME(fk.parent_object_id) AS SchemaName
      , OBJECT_NAME(fk.parent_object_id)        AS TableName
      , c.name                                  AS ColumnName
FROM sys.foreign_keys AS fk
JOIN sys.foreign_key_columns AS fkc ON fkc.constraint_object_id = fk.object_id
JOIN sys.columns AS c ON c.object_id = fkc.parent_object_id
                     AND c.column_id = fkc.parent_column_id
WHERE NOT EXISTS (
    SELECT 1
    FROM sys.index_columns AS ic
    WHERE ic.object_id = fkc.parent_object_id
      AND ic.column_id = fkc.parent_column_id
      AND ic.key_ordinal = 1
);
```

</details>

<details>
<summary>The decisions that carry the most weight</summary>

- **Quantity type.** FR-16 says whole units. The seed data has cable in metres and refrigerant in
  kilograms. Stock Control says a third of the catalogue is fractional. Whatever you choose, the
  consumption table, the stock table, and the movement table all have to agree.
- **Cost snapshot.** If you followed Finance, `UnitCost` has to live on the consumption line, not
  just on the part. That is a column, and it changes what your view has to join to.
- **Movements versus balances.** Stock Control asked for variance investigation. A single
  `QtyOnHand` column cannot answer "what touched this location in March". A movement ledger can,
  and then `QtyOnHand` becomes a derived or maintained aggregate — which is a real trade-off
  worth writing down.
- **Negative stock.** Ops and Finance disagree. Whichever you pick, express it as a `CHECK`
  constraint or explain in the ERD notes why you could not.

</details>

---

**Previous:** [01 — Analyze the requirement](01-requirement-analysis.md) ·
**Next:** [03 — Develop SQL objects](03-sql-development.md)
