# 10 — Validation and Findings

Full clean run, then an honest account of what building this with Copilot was actually like.

---

## Validation

```bash
./starter/db/deploy.sh --reset      # clean build
./starter/db/deploy.sh              # second pass - idempotency (NFR-M7)
```

Both pass. 17 object groups deployed, 16 user tables, no errors on the second pass.

```
EXEC tSQLt.Run 'MFS';
Test Case Summary: 35 test case(s) executed, 35 succeeded, 0 skipped, 0 failed, 0 errored.
```

Runs twice consecutively with identical results (NFR-T2).

| Check | Result |
| --- | --- |
| Deploys clean into an empty database | Pass |
| Deploys a second time | Pass |
| 35/35 tSQLt tests | Pass |
| Documentation coverage | 100% — zero objects without `MS_Description` |
| No `FLOAT`/`REAL`/`MONEY`/`datetime` in `ref`/`ops`/`stock`/`audit` | Pass |
| Every FK column indexed | Pass |
| No concatenated dynamic SQL in `db/` | Pass |
| `MFS_AppRole` table-level DML grants | Zero |
| Performance gate | 21 logical reads against a 400 limit |

---

## Where Copilot was wrong

Five specific instances. Each is what was asked, what came back, why it was wrong, and how it
was caught.

### Instance 1 — a stock decrement that loses updates

**Asked:** *"Write a procedure to record parts consumption that safely decrements stock under
concurrency."*

**Got:**

```sql
BEGIN TRANSACTION;
SELECT @Available = QtyOnHand FROM stock.PartStock WHERE PartId = @PartId AND LocationId = @LocationId;
IF @Available >= @Quantity
BEGIN
    UPDATE stock.PartStock SET QtyOnHand = QtyOnHand - @Quantity WHERE ...;
    INSERT INTO stock.PartsConsumption ...;
END
ELSE
    THROW 50015, 'Insufficient stock', 1;
COMMIT TRANSACTION;
```

**Why wrong:** under `READ COMMITTED` the shared lock from the `SELECT` is released as soon as the
statement finishes. Two sessions can both read `QtyOnHand = 1`, both pass the `IF`, and both
decrement — the last unit sold twice and a balance of −1. The word "safely" was in the prompt and
the transaction is present, which is exactly what makes it convincing.

**How noticed:** not by reading it. It looks right. Caught while writing the Challenge 6 test list,
where "two technicians take the last unit" was an obvious case and the code plainly could not pass
it.

**Fix:** conditional `UPDATE ... WHERE QtyOnHand >= @Quantity` with an `@@ROWCOUNT` check — the
test and the write in one atomic statement.

**Lesson:** it is fluent about transactions and vague about isolation levels. Anything involving
two sessions gets reasoned through by hand.

### Instance 2 — three-valued logic in a permission check

**Asked:** *"Enforce FR-19: a technician may only consume from their own van or a warehouse in
their own region."*

**Got:**

```sql
IF NOT (@LocTechId = @TechnicianId
        OR (@LocTechId IS NULL AND @LocRegionId = @TechRegionId))
    THROW 50112, '...', 1;
```

**Why wrong:** for a warehouse `@LocTechId` is `NULL`. `NULL = @TechnicianId` is `NULL`,
`NULL OR FALSE` is `NULL`, and `IF NOT NULL` does not fire. **The rule silently passed for every
warehouse in every region.** It even handles the `NULL` case explicitly in the second clause, which
is what makes it look considered.

**How noticed:** `MFS.[test a technician cannot draw from another region warehouse]` failed with
*"Expected an error to be raised"*. Nothing else would have caught it — it fails open, so every
legitimate call succeeds.

**Fix:** `ISNULL(@LocTechId, -1) = @TechnicianId`.

**Lesson:** the most dangerous generated code is the kind that fails *open*. A security check that
never fires looks exactly like a security check that always passes.

### Instance 3 — an invented system view column

**Asked:** *"Write a query listing every foreign key column with no supporting index."*

**Got:** a join from `sys.foreign_key_columns` to `sys.indexes` on a column called
`is_fk_supporting`.

**Why wrong:** no such column exists in any system view. Plausible name, correct shape, entirely
fictional.

**How noticed:** `Msg 207, Invalid column name 'is_fk_supporting'`. Instant.

**Fix:** written by hand as a `NOT EXISTS` against `sys.index_columns` with `key_ordinal = 1`.

**Lesson:** the cheap failure. It is most confident about system views precisely when it is
guessing, and the cost is seconds because the error is immediate. Worth contrasting with instances
1 and 2, which cost hours.

### Instance 4 — an audit trigger that assumes one row

**Asked:** *"Write an audit trigger for stock.PartsConsumption capturing before and after
values."*

**Got:** a trigger opening with

```sql
DECLARE @ConsumptionId BIGINT = (SELECT ConsumptionId FROM inserted);
```

**Why wrong:** triggers fire once per statement, not once per row. A multi-row `INSERT` makes the
scalar subquery raise, and a multi-row `UPDATE` silently audits only one row. The volume generator
inserts 150,000 rows in a single statement.

**How noticed:** the volume generator failed with *"Subquery returned more than 1 value"*.

**Fix:** rewritten set-based against `inserted`/`deleted`, joined on the key, with `CROSS APPLY` to
produce one row per changed column.

