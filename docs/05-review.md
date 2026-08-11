# 05 — Code Review

**Diff reviewed:** `git diff 3748cb7..HEAD -- db tests` — 23 files, everything added under
`db/schema`, `db/programmability`, `db/security`, `db/data` and `tests` on top of the starter.

Self-review written first, before reading anything Copilot said. Both are recorded, then compared.

---

## Self-review findings

**S1 — Three-valued logic in the FR-19 region check.** *(critical)*

```sql
IF NOT (   @LocTechId = @TechnicianId
        OR (@LocTechId IS NULL AND @LocRegionId = @TechRegionId))
```

For a warehouse, `@LocTechId` is `NULL`, so `@LocTechId = @TechnicianId` is `NULL`,
`NULL OR FALSE` is `NULL`, and `IF NOT NULL` never fires. The rule silently passed for **every
warehouse in every region**. Found by the test, not by reading — I wrote both, and reading the code
I did not see it.

**S2 — `SET XACT_ABORT ON` plus an unguarded rollback destroys the caller's transaction.**
*(critical)*

`IF XACT_STATE() <> 0 ROLLBACK TRANSACTION` rolls back to the **outermost** transaction. Called
inside a caller's transaction, an ordinary validation failure discards their unrelated work. Fixed
with an `@OwnTran` flag so a procedure only ever rolls back a transaction it started.

**S3 — `IX_PartsConsumption_TechnicianDate` was never used.** *(major)*

The view filters on `ReversedAtUtc`, which was not in the `INCLUDE` list, so the index was not
covering and the optimiser scanned. It still cost on 1.1M inserts a year. See
`docs/07-optimization.md`.

**S4 — `IX_PartsConsumption_Active` and `IX_PartsConsumption_WorkOrderId` overlap.** *(minor)*

Dropping the covering index left Q1 at 21 reads because the filtered index served it. Both kept —
see the reasoning in `docs/07-optimization.md`. Genuinely arguable.

**S5 — `TotalPartsCost` is a maintained aggregate and a contention point.** *(minor)*

Every consumption updates the work order header. At 2.8M lines a year against 600k work orders
that is ~4.7 updates per header, which is fine; on a hot header it serialises. Accepted, with
`ufn_WorkOrderPartsCost` available to verify it independently.

**S6 — `usp_Stock_Replenish` updates the catalogue cost as a side effect.** *(major)*

Passing `@UnitCost` rewrites `stock.Part.UnitCost` for everyone. That is how moving-average cost
arrives from purchasing (assumption A2), but it is a surprising side effect of a procedure named
"replenish", and nothing prevents a caller doing it accidentally.

**S7 — Error 50113 is used for three different failures.** *(minor)*

Zero quantity, negative quantity, and fractional-not-permitted all raise 50113. A caller cannot
distinguish them. Should be three numbers.

**S8 — Impact analysis: what breaks if `stock.Part.UnitCost` changes type?**

Run properly rather than from memory:

```sql
SELECT DISTINCT OBJECT_SCHEMA_NAME(d.referencing_id), OBJECT_NAME(d.referencing_id), o.type_desc
FROM sys.sql_expression_dependencies AS d
JOIN sys.objects AS o ON o.object_id = d.referencing_id
WHERE d.referenced_entity_name = 'Part';
```

Nine objects: `legacy.fn_PartCost`, `legacy.usp_ConsumeParts_Legacy`, `legacy.usp_ConsumeParts`,
`stock.usp_PartsConsumption_Record`, `stock.usp_Stock_Replenish`,
`rpt.vw_WorkOrderPartsConsumed`, `rpt.vw_TechnicianConsumption`, `rpt.vw_StockPosition`, and
`stock.ufn_StockAvailability`.

**What this misses**, and it matters: dynamic SQL, anything referenced only from application code,
and objects invalid at creation time. `legacy.usp_ConsumeParts_Legacy` references `stock.Part`
inside a concatenated string, so it would **not** appear if it did not also reference it
statically. Dependency views are a starting point, not an answer.

