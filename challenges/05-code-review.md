# Challenge 5 — Code review

**Points:** 8 · **Capstone step:** 5 · **Module:** 6

---

## Task

Review your own work as though someone else wrote it, and get a second opinion from Copilot.

### a. Produce a diff worth reviewing

Commit your work so far, then get the change set in front of you:

```bash
git add -A && git commit -m "challenges 1-4"
git diff HEAD~1            # or a range covering the work you want reviewed
```

If you have been committing as you go, review a range instead — `git diff <first>..<last>`, or
work on a branch and diff it against your starting point.

This is not ceremony. Reviewing a diff is a different activity from reviewing a file, and Copilot
behaves differently when it can see what changed rather than what exists. That difference is the
thing you are here to observe.

### b. Do your own review first

Before you ask Copilot anything, write your own review. Go through:

- **Standards compliance** — against `.github/copilot-instructions.md`, item by item
- **Correctness** — does each procedure do what Challenge 1 said it should
- **Concurrency** — walk the consumption path with two simultaneous callers and say what happens
- **Error handling** — what does a caller see when each failure mode fires
- **Impact analysis** — if `stock.Part.UnitCost` changed type tomorrow, what breaks? List the
  objects, not "several things".

### c. Then get Copilot's

Now put the same diff through Copilot. In Copilot Chat, `/review` over the changed files, or paste
the diff and use the constrained prompt in
[`.github/prompts/review-tsql.prompt.md`](../.github/prompts/review-tsql.prompt.md).

Read its findings. For each comment, decide: valid, invalid, or valid-but-trivial. Then find the
things **you** caught that it did not, and the things **it** caught that you did not.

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

Near the top, name the change set you reviewed on a line beginning `**Diff reviewed:**` — the
command or commit range, so it is reproducible. For example:

```markdown
**Diff reviewed:** `git diff 4f2a1c9..HEAD` — 14 files, db/schema and db/programmability
```

The scorecard looks for exactly that line, so review a diff and say which one.

## Acceptance criteria

- [ ] `docs/05-review.md` exists with all five headings
- [ ] A `**Diff reviewed:**` line names the change set, reproducibly
- [ ] At least 8 findings recorded across both reviews
- [ ] At least 1 finding you caught and Copilot did not
- [ ] At least 1 Copilot comment you judged invalid, with your reasoning
- [ ] **What I deliberately did not fix** is non-empty and each entry says why
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 05
```
```powershell
.\tools\self-check.ps1 -Challenge 5
```

## Hints

<details>
<summary>Getting Copilot to review a change, not a file</summary>

The whole point of this challenge is the diff. Make sure Copilot is actually looking at one:

- `/review` in Copilot Chat with the changed files open picks up your uncommitted changes
- Otherwise, `git diff <range> > /tmp/review.diff` and attach or paste that file
- Ask explicitly: *"Review this diff. Comment only on what changed and on anything the change
  breaks — not on pre-existing code you happen to see in the context lines."*

Without that last instruction you will get a review of the whole file, which is the thing you are
trying to compare against.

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
