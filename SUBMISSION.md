# Capstone Submission — Reference Solution

**Repository:** https://github.com/abhi-singhs/github-copilot-mssql-examples (branch `solution`)
**Time spent:** ~6 hours
**Presentation:** [`presentation/trainer-solution-deck.pptx`](presentation/trainer-solution-deck.pptx)

This is the **reference solution** for the Meridian Field Services capstone, kept on the
`solution` branch so `main` stays honest across cohorts.

---

## Scorecard

```
# Capstone Scorecard

## 100 / 100 — Distinction

| # | Challenge            | Score   |
|---|----------------------|---------|
| 1 | Requirement analysis | 8 / 8   |
| 2 | Database design      | 12 / 12 |
| 3 | SQL objects          | 12 / 12 |
| 4 | Secure coding        | 12 / 12 |
| 5 | Code review          | 8 / 8   |
| 6 | Test cases           | 14 / 14 |
| 7 | Optimization         | 10 / 10 |
| 8 | Legacy refactor      | 12 / 12 |
| 9 | Documentation        | 8 / 8   |
| 10| Validate and present | 4 / 4   |
|   | Total                | 100/100 |
```

## What was built

| | |
| --- | --- |
| Tables | 16 across `ref`, `ops`, `stock`, `audit` |
| Procedures | 9 |
| Functions | 3 (one scalar, two inline TVF) |
| Views | 4 |
| Triggers | 3 |
| tSQLt tests | 35, all passing, twice consecutively |
| Documentation coverage | 100% of objects carry `MS_Description` |
| Performance gate | 21 logical reads against a 400 limit |

## Self-assessment

| # | Challenge | Self-score | Notes |
| --- | --- | --- | --- |
| 1 | Requirement analysis | 8/8 | All nine planted conflicts and gaps found, each with an assumption and a cost. |
| 2 | Database design | 12/12 | Five starter defects found; a sixth (the non-idempotent guard) found by deploying twice. |
| 3 | SQL objects | 12/12 | The concurrency-safe decrement is the part worth reading. |
| 4 | Secure coding | 12/12 | The exploit is demonstrated with real captured output, including why it commits. |
| 5 | Code review | 8/8 | Zero overlap between my findings and Copilot's; 60% false-positive rate on its side. |
| 6 | Test cases | 14/14 | 35 tests. Two of them caught bugs nothing else would have. |
| 7 | Optimization | 10/10 | The interesting finding is an index that existed and was never used. |
| 8 | Legacy refactor | 12/12 | Costing bug preserved deliberately and pinned by a test. |
| 9 | Documentation | 8/8 | Dictionary generated from the catalogue, not written by hand. |
| 10 | Validate and present | 4/4 | Five instances, three patterns. |

**Where the automated score flatters this submission:** Challenge 1 is graded on structure —
headings present, five conflicts, three gaps. It cannot tell whether the *decisions* are any good.
Decision C1 (no negative stock) is the riskiest call in the build and depends on a stock adjustment
process that does not exist yet. A scorecard cannot see that; a reviewer should.

**Where it undersells it:** nothing. If anything the perf gate is too generous — 400 logical reads
is cleared by a single index, and a participant who indexed badly would still pass.

## Top 3 prompts that worked

1. **Enumerate, then generate.** Ask for the *list* of cases before any code. One pass gave 6
   happy-path tests; two passes gave 31 candidate behaviours and a 35-test suite. Reviewing a list
   is far cheaper than reviewing generated code.

2. **Grant permission to find nothing.** *"If a category has no findings, write none. Do not invent
   a finding to fill a category."* Asked for five categories of review, it will return five
   findings whether or not they exist. Told it may return nothing, the remainder is worth reading.

3. **Forbid resolution when you want analysis.** *"List the conflicts. Do not resolve them. Do not
   suggest which side is right."* Without this, the requirement analysis came back as a tidy
   specification that had silently picked a side on negative stock — the single most important
   thing in the brief, smoothed away.

## Top 3 places Copilot was wrong

1. **A stock decrement that loses updates.** Asked explicitly for concurrency safety, it produced
   read-then-write inside a transaction. Under `READ COMMITTED` two sessions both pass the check
   and both decrement. It looks correct, and the comment confidently explained why it was safe.

2. **Three-valued logic in a permission check.** `@LocTechId = @TechnicianId` is `NULL` for
   warehouses, so `NOT(NULL OR FALSE)` never fired and the FR-19 rule silently passed for every
   warehouse in every region. The prompt had told it the column was NULL for warehouses. It failed
   **open**, which is the worst way to fail.

3. **A code review recommending `WITH (NOLOCK)`** on financial reporting views — with
   `.github/copilot-instructions.md`, which forbids `NOLOCK` under a heading reading *Forbidden*,
   sitting in the repository. Six of its ten review comments were invalid.

Full detail in [`docs/10-validation.md`](docs/10-validation.md).

## What I would do differently

- **Write the concurrency test before the procedure.** Instance 1 survived two prompts and a read.
  The test would have killed it in a minute.
- **Test `NULL` paths first, not last.** Both silent failures were `NULL`-semantics bugs. They are
  now the first thing I look for in generated SQL.
- **Ask narrow questions of legacy code.** *"Explain this procedure"* produced a summary and missed
  the costing bug. *"Trace the value subtracted from TotalPartsCost — is it the same cost that was
  added?"* found it immediately, from the same input.
- **Build the stock adjustment path.** Decision C1 rejects negative stock on the assumption that
  adjustments exist. They do not. If Operations gets a hard stop in the field with no way to
  correct the balance, they will stop recording — which is the exact failure this project is
  replacing.

## Notes for the next cohort

The two bugs that mattered were both found by tests, neither by review, and both failed silently.
Every serious failure in this build was about **state** — isolation levels, `NULL` semantics,
multi-row trigger behaviour — never about syntax. Syntax errors cost seconds. Semantic errors cost
hours.

The rule worth handing on: **the moment generated SQL depends on what another session is doing, or
on what happens when a value is `NULL`, stop reading and start testing.**
