# The Contract

Almost everything about your design is yours to decide. But the scorecard has to be able to find
and call your work in order to grade it, so a small number of names are fixed.

**This is the complete list.** Everything not on it is free-form.

---

## 1. Object names

| Object | Kind | Required by | Why |
| --- | --- | --- | --- |
| `legacy.usp_ConsumeParts` | Procedure | Challenge 8 | The characterization harness calls it side by side with `legacy.usp_ConsumeParts_Legacy` |
| `rpt.vw_WorkOrderPartsConsumed` | View | Challenges 3, 7, 9 | The performance gate and the report check query it |
| `MFS_AppRole` | Database role | Challenge 4 | The privilege check inspects its grants |
| `MFS_ReportingRole` | Database role | Challenge 4 | The read-only check inspects its grants |
| `MFS` | tSQLt test class | Challenge 6 | The test runner executes `tSQLt.Run 'MFS'` |

### `legacy.usp_ConsumeParts`

Must accept exactly the same parameters, in the same order, with the same types and the same
default, as the frozen original:

```sql
      @WorkOrderNo   VARCHAR(20)
    , @PartNumber    NVARCHAR(100)
    , @Qty           INT
    , @LocationCode  VARCHAR(10)
    , @IssuedBy      VARCHAR(50)
    , @Reverse       BIT = 0
```

Return codes must match too: `0` success, `1` work order not found, `2` part not found,
`3` invalid quantity.

### `rpt.vw_WorkOrderPartsConsumed`

Must expose at least these columns. Additional columns are fine. Names must match exactly;
types must be compatible with the descriptions.

| Column | Meaning |
| --- | --- |
| `WorkOrderNumber` | The human-readable work order number |
| `PartNumber` | Part number as consumed |
| `PartDescription` | Part description |
| `QuantityConsumed` | Quantity on the consumption line |
| `UnitCost` | The unit cost that applies to this line |
| `LineTotal` | `QuantityConsumed * UnitCost` |
| `ConsumedAtUtc` | When it was consumed, UTC |

The view must reflect **your** consumption tables, not the legacy island.

---

## 2. File paths

| Path | Required? | Used by |
| --- | --- | --- |
| `docs/01-analysis.md` | Yes | Challenge 1 |
| `docs/05-review.md` | Yes | Challenge 5 |
| `docs/07-optimization.md` | Yes | Challenge 7 |
| `docs/08-refactor.md` | Yes | Challenge 8 |
| `docs/DATA-DICTIONARY.md` | Yes | Challenge 9 |
| `docs/10-validation.md` | Yes | Challenge 10 |
| `docs/prompt-log.md` | Yes — honesty gate | All challenges |
| `SUBMISSION.md` | Yes | Challenge 10 |
| `db/schema/*.sql` | Yes | Challenge 2 |
| `db/programmability/*.sql` | Yes | Challenge 3 |
| `db/security/*.sql` | Yes | Challenge 4 |
| `tests/*.sql` | Yes | Challenge 6 |
| `db/data/generate-volume.sql` | Optional | Challenge 7 performance gate |
| `db/data/*.sql` (other) | Optional | Your own seed data, deployed at step 8 |

Scripts within each directory deploy in filename order. Number them (`100-`, `110-`, …) so the
order is explicit and stable.

---

## 3. Deployment assumptions

`starter/db/deploy.sh` — or `starter/db/deploy.ps1` on Windows, which does the same thing —
deploys in this order:

1. `starter/db/00-database.sql`
2. `starter/db/schema/*.sql`
3. `starter/legacy/00-legacy-schema.sql`, then `starter/legacy/usp_ConsumeParts_Legacy.sql`
4. `starter/data/seed.sql`
5. `db/schema/*.sql`
6. `db/programmability/*.sql`
7. `db/security/*.sql`
8. `db/data/*.sql` — **except** `generate-volume.sql`

`tools/self-check.sh --deploy` (or `tools/self-check.ps1 -Deploy`) then adds, on top of that:

9. tSQLt, if it is not already installed (via `tools/install-tsqlt.sh` / `.ps1`)
10. `tests/*.sql`
11. `db/data/generate-volume.sql` — separately, because it is slow

Note that the seed lands at step 4, **before** your scripts. That is deliberate: any migration you
write in `db/schema/` runs against populated tables, which is what happens in production and is
where a bad `ALTER` actually fails.

`generate-volume.sql` is excluded from the ordinary deploy because it is slow and you do not want
it on every iteration.

Your scripts must be **idempotent** (NFR-M7). `deploy.sh` is expected to run twice in a row and
succeed both times. Use `CREATE OR ALTER` for programmability and existence guards for schema.

> Two traps the starter hit before release, both worth knowing:
>
> **`RETURN` does not protect the next batch.** A guard written as
> `IF OBJECT_ID(...) IS NOT NULL RETURN;` followed by `GO` fails on the second deploy, because
> `RETURN` only exits the current batch and the `CREATE` is in the next one. Wrap the `CREATE` in
> `IF OBJECT_ID(...) IS NULL BEGIN ... END` instead.
>
> **sqlcmd runs with `QUOTED_IDENTIFIER OFF` by default.** Filtered indexes, indexes on computed
> columns and indexed views all require it ON, and fail with error 1934 without it. `deploy.sh`
> and the tooling both pass `-I`. If you invoke `sqlcmd` yourself, pass `-I` too.

---

## 4. What is not constrained

Your table names, column names, keys, indexes, and the number and shape of your procedures are
entirely yours — subject only to the standards in `.github/copilot-instructions.md`. The scorecard
grades those by *shape* (counts, static analysis, deploy-clean, test pass rate), not by matching
specific names.
