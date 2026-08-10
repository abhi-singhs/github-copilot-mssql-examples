---
mode: agent
description: Format catalog query output into a data dictionary - transform only, never invent
---

I am going to paste the result of a query against `sys.tables`, `sys.columns`, and
`sys.extended_properties`.

Format it as markdown for `docs/DATA-DICTIONARY.md`:

- One `##` section per table, as `schema.TableName`
- The table's `MS_Description` as a sentence under the heading
- Then a column table: Column | Type | Null | Default | Description
- Note foreign keys as "FK → schema.Table.Column" in the Description cell

**Constraints, which matter more than the formatting:**

- Use only what I paste. Do not add a column, table, constraint, or index that is not in the input.
- Where a Description is empty, write `TODO` rather than guessing what the column means.
- Do not infer purpose from a column name. `StatusCode` might not mean what you assume.
- At the end, list every object with a `TODO` description as a checklist so I can fill them in.