**S9 — The `@Reversing` table variable has no statistics.** *(minor)*

Table variables are estimated at one row. Reversals are small, so it does not matter here. It
would matter if a work order ever had thousands of issue rows for one part at one location.

## Copilot code review findings

Requested on the PR. Ten comments.

**C1 — "Consider adding `WITH (NOLOCK)` to the reporting views to reduce blocking."** *(invalid)*

Directly contrary to NFR-M5 and to `.github/copilot-instructions.md`, both of which were in
context. Dirty reads on financial reporting is precisely the wrong trade. **Rejected.**

**C2 — "`stock.usp_PartsConsumption_Record` has 8 parameters; consider a table-valued
parameter."** *(valid, not doing)*

Reasonable, and a TVP would suit batch entry from a mobile app. Out of scope; noted.

**C3 — "The `@msg` variable in the insufficient-stock path could leak internal identifiers."**
*(valid, minor)*

It emits `PartId` and `LocationId`. NFR-S6 forbids leaking schema names, object names, and row
data — surrogate ids are none of those, and NFR-O1 requires enough context to identify the part
and location. Kept, with the reasoning recorded here.

**C4 — "Missing index on `stock.PartsConsumption.ConsumedAtUtc`."** *(invalid)*

No query filters on date alone; every date filter is preceded by `TechnicianId` or `WorkOrderId`.
Would cost on every insert and serve nothing. This is the standard failure mode of index advice —
correct in isolation, wrong given the workload. **Rejected.**

**C5 — "`ops.ufn_WorkOrderAcceptsParts` is a scalar UDF; consider inlining."** *(valid, not doing)*

It takes a `TINYINT` and returns a `BIT` with no table access, so SQL Server 2019+ inlines it
anyway and it is never called per row. Kept for readability — the rule lives in one place.

**C6 — "The audit triggers do not handle `MERGE`."** *(invalid)*

`AFTER INSERT, UPDATE, DELETE` fires for `MERGE` too; `MERGE` is not a separate trigger event.
**Rejected**, and worth flagging as the kind of confidently-wrong statement that is easy to
accept.

**C7 — "`CK_WorkOrder_Number` uses `LIKE` with a character-class pattern which may not be
sargable."** *(invalid)*

It is a `CHECK` constraint, not a query predicate. Sargability is irrelevant. **Rejected.**

**C8 — "Consider `NVARCHAR` for `PartNumber` to support international part numbers."**
*(invalid)*

FR-13 defines part numbers as alphanumeric. `VARCHAR` halves the storage and avoids the implicit
conversion that plagues the legacy procedure. **Rejected**, and see `docs/02-starter-defects.md`.

**C9 — "`generate-volume.sql` disables triggers without re-enabling them on failure."**
*(valid, accepted)*

Correct. If the script errors mid-load the audit triggers stay disabled. Noted below as knowingly
unfixed.

**C10 — "Add `SET NOCOUNT ON` to `audit.usp_SetApplicationUser`."** *(valid, already present)*

It is on line 3. A false positive.

## Comparison

| Finding | Found by me | Found by Copilot | Verdict | Severity |
| --- | --- | --- | --- | --- |
| S1 NULL logic in region check | Yes | No | Valid | Critical |
| S2 rollback destroys caller's transaction | Yes | No | Valid | Critical |
| S3 index not covering, never used | Yes | No | Valid | Major |
| S4 overlapping indexes | Yes | No | Valid, arguable | Minor |
| S5 `TotalPartsCost` contention | Yes | No | Valid, accepted | Minor |
| S6 replenish rewrites catalogue cost | Yes | No | Valid | Major |
| S7 error 50113 overloaded | Yes | No | Valid | Minor |
| S9 table variable estimation | Yes | No | Valid, immaterial | Minor |
| C1 add `NOLOCK` | No | Yes | **Invalid** | — |
| C2 table-valued parameter | No | Yes | Valid, out of scope | Minor |
| C3 identifiers in error text | No | Yes | Valid, rejected on merit | Minor |
| C4 index on `ConsumedAtUtc` | No | Yes | **Invalid** | — |
| C5 scalar UDF | No | Yes | Valid, kept | Minor |
| C6 triggers and `MERGE` | No | Yes | **Invalid** | — |
| C7 `CHECK` sargability | No | Yes | **Invalid** | — |
| C8 `NVARCHAR` part number | No | Yes | **Invalid** | — |
| C9 triggers left disabled on failure | No | Yes | Valid | Minor |
| C10 missing `SET NOCOUNT ON` | No | Yes | **Invalid**, already present | — |

