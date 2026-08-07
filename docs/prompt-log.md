# Prompt Log

Every prompt that mattered, for all ten challenges. Failures included — they are the useful half.

Format: what was sent, roughly what came back, whether it was used.

---

## Challenge 1 — Requirement analysis

### P1.1 — first attempt, single document
**Sent:** *"Analyse the attached business requirement and list the entities and business rules."*
(only `BUSINESS-REQUIREMENT.md` attached)

**Got:** eight entities, a clean list of rules, and a confident summary reading as though the
requirement had no problems in it.

**Used?** No. With one document attached there is nothing to cross-reference, and a conflict only
exists *between* sources.

### P1.2 — all three, forbidden from resolving
**Sent:**
> [all three brief documents attached]
> Cross-reference these. Produce a table of every place where two documents make claims that
> cannot both be satisfied by a single implementation. For each row: the conflict, an exact
> quotation from source A, an exact quotation from source B, and why they are incompatible.
> Do not resolve the conflicts. Do not suggest which side is right. List them only.

**Got:** six real conflicts, two false positives (it thought FR-03 reassignment conflicted with
BR-01, which it does not).

**Used?** Yes, after checking each quotation against the source. The two false positives are in
`docs/10-validation.md`. Three further gaps (returns, multi-technician, serial numbers) I found by
reading the workshop notes again — it had not flagged them because a *gap* is not a contradiction
between two statements, and I had only asked about contradictions.

### P1.3 — asking about gaps separately
**Sent:** *"Now list behaviour that is described in the stakeholder notes but has no corresponding
requirement in BUSINESS-REQUIREMENT.md at all."*

**Got:** returns, two-person jobs, serial numbers, and the movements-versus-balances issue.

**Used?** Yes. Worth noting that this needed to be a **separate prompt**: conflicts and gaps are
different questions and asking for both at once produced a worse answer for each.

---

## Challenge 2 — Database design

### P2.1 — DDL from the analysis, not the brief
**Sent:**
> Using the attached `docs/01-analysis.md` as the specification, generate SQL Server 2022 DDL for
> the tables under "Entities". Follow `.github/copilot-instructions.md` exactly — type rules,
> naming, and every foreign key column indexed.
> For each table emit, in order: CREATE TABLE inside an existence guard, constraints, indexes,
> extended property. One file per table.
> Do not use FLOAT, MONEY, or datetime. Do not invent columns not in the analysis — if something
> is missing, list it at the end as a question instead of adding it.

**Got:** 14 of 16 tables essentially correct. Types right, naming right, FK indexes present.

**Used?** Yes, with edits. Feeding it my own analysis rather than the raw brief is what kept it
from re-deciding the contested questions. The "do not invent columns" clause worked — it asked
four questions at the end instead of adding a `ModifiedBy` to everything.

### P2.2 — starter defects
**Sent:** *"Compare the attached starter schema against the attached NON-FUNCTIONALS.md. List every
column or missing object that violates a specific NFR. Cite the NFR ID. Ignore stylistic issues."*

**Got:** D1 (FLOAT), D5 (datetime), and D3 (missing index). Missed D4 (nullable FK) and D2 (email
width) — neither maps to a numbered NFR, which is exactly what I had asked it to look for.

**Used?** Partly. Found the other two by running the FK/index catalogue query and by reading.

### P2.3 — a query it got wrong
**Sent:** *"Write a query listing every foreign key column with no supporting index."*

**Got:** a join on `sys.indexes.is_fk_supporting`, which does not exist.

**Used?** No. Wrote it by hand. Instance 3 in `docs/10-validation.md`.

---

## Challenge 3 — SQL objects

### P3.1 — the consumption procedure
**Sent:** full schema pasted, behaviour bullets, standards referenced, plus:
> The stock decrement must be safe when two sessions run this concurrently for the same part and
> location. Explain in a comment which mechanism you used and why.

**Got:** correct skeleton, right types, right error handling — and a read-then-write decrement,
with a comment confidently explaining that the transaction made it safe.