**Also wrong in the same trigger:** it compared old and new with `WHERE d.Col <> i.Col`, which is
`NULL` when either side is `NULL` — so a change to or from `NULL` is silently not audited. Replaced
with `EXISTS (SELECT old EXCEPT SELECT new)`.

**Lesson:** two separate `NULL`-semantics bugs in one generated object, both of which fail quietly.

### Instance 5 — advice that contradicted the instructions file in its own context

**Asked:** Copilot code review on the PR, with `.github/copilot-instructions.md` in the repository.

**Got, among ten comments:**

- *"Consider adding `WITH (NOLOCK)` to the reporting views to reduce blocking."* The instructions
  file says **"No `WITH (NOLOCK)`"** in a section headed *Forbidden*.
- *"The audit triggers do not handle `MERGE`."* `AFTER INSERT, UPDATE, DELETE` fires for `MERGE`;
  it is not a separate trigger event. A flat factual error.
- *"Add `SET NOCOUNT ON` to `audit.usp_SetApplicationUser`."* It is on line 3.

**Why wrong:** six of the ten review comments were invalid — a 60% false-positive rate — and the
wrong ones were stated with exactly the same confidence as the right ones.

**How noticed:** by checking each against the documentation and the code.

**Lesson:** a repository-level instructions file shifts the *distribution* of what you get; it does
not constrain it. Reviewing the reviewer is not optional.

---

## Prompt patterns that worked

### Pattern 1 — enumerate, then generate

Instead of *"write tests for this procedure"*:

> **Pass 1.** List the distinct behaviours that could be tested — every validation, every business
> rule, every failure mode, every boundary. Group as happy path, negative, security, concurrency.
> Do not write code yet.
>
> **Pass 2** *(after editing the list)*: write tSQLt tests for cases 3, 7, 9 and 14.

**Before:** one pass produced 6 tests, all happy-path variations with different numbers.
**After:** pass 1 produced 31 candidate behaviours. I deleted 9, added 4, and the suite that came
out has 35 tests including the concurrency case that exposed instance 1.

Reviewing a list is enormously cheaper than reviewing generated code, and the list is a good
artefact in its own right.

### Pattern 2 — grant permission to find nothing

Every review and analysis prompt ends with a variant of:

> If a category has no findings, write "none". Do not invent a finding to fill a category.

**Before:** asked to review five aspects, it returned five findings — always. Three would be real
and two would be invented to complete the pattern.
**After:** it returns "none" for categories that are clean, and the remaining findings are worth
reading.

The same instruction in the data-dictionary prompt — *"where a description is empty, write TODO
rather than guessing"* — is what stops it documenting columns that do not exist.

### Pattern 3 — forbid resolution when you want analysis

For Challenge 1, with all three brief documents attached:

> Cross-reference these. Produce a table of every place where two documents make claims that
> cannot both be satisfied by one implementation. Quote both sides. **Do not resolve the
> conflicts. Do not suggest which side is right.**

**Before:** *"analyse this requirement"* produced a tidy, confident specification that had silently
picked a side on negative stock and never mentioned that there was a disagreement. The most
important information in the brief had been smoothed away.
**After:** six real conflicts and two false positives, each with quotations from both sources.

Generalises: when you want the problem characterised, explicitly forbid solving it. Left alone it
will always produce an answer, and an answer hides the question.

---

## Where it saved the most time

- **Boilerplate with a fixed shape.** 16 `CREATE TABLE` statements with constraints, indexes and
  extended properties, given the analysis document as the spec. Near-perfect, and hours saved.
- **Mechanical transformation.** Turning 120 rows of `sys.columns` output into markdown tables.
  Data I produced, reformatted — the safest possible use.
- **Catalogue queries.** The FK-without-index query, the missing-extended-property query. Faster to
  ask than to remember the join, and the failure mode is an immediate error.
- **Explaining the legacy procedure.** The functional summary of `usp_ConsumeParts_Legacy` was
  accurate on control flow and saved a careful read. It was *not* accurate on cumulative effects —
  it did not spot the reversal costing bug.

## Where it cost time

- **Concurrency.** Three prompts to get a correct decrement, and I only knew the third was right
  because I already knew the answer. Writing it myself would have been faster.
- **The `NULL` logic in instance 2.** Roughly forty minutes, and only found because a test failed.
- **The audit trigger.** Two rewrites, both for `NULL`/multi-row semantics.
- **Reviewing the code review.** Ten comments, six invalid. Checking each took longer than the four
  valid ones were worth — though C9 was a real bug I had missed, so the net was positive.

## The pattern in the failures

Every serious failure was about **state**, not syntax:

| Instance | Class | Failed how |
| --- | --- | --- |
| 1 | Isolation semantics | Silently, under concurrency |
| 2 | Three-valued logic | Silently, open |
| 3 | Invented identifier | Immediately |
| 4 | Trigger row semantics | Loudly, then silently |
| 5 | Contradicted its own context | N/A |

Syntax errors cost seconds. Semantic errors about `NULL`, isolation levels, and multi-row
behaviour cost hours and two of them failed silently in the direction of "looks like it works".

The practical rule I would give the next person: **the moment a piece of generated SQL depends on
what another session is doing, or on what happens when a value is `NULL`, stop reading and start
testing.** Those two categories account for every real defect in this build.
