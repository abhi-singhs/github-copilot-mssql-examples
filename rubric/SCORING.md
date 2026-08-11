# Scoring

**100 points across the ten challenges.** Most of it is checked mechanically by
`tools/scorecard.py`, which you run yourself via `tools/self-check.sh` (or `self-check.ps1` on
Windows).

The scorecard never blocks you. It tells you where you are, not whether you are allowed to
continue — run it as often as you like.

---

## The honesty gate

`docs/prompt-log.md` must exist and contain entries for the challenges you have attempted.

**If it is missing or effectively empty, your total is capped at 40 points** regardless of how good
the code is. The scorecard says so explicitly when it applies.

This is not an arbitrary hurdle. The prompt log is the learning artifact — it is the thing that
gets reviewed, discussed at the showcase, and turned into the shared prompt-pattern library. Code
without it is not a capstone submission, it is just code.

A log entry needs the prompt you sent, roughly what came back, and whether you used it. Failed
prompts count double in usefulness. There is a template at the bottom of this page.

---

## Distribution

| # | Challenge | Points | How it's assessed |
| --- | --- | --- | --- |
| 1 | Requirement analysis | 8 | Automated structure checks + manual depth |
| 2 | Database design | 12 | Fully automated |
| 3 | SQL objects | 12 | Fully automated |
| 4 | Secure coding | 12 | Automated scan + tests, manual write-up |
| 5 | Code review | 8 | Automated structure + diff evidence, manual depth |
| 6 | Test cases | 12 | Fully automated |
| 7 | Optimization | 10 | Automated gate + manual evidence |
| 8 | Legacy refactor | 12 | Fully automated |
| 9 | Documentation | 8 | Fully automated coverage |
| 10 | Validate & present | 6 | Automated structure + manual |
| | **Total** | **100** | |

---

## Challenge 1 — Requirement analysis (8)

| Points | Criterion |
| --- | --- |
| 1 | `docs/01-analysis.md` exists with all seven required headings |
| 1 | At least 8 entities identified |
| 1 | At least 12 business rules extracted |
| 2 | At least 5 conflicts documented, each citing both sources |
| 1 | At least 3 gaps documented |
| 1 | At least 3 open questions, phrased as questions |
| 1 | Every assumption states the cost of being wrong |

> Nine conflicts and gaps are planted. Five earns full automated marks; finding more shows in the
> manual read and is worth discussing at the showcase.

## Challenge 2 — Database design (12)

| Points | Criterion |
| --- | --- |
| 3 | `db/schema/` deploys clean into an empty database |
| 2 | Second deploy also succeeds (idempotency, NFR-M7) |
| 1 | At least 8 tables |
| 2 | Every foreign key column is indexed (NFR-D4) |
| 1 | At least 4 `CHECK` constraints (NFR-D5) |
| 1 | No `FLOAT`, `REAL`, `MONEY`, or `datetime` columns (NFR-D1, D2) |
| 1 | `docs/02-erd.md` contains a Mermaid `erDiagram` |
| 1 | `docs/02-starter-defects.md` identifies at least 4 of the 5 planted defects |

## Challenge 3 — SQL objects (12)

| Points | Criterion |
| --- | --- |
| 3 | ≥4 procedures, ≥1 function, ≥1 view, ≥1 trigger, all compiling |
| 2 | `rpt.vw_WorkOrderPartsConsumed` exists with the contract columns |
| 2 | Every procedure has `SET NOCOUNT ON` |
| 2 | Every writing procedure has `TRY`/`CATCH` and `SET XACT_ABORT ON` |
| 2 | No `SELECT *`, no `NOLOCK`, no `PRINT` in any object |
| 1 | Smoke test passes end to end |

## Challenge 4 — Secure coding (12)

| Points | Criterion |
| --- | --- |
| 3 | No concatenated dynamic SQL anywhere in `db/` (NFR-S1) |
| 2 | `MFS_AppRole` exists with `EXECUTE` grants and zero table DML (NFR-S3) |
| 1 | `MFS_ReportingRole` exists with no base-table permission (NFR-S4) |
| 1 | Neither role is in `db_datareader`, `db_datawriter`, or `db_owner` |
| 2 | Audit table exists and is populated by the smoke test (NFR-A1) |
| 2 | At least 3 injection tests exist and pass |
| 1 | `docs/04-security.md` documents the exploit with real output |

## Challenge 5 — Code review (8)

| Points | Criterion |
| --- | --- |
| 2 | `docs/05-review.md` exists with all five headings |
| 2 | A `**Diff reviewed:**` line names the change set you reviewed |
| 2 | At least 8 findings recorded |
| 1 | At least 1 finding you caught that Copilot did not |
| 1 | **What I deliberately did not fix** is non-empty with reasons |

> The line is checked, not your git history — you may be working from an unzipped copy with no
> repository at all. Name the diff reproducibly anyway: it is what you talk through at the
> showcase, and "I reviewed the whole thing" is not an answer.

## Challenge 6 — Test cases (12)

| Points | Criterion |
| --- | --- |
| 2 | tSQLt class `MFS` exists and runs |
| 2 | At least 15 tests |
| 2 | At least 5 negative tests |
| 2 | At least 3 security tests |
| 3 | Pass rate — scaled: 3 points at 100%, 2 at ≥90%, 1 at ≥75%, 0 below |
| 1 | Tests pass on a second consecutive run (determinism, NFR-T2) |