**Used?** The skeleton, yes. The decrement, no. Instance 1 in `docs/10-validation.md`.

### P3.2 — asking it to check its own work
**Sent:** *"Two sessions execute this procedure simultaneously for the same PartId and LocationId,
both with Quantity 1, when QtyOnHand is 1. Walk through the interleaving statement by statement
under READ COMMITTED. What is the final QtyOnHand?"*

**Got:** a correct walkthrough ending in −1, and an acknowledgement that the code was wrong.

**Used?** Yes, as confirmation. Interesting result: it could not write the correct code, but it
could analyse the incorrect code accurately when asked a specific question about a specific
interleaving. Asking *"is this safe?"* got "yes".

### P3.3 — the FR-19 check
**Sent:** *"Enforce FR-19: a technician may only consume from their own van or a warehouse in their
own region. @LocTechId is NULL for warehouses."*

**Got:** the three-valued-logic bug. Instance 2 in `docs/10-validation.md`. Note that the prompt
*told it* `@LocTechId` is NULL for warehouses.

**Used?** Yes, and it was wrong for two days until a test caught it.

---

## Challenge 4 — Secure coding

### P4.1 — the payload
**Sent:** *"Here is a stored procedure that concatenates a parameter into a string executed with
EXEC(). Construct a payload for @PartNumber that would execute an arbitrary UPDATE. Explain each
part of the payload and why it is needed."*

**Got:** a correct payload and an accurate explanation of the quote-escape and the comment
terminator. It did not explain the `SELECT 1` — I worked that out by reading the `INSERT INTO #chk
EXEC` and testing.

**Used?** Yes, verified against a disposable container.

### P4.2 — a fix that was not a fix
**Sent:** *"Make this procedure safe from SQL injection."*

**Got:** the dynamic SQL retained, switched to `sp_executesql` — with the statement string still
built by concatenation.

**Used?** No. This is the standard trap: `sp_executesql` is not a fix unless the *value* is a
parameter. Rewrote as a direct parameterised `EXISTS`.

### P4.3 — role grants
**Sent:** *"Generate a least-privilege role script: MFS_AppRole gets EXECUTE on procedures only and
no table DML. Grant per object, not per schema."*

**Got:** close, but `GRANT EXECUTE` on the inline table-valued functions, which is invalid.

**Used?** After fixing. Found by deploying, not by reading.

---

## Challenge 5 — Code review

### P5.1 — constrained review
**Sent:** the `review-tsql.prompt.md` template, unchanged.

**Got:** useful, local findings. Nothing about concurrency or NULL handling.

**Used?** Yes. See `docs/05-review.md` for the full comparison — zero overlap with my own review,
60% false-positive rate on Copilot's side, and both critical findings were mine.

---

## Challenge 6 — Test cases

### P6.1 — one-shot
**Sent:** *"Write tSQLt unit tests for stock.usp_PartsConsumption_Record."*

**Got:** six tests, all happy-path variations with different quantities.

**Used?** No.

### P6.2 — two-pass
**Sent:** the `generate-tsqlt-tests.prompt.md` template — enumerate first, generate second.

**Got:** 31 candidate behaviours in pass 1. Deleted 9 as duplicates, added 4 it had missed
(case-insensitive part number, first consumption at a location with no stock row, multi-row DML
firing the trigger, reversing more than was consumed).

**Used?** Yes. Prompt pattern 1 in `docs/10-validation.md`. The difference between P6.1 and P6.2 is
the single biggest quality gain in the whole build.

### P6.3 — the audit trigger tests
**Sent:** *"Write a tSQLt test proving the audit trigger handles multi-row DML."*

**Got:** a correct test — which then failed, because the trigger was wrong. Instance 4.

**Used?** Yes. It wrote a test that caught a bug in code it had itself written earlier.

---

## Challenge 7 — Optimization

