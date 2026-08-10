# Challenge 5 — Code review

**Points:** 8 · **Capstone step:** 5 · **Module:** 6

---

## Task

Review your own work as though someone else wrote it, and get a second opinion from Copilot.

### a. Open a pull request

Push your work to a branch and open a PR against your own `main`. Request a review from **Copilot
code review** on it.

This is not ceremony. Reviewing a diff is a different activity from reviewing a file, and Copilot
behaves differently when it can see what changed rather than what exists.

### b. Do your own review first

Before you read Copilot's comments, write your own review. Go through:

- **Standards compliance** — against `.github/copilot-instructions.md`, item by item
- **Correctness** — does each procedure do what Challenge 1 said it should
- **Concurrency** — walk the consumption path with two simultaneous callers and say what happens
- **Error handling** — what does a caller see when each failure mode fires
- **Impact analysis** — if `stock.Part.UnitCost` changed type tomorrow, what breaks? List the
  objects, not "several things".

### c. Then compare

Read Copilot's review. For each comment, decide: valid, invalid, or valid-but-trivial. Then find
the things **you** caught that it did not, and the things **it** caught that you did not.

That comparison is the deliverable. It is the most useful page in the whole capstone, because it
tells you what to use automated review for and what to keep doing yourself.

## Deliverable

`docs/05-review.md`, with these headings:

```markdown
## Self-review findings
## Copilot code review findings
## Comparison
## What I fixed
## What I deliberately did not fix
```

Under **Comparison**, a table:

| Finding | Found by me | Found by Copilot | Verdict | Severity |
| --- | --- | --- | --- | --- |

Include the PR link.

## Acceptance criteria

- [ ] `docs/05-review.md` exists with all five headings
- [ ] A pull request exists in your repository
- [ ] The PR link appears in `docs/05-review.md`
- [ ] At least 8 findings recorded across both reviews
- [ ] At least 1 finding you caught and Copilot did not
- [ ] At least 1 Copilot comment you judged invalid, with your reasoning
- [ ] **What I deliberately did not fix** is non-empty and each entry says why
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 05
```

## Hints

<details>
<summary>Requesting Copilot code review</summary>

On the PR page, open the **Reviewers** panel and pick **Copilot**. It comments inline within a
minute or two. Push a fix and re-request to see whether the comment clears.

If your repository is private and the option is missing, note that in `docs/05-review.md` and use
`/review` in Copilot Chat over the diff instead — say which you used. You will not lose marks for
the platform not offering it.

</details>

<details>
<summary>Getting a review that is not just "consider adding comments"</summary>

Generic prompts get generic answers. Constrain the lens:

> Review the attached stored procedure as a SQL Server specialist. Assess only these five things,
> in this order, and skip anything else:
>
> 1. Correctness under concurrent execution by two sessions for the same part and location
> 2. Transaction and error-handling correctness, including what the caller sees on each failure
> 3. Whether any index will be unusable because of a type mismatch or a function on a column
> 4. Compliance with the attached copilot-instructions.md
> 5. Anything that would behave differently at 1 million rows than at 10
>
> For each finding: the line, the problem, the concrete consequence, and the fix. If a category
> has no findings, say "none" — do not invent one.

That last sentence matters. Asked for five categories of feedback, a model will usually produce
five categories of feedback whether or not the problems are there.

</details>

<details>
<summary>Impact analysis</summary>

Do it properly rather than from memory:

```sql
-- everything that references a given object
SELECT DISTINCT
       OBJECT_SCHEMA_NAME(d.referencing_id) AS SchemaName
     , OBJECT_NAME(d.referencing_id)        AS ReferencingObject
     , o.type_desc
FROM sys.sql_expression_dependencies AS d
JOIN sys.objects AS o ON o.object_id = d.referencing_id
WHERE d.referenced_entity_name = 'Part';
```

Note what this misses: dynamic SQL, anything referenced only from application code, and objects
that were invalid at creation time. Say so in your write-up — knowing the limits of your tooling
is part of the analysis.

</details>

<details>
<summary>The section people leave empty</summary>

**What I deliberately did not fix** is where the marks are. Every real codebase carries known
issues that were not worth fixing now. Recording them, with a reason, is the difference between
an engineer and a linter. "Copilot flagged X; it is technically right; I am not doing it because
Y" is a complete and good answer.

</details>

---

**Previous:** [04 — Secure coding](04-secure-coding.md) ·
**Next:** [06 — Test cases](06-test-cases.md)