> Raw test **count** is worth 2, not 4. Fifteen shallow tests are easy; the marks are in the
> negative, security and pass-rate lines, which is where a suite earns its keep.

## Challenge 7 — Optimization (10)

| Points | Criterion |
| --- | --- |
| 2 | `db/data/generate-volume.sql` exists and runs clean |
| 1 | It generates ≥100,000 rows in the main consumption table |
| 3 | `docs/07-optimization.md` has before/after logical reads **and** elapsed time for ≥3 queries |
| 1 | At least 2 execution plans captured in `docs/plans/` |
| 3 | Performance gate: `rpt.vw_WorkOrderPartsConsumed` for one work order under the threshold |

> The threshold is on **logical reads**, not wall-clock, because machine speed varies and reads
> do not. The gate is generous; a single sensible index clears it.

## Challenge 8 — Legacy refactor (12)

| Points | Criterion |
| --- | --- |
| 2 | `legacy.usp_ConsumeParts` exists with the exact contract signature |
| 4 | Characterization tests pass against **both** procedures |
| 1 | At least 4 characterization tests |
| 3 | Refactored procedure free of: dynamic SQL, `SELECT *`, `NOLOCK`, cursor, `PRINT`, scalar UDF in `WHERE` |
| 1 | Uses `TRY`/`CATCH` and an explicit transaction |
| 1 | `docs/08-refactor.md` complete, with ≥8 anti-patterns and a non-empty **Bugs preserved** |

## Challenge 9 — Documentation (8)

| Points | Criterion |
| --- | --- |
| 2 | `docs/DATA-DICTIONARY.md` exists |
| 2 | Every table in your schemas appears in it |
| 2 | Every table, view, procedure, and function has an `MS_Description` extended property |
| 1 | Every procedure and function has a header comment naming its parameters |
| 1 | `docs/09-architecture.md` links each Challenge 1 decision to its implementation |

## Challenge 10 — Validate and present (6)

| Points | Criterion |
| --- | --- |
| 1 | `docs/10-validation.md` exists with all four sections |
| 1 | At least 5 specific instances of Copilot being wrong, with prompt, output, and fix |
| 1 | At least 3 generalised prompt patterns |
| 1 | `SUBMISSION.md` exists with a filled-in self-assessment table |
| **1** | **A presentation exists and is linked from `SUBMISSION.md`** |
| **1** | **The presentation covers all three required topics** |

### The presentation requirement

The challenge is called *validate and **present***. Producing the artefact is graded, not assumed.

**What counts.** Three slides, a five-minute talk, a recording, a PDF, or a markdown file saved
into `docs/`. This exercise ships no template on purpose — the format is yours, and choosing one
that suits what you found is part of the exercise. A deck of thirty slides is not a better answer
than three.

**How it is checked.** `SUBMISSION.md` must contain a line beginning `**Presentation:**` followed
by a link — normally a relative path to a file alongside your work, since there is nowhere to host
one. The scorecard looks for exactly that, so a presentation you made but never linked scores
zero, and the skeleton's own `<link>` placeholder does not count.

When the link points at a text file, the topic check reads **that file**. When it points somewhere
external there is nothing to parse, so the check falls back to your written deliverables and the
manual read at the showcase does the real work.

**The three required topics**, assessed manually at the showcase:

1. **What you built** — the ERD and what the module does
2. **Where Copilot got it wrong** — your best two or three examples, specific enough to be useful
3. **What you'd tell the next person**

Point 2 is the one the showcase is built around. A presentation that covers only what you built
scores 1 of the 2 available.

> Five minutes is roughly 500 spoken words. One diagram, two or three concrete examples, one
> recommendation. Lead with the most surprising thing you found — that is what the room remembers,
> and it is what makes the discussion afterwards worth having.

---

## Bands

| Score | Band | Meaning |
| --- | --- | --- |
| 85–100 | Distinction | Complete, correct, well-argued. The analysis is as strong as the code. |
| 70–84 | Pass with merit | Solid build, most decisions justified, some depth missing. |
| 55–69 | Pass | It works. The thinking behind it is thinner than the implementation. |
| 40–54 | Incomplete | Substantial gaps, or code without the reasoning. |
| < 40 | Not yet | Come back to it. |

A score in the 60s with an excellent `docs/10-validation.md` is a more interesting submission than
a 90 with an empty one, and it will get more discussion at the showcase.

---

## Prompt log format

```markdown
## Challenge 3 — SQL objects

### Prompt 1 — consumption procedure, first attempt
**Sent:**
> Write a stored procedure to record parts consumption against a work order.

**Got:** A procedure with no transaction, a read-then-write stock decrement, and FLOAT for cost.

**Used?** No. Too generic — I hadn't given it the schema or pointed at the standards.

### Prompt 2 — same thing, with context
**Sent:**
> [full prompt with schema pasted, standards referenced, concurrency requirement stated]

**Got:** Correct skeleton, right types, still a read-then-write decrement.

**Used?** Yes, after replacing the decrement with a conditional UPDATE. See test 11.
```

Terse is fine. Complete matters more than polished.
