# Challenge 9 — Documentation

**Points:** 8 · **Capstone step:** 9 · **Module:** 10

---

## Task

Document the module so that someone who has never seen it can work on it.

### a. Data dictionary

`docs/DATA-DICTIONARY.md`, covering **every** table you created. For each: purpose, and then every
column with its type, nullability, default, and meaning. Note foreign keys and what they point at.

Coverage is checked mechanically. Every table in your schemas must appear.

### b. Extended properties

Every table, view, procedure, and function carries an `MS_Description` extended property
(NFR-M6). Guard `sp_addextendedproperty` with an existence check so a redeploy does not fail.

The point of extended properties over a markdown file is that they live with the object and are
queryable — which is also how the scorecard checks them, and how you can generate half your data
dictionary rather than typing it.

### c. Object documentation

A header comment on every procedure and function: what it does, its parameters, what it returns,
what it raises, and any non-obvious behaviour.

### d. Solution overview

`docs/09-architecture.md`: how the pieces fit together, the design decisions from Challenge 1 and
where each one is implemented, and a diagram if it helps.

## Deliverable

- `docs/DATA-DICTIONARY.md`
- `docs/09-architecture.md`
- Extended properties in `db/schema/` and `db/programmability/`
- Header comments throughout

## Acceptance criteria

- [ ] `docs/DATA-DICTIONARY.md` exists
- [ ] **Every** table in your schemas appears in it
- [ ] Every table has an `MS_Description` extended property
- [ ] Every view, procedure, and function has an `MS_Description` extended property
- [ ] Every procedure and function has a header comment naming its parameters
- [ ] `docs/09-architecture.md` exists and links each Challenge 1 decision to where it lives
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 09
```
```powershell
.\tools\self-check.ps1 -Challenge 9
```

## Hints

<details>
<summary>Generate the dictionary from the database, not from memory</summary>

Hand-writing a data dictionary guarantees it is wrong within a week. Generate it:

```sql
SELECT  s.name  AS SchemaName
      , t.name  AS TableName
      , c.column_id
      , c.name  AS ColumnName
      , TYPE_NAME(c.user_type_id)
        + CASE
            WHEN TYPE_NAME(c.user_type_id) IN ('varchar','nvarchar','char','nchar')
                THEN '(' + CASE WHEN c.max_length = -1 THEN 'MAX'
                                ELSE CAST(c.max_length / CASE WHEN TYPE_NAME(c.user_type_id) LIKE 'n%'
                                                              THEN 2 ELSE 1 END AS varchar(10)) END + ')'
            WHEN TYPE_NAME(c.user_type_id) IN ('decimal','numeric')
                THEN '(' + CAST(c.precision AS varchar(10)) + ',' + CAST(c.scale AS varchar(10)) + ')'
            ELSE ''
          END                                   AS DataType
      , CASE WHEN c.is_nullable = 1 THEN 'YES' ELSE 'NO' END AS Nullable
      , OBJECT_DEFINITION(c.default_object_id)  AS DefaultValue
      , CAST(ep.value AS nvarchar(1000))        AS Description
FROM sys.tables  AS t
JOIN sys.schemas AS s ON s.schema_id = t.schema_id
JOIN sys.columns AS c ON c.object_id = t.object_id
LEFT JOIN sys.extended_properties AS ep
       ON ep.major_id = c.object_id
      AND ep.minor_id = c.column_id
      AND ep.name     = 'MS_Description'
WHERE s.name IN ('ref','ops','stock','audit','rpt')
ORDER BY s.name, t.name, c.column_id;
```

Save the result and have Copilot format it into markdown tables. That is a good use of it —
mechanical transformation of data you produced, rather than invention.

The gap-finder is more useful than the generator:

```sql
-- objects with no description
SELECT s.name AS SchemaName, o.name AS ObjectName, o.type_desc
FROM sys.objects  AS o
JOIN sys.schemas  AS s ON s.schema_id = o.schema_id
LEFT JOIN sys.extended_properties AS ep
       ON ep.major_id = o.object_id AND ep.minor_id = 0 AND ep.name = 'MS_Description'
WHERE o.is_ms_shipped = 0
  AND o.type IN ('U','V','P','FN','IF','TF')
  AND ep.value IS NULL;
```

Run it until it returns nothing.

</details>

<details>
<summary>The re-runnable extended property</summary>

```sql
IF NOT EXISTS (SELECT 1 FROM sys.extended_properties
               WHERE major_id = OBJECT_ID(N'stock.PartsConsumption')
                 AND minor_id = 0 AND name = N'MS_Description')
    EXEC sys.sp_addextendedproperty
          @name = N'MS_Description'
        , @value = N'One row per part consumed against a work order. Cost is snapshotted at consumption.'
        , @level0type = N'SCHEMA', @level0name = N'stock'
        , @level1type = N'TABLE',  @level1name = N'PartsConsumption';
```

Without the guard, the second deploy fails and takes NFR-M7 with it.

</details>

<details>
<summary>What to watch for in generated documentation</summary>

This is where AI-generated output is most plausible and least reliable, because nothing executes
it. Specifically:

- **Descriptions that restate the name.** "PartId — the ID of the part." That is not
  documentation. Say what it means and what it constrains.
- **Invented columns.** Ask for a data dictionary without giving it the schema and it will
  cheerfully document a `ModifiedDate` you never created. Always generate from `sys.columns`.
- **Confident wrong descriptions of your decisions.** It does not know you chose cost-at-
  consumption rather than current cost. It will assume the common case and write that down.
- **Drift.** Documentation generated in Challenge 9 describes the schema as it was in Challenge 9.
  If Challenge 7 added indexes afterwards, regenerate.

Every one of these is worth recording in `docs/10-validation.md`.

</details>

---

**Previous:** [08 — Refactor legacy code](08-refactor-legacy.md) ·
**Next:** [10 — Validate and present](10-validate-and-present.md)