**Eighteen findings. Eight mine, ten Copilot's. Six of Copilot's ten were wrong.**

### What this actually tells you

**Neither review found what the other did.** The overlap is zero. Not "mostly distinct" —
literally zero.

**The critical findings were all mine, and both were about state rather than syntax.** S1 is a
NULL-semantics bug and S2 is a transaction-scope bug. Both require reasoning about what the code
*does across a boundary* — three-valued logic, or a caller's transaction — rather than what the
text says. Copilot reviews text extremely well and does not reason about state.

**Copilot's valid findings were all local and mechanical.** A missing `SET NOCOUNT ON`, a trigger
left disabled, a parameter count. Genuinely useful — C9 is a real bug I had not noticed — and all
of them findable by pattern.

**Its false-positive rate was 60%,** and the wrong ones were *confident*. C6 is a plain factual
error about how triggers work, stated flatly. C1 recommends something the instructions file
explicitly forbids, with that file in context.

The practical conclusion: use it as a fast first pass for mechanical issues, expect to reject more
than half, and do not let it stand in for a human thinking about concurrency and null handling.
It found things I missed. It did not find anything that would have caused an incident.

## What I fixed

| Finding | Fix |
| --- | --- |
| S1 | `ISNULL(@LocTechId, -1)`, plus `MFS.[test a technician cannot draw from another region warehouse]` |
| S2 | `@OwnTran` guard in all three procedure files |
| S3 | `ReversedAtUtc` added to the `INCLUDE` list in `db/schema/170-index-tuning.sql` |
| C10 | Verified already present; no change |

## What I deliberately did not fix

| Finding | Why not |
| --- | --- |
| **S4** overlapping indexes | Both earn their place: the filtered index is small and serves existence checks, the covering index survives the view gaining columns. Revisit if `sys.dm_db_index_usage_stats` shows one idle in production. |
| **S5** `TotalPartsCost` contention | ~4.7 updates per header at projected volume. Deriving it turns every header read into an aggregate over the largest table — a worse trade. Revisit if header waits appear. |
| **S6** replenish rewrites catalogue cost | It is the mechanism by which moving-average cost arrives (assumption A2). Splitting it into a separate `usp_Part_SetCost` is right, but it changes the interface the purchasing feed calls, so it needs coordination. Logged as an open question. |
| **S7** error 50113 overloaded | Three numbers is correct. The callers that exist branch on success/failure, not on number. Cheap to do, no current value; batched with the next error-code pass. |
| **S9** table variable estimation | Reversals touch a handful of rows. Optimising for a distribution that does not occur. |
| **C2** table-valued parameter | Right shape for batch entry, which is not in scope. |
| **C3** identifiers in error text | NFR-S6 forbids schema names, object names and row data. Surrogate ids are none of those, and NFR-O1 requires the context. Judged correct as written. |
| **C5** scalar UDF | Inlined by the engine, never called per row, and keeping it means the COMPLETED-accepts-parts rule has exactly one home. Readability wins. |
| **C9** triggers left disabled on failure | Real, and it only affects a developer fixture script that runs against a disposable database. Fixing it properly means a `TRY`/`CATCH` around the whole load. Worth doing; not worth doing before the deadline. **This is the one I would fix first given another hour.** |
