# Challenge 7 — Optimize

**Points:** 10 · **Capstone step:** 7 · **Module:** 8

---

## Task

Make it fast at volume, and prove it with numbers.

### a. Generate volume

Write `db/data/generate-volume.sql` for your own tables. Copy the tally-table pattern from
`starter/data/generate-volume.sql` — it produces a million rows in seconds without a loop.

`./tools/self-check.sh --deploy` (or `.\tools\self-check.ps1 -Deploy`) runs your script
automatically if it exists. **Without it there is no performance gate and no marks for this
challenge.**

### b. Measure before

`SET STATISTICS IO, TIME ON`, warm cache, and capture for each target query:

- Logical reads per table
- CPU and elapsed time
- The execution plan — the actual plan, saved to `docs/plans/` as `.sqlplan` or a screenshot

Targets: NFR-P1 through NFR-P5. At minimum, `rpt.vw_WorkOrderPartsConsumed` filtered to one work
order, and your consumption procedure.

### c. Fix it

Indexes, rewrites, whatever the plans tell you. Every change is justified by a plan, not by
instinct.

### d. Measure after

The same measurements, the same way. A table of before and after, with the percentage change and
what caused it.

## Deliverable

- `db/data/generate-volume.sql`
- `db/schema/` — index changes, in numbered files so they deploy in order
- `docs/07-optimization.md` — the before/after table, the plans, and the reasoning
- `docs/plans/` — plan files or screenshots

## Acceptance criteria

- [ ] `db/data/generate-volume.sql` exists and runs clean
- [ ] It generates at least 100,000 rows in your main consumption table
- [ ] `docs/07-optimization.md` exists with a before/after table showing logical reads **and**
      elapsed time for at least 3 queries
- [ ] At least 2 execution plans captured in `docs/plans/`
- [ ] Each index added is justified in writing
- [ ] Performance gate: `rpt.vw_WorkOrderPartsConsumed` filtered to one work order stays under the
      scorecard threshold
- [ ] No query on the hot path scans a table over 100,000 rows (NFR-P5)
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 07
```
```powershell
.\tools\self-check.ps1 -Challenge 7
```

## Hints

<details>
<summary>Measuring honestly</summary>

```sql
SET STATISTICS IO, TIME ON;
SET NOCOUNT ON;

-- run once to warm the cache and discard, then measure
SELECT WorkOrderNumber, PartNumber, QuantityConsumed, LineTotal
FROM   rpt.vw_WorkOrderPartsConsumed
WHERE  WorkOrderNumber = 'WO-MD-100001';

SET STATISTICS IO, TIME OFF;
```

Rules for numbers you can defend:

- Don't compare a cold-cache run against a warm one. Run each twice, report the second.
- `DBCC DROPCLEANBUFFERS` between runs is the alternative — pick one approach and use it
  throughout.
- **Logical reads are the number that matters.** Elapsed time on an emulated container fluctuates
  by tens of milliseconds between identical runs; logical reads do not move.
- On Apple Silicon your absolute times will miss the NFR targets because of emulation. Report the
  relative improvement and say so. You are not penalised for your hardware.

</details>

<details>
<summary>What the baseline looks like</summary>

The legacy island ships with no index except the clustered primary key. On 200,000 rows:

```
Table 'PartsIssue'. Scan count 1, logical reads 2393
```

2,393 logical reads to return five rows. A covering index on the filter column takes that to
single digits. That is the shape of improvement you are looking for — an order of magnitude, not
five percent.

</details>

<details>
<summary>Reading a plan without opening SSMS</summary>

```sql
SET SHOWPLAN_XML ON;
GO
SELECT ... ;
GO
SET SHOWPLAN_XML OFF;
GO
```

Save the XML as `.sqlplan` and it opens in SSMS or Azure Data Studio. You can also paste plan XML
into Copilot Chat and ask what the expensive operator is — it reads plans well, but verify what
it tells you against the operator costs rather than taking the summary at face value.

Look for: Clustered Index Scan where you expected a Seek, Key Lookup with a high row count,
Sort operators that a suitable index would remove, and a wide gap between estimated and actual
rows — which usually means stale statistics or a non-sargable predicate.

</details>

<details>
<summary>The four things that cause most of this</summary>

1. **Missing index on the filter column.** The obvious one. Include the columns you select so the
   plan does not need a lookup.
2. **Implicit conversion.** An `NVARCHAR` parameter compared to a `VARCHAR` column converts the
   *column*, which makes the index unusable. There is a live example in the legacy procedure.
   Check your own parameters match their columns.
3. **A function wrapped round a column.** `WHERE CAST(ConsumedAtUtc AS DATE) = @d` cannot seek.
   `WHERE ConsumedAtUtc >= @d AND ConsumedAtUtc < DATEADD(DAY, 1, @d)` can.
4. **A scalar UDF in `WHERE` or `SELECT`.** Executed per row, and before SQL Server 2019 it also
   forces serial execution. Inline it or convert it to an inline table-valued function.

</details>

<details>
<summary>Where Copilot's index advice goes wrong</summary>

Ask for index recommendations and you will usually get a correct list plus two or three extras
that overlap. Every index costs you on write, and this is a write-heavy table — a million
consumption lines a year.

Ask instead:

> Here is my table definition, my three hot queries, and their actual execution plans. Recommend
> the minimum set of indexes that fixes all three. For each: the exact CREATE INDEX statement, the
> query it helps, and its write cost. If two of your recommendations overlap, merge them. Do not
> recommend an index that only helps a query I have not shown you.

Then check the result against `sys.dm_db_index_usage_stats` after your tests run — an index with
zero seeks and a thousand updates is a liability.

</details>

---

**Previous:** [06 — Test cases](06-test-cases.md) ·
**Next:** [08 — Refactor legacy code](08-refactor-legacy.md)