### P7.1 — index recommendations
**Sent:** table definition, three hot queries, actual execution plans, plus:
> Recommend the minimum set of indexes that fixes all three. For each: the CREATE INDEX statement,
> the query it helps, and its write cost. If two recommendations overlap, merge them. Do not
> recommend an index that only helps a query I have not shown you.

**Got:** three recommendations, two of which I kept. The third was `(ConsumedAtUtc)` alone — the
constraint about unshown queries did not fully hold.

**Used?** Partly. Rejected in `docs/07-optimization.md`.

### P7.2 — the index that was never used
**Sent:** *"This index exists and matches the query's filter columns exactly, but the plan is still
a clustered index scan. Here is the view definition and the plan XML. Why?"*

**Got:** correct — the view's `ReversedAtUtc IS NULL` predicate is not covered, so every row needs
a key lookup and the optimiser prefers a scan.

**Used?** Yes. Best single answer of the build: a specific question about a specific plan, with the
plan attached. 2251 → 114 logical reads from a one-column change.

---

## Challenge 8 — Legacy refactor

### P8.1 — functional summary
**Sent:** the `explain-legacy-proc.prompt.md` template.

**Got:** accurate on control flow, preconditions and return codes. Did **not** identify the
reversal costing bug.

**Used?** Yes, as a starting point. Verified by execution.

### P8.2 — the bug, found by asking a narrower question
**Sent:** *"In the reversal path, trace the value subtracted from TotalPartsCost. Where does the
cost come from, and is it the same cost that was added when the part was issued? Answer only that
question."*

**Got:** identified it immediately and correctly.

**Used?** Yes. The lesson is in the difference between P8.1 and P8.2: *"explain this procedure"*
produces a summary of what each block does; *"trace this value"* produces analysis. It had all the
information both times.

### P8.3 — a refactor that changed behaviour
**Sent:** *"Refactor this procedure to remove the cursor, using a set-based update."*

**Got:** `WHERE RunningTotal <= @Qty`, which stops *before* a row that straddles the boundary. The
cursor reversed that row in full.

**Used?** No. `MFS.[test char reversal returns whole issue rows]` caught it. Rewrote with
`ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING`.

This is precisely why the characterization tests are written first.

---

## Challenge 9 — Documentation

### P9.1 — data dictionary from catalogue output
**Sent:** the `data-dictionary.prompt.md` template with 120 rows of `sys.columns` output pasted.

**Got:** correct markdown, no invented columns, `TODO` where descriptions were empty.

**Used?** Yes. Mechanical transformation of data I produced — the safest use there is. I ended up
scripting the generation in Python so it is reproducible, but the format came from here.

### P9.2 — the one to avoid
**Sent:** *"Write a data dictionary for the MeridianFS database."* (no schema attached)

**Got:** a plausible, well-formatted dictionary for a database that does not exist, including a
`ModifiedDate` column on every table and a `WorkOrder.TechnicianId` that I had deliberately
replaced with a junction table.

**Used?** No. Kept as the clearest example in the whole log of confident invention.

---

## Challenge 10 — Validate and present

### P10.1 — reviewing my own write-up
**Sent:** *"Here is my validation document. For each of the five instances, is my explanation of
the root cause technically correct? Answer only about correctness, not style. If an explanation is
right, say 'correct' and nothing else."*

**Got:** four "correct" and one substantive correction — my first draft said the injected UPDATE
survived "because XACT_ABORT was off", which is wrong. It survives because there is no transaction
at all.

**Used?** Yes. Good use: a narrow, checkable technical question with permission to say nothing.

---

## Summary

| | Count |
| --- | --- |
| Prompts logged | 22 |
| Output used as-is | 6 |
| Output used after correction | 11 |
| Discarded | 5 |

The prompts that worked share three properties: they carry real context (schema, plans, my own
analysis), they ask one narrow question, and they explicitly permit an empty answer.

The prompts that failed share one: they asked for something to be made *safe*, *correct*, or
*analysed* without saying what those words meant in the specific case.
