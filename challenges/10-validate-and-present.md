# Challenge 10 — Validate and present

**Points:** 4 · **Capstone step:** 10 · **Module:** 10

---

## Task

Validate the whole thing, then report honestly on what building it with Copilot was actually like.

### a. Validate

Full clean run, start to finish:

```bash
./starter/db/deploy.sh --reset
./starter/db/deploy.sh          # idempotency
./tools/self-check.sh           # all ten
```

Everything deploys twice. All tests pass. The scorecard reports what you expect. Fix what doesn't.

### b. Report on Copilot

The section that matters. In `docs/10-validation.md`:

- **Where Copilot was wrong** — at least 5 specific instances. What you asked, what it gave you,
  why it was wrong, how you noticed, what you did. "It sometimes hallucinated column names" is not
  an instance. "Asked for the consumption procedure, it produced a read-then-write stock decrement
  that loses updates under concurrency; caught it in Challenge 5 review; replaced with a
  conditional UPDATE and added test 11" is an instance.
- **Prompt patterns that worked** — at least 3, generalised so someone else can reuse them, with
  a before/after showing what changed when you switched.
- **Where it saved the most time** — be specific about which tasks.
- **Where it cost you time** — where the fastest route would have been to write it yourself.

### c. Present

Three slides or a five-minute recording:

1. What you built — the ERD and what the module does
2. Where Copilot got it wrong — your best two or three examples
3. What you'd tell the next person

`presentation/participant-template.pptx` in this repository is a starting point. Slides, a Loom,
a screen recording, or a PDF — all fine.

### d. Submit

`SUBMISSION.md` at the repository root, then open an issue on the upstream repository using the
**Capstone report** template.

## Deliverable

- `docs/10-validation.md`
- `SUBMISSION.md`
- Slides or a recording, linked from `SUBMISSION.md`
- An issue on the upstream repository

## Acceptance criteria

- [ ] `docs/10-validation.md` exists with all four sections
- [ ] At least 5 specific instances of Copilot being wrong, each with prompt, output, and fix
- [ ] At least 3 generalised prompt patterns
- [ ] `SUBMISSION.md` exists and links your repo, your slides, and your scorecard
- [ ] `docs/prompt-log.md` covers all ten challenges
- [ ] Full clean deploy passes twice
- [ ] Self-assessment against `rubric/SCORING.md` included in `SUBMISSION.md`
- [ ] Issue opened upstream

## Self-check

```bash
./tools/self-check.sh 10
./tools/self-check.sh            # everything, one last time
```

## Hints

<details>
<summary>SUBMISSION.md skeleton</summary>

```markdown
# Capstone Submission — <your name>

**Repository:** <url>
**Time spent:** <hours>
**Presentation:** <link>

## Scorecard
<paste the CI scorecard, or screenshot it>

## Self-assessment
| # | Challenge | Self-score | Notes |
|---|-----------|-----------|-------|

## Top 3 prompts that worked
## Top 3 places Copilot was wrong
## What I would do differently
```

</details>

<details>
<summary>On honesty</summary>

The prompt log and the "where Copilot was wrong" section are the point of the exercise. A
submission claiming Copilot got everything right is not a good submission — it means either the
work was not checked, or the checking was not recorded.

Nobody is marked down for Copilot being wrong. People are marked down for not noticing.

The most useful submissions from previous cohorts have been the ones that said "I accepted this,
it was wrong, and here is how long it took me to find out."

</details>

<details>
<summary>Writing up an instance properly</summary>

A format that works:

> **Instance 3 — invented a `sys` column that does not exist**
>
> *Asked:* "Write a query listing every foreign key column that has no supporting index."
>
> *Got:* A query joining `sys.foreign_key_columns` to `sys.indexes` on `is_fk_supporting`, which
> is not a column in any system view.
>
> *Why wrong:* Plausible name, correct shape, does not exist. It ran nowhere.
>
> *How I noticed:* Msg 207, Invalid column name.
>
> *Fix:* Wrote the `NOT EXISTS` against `sys.index_columns` with `key_ordinal = 1` myself.
>
> *Lesson:* It is most confident about system views when it is guessing. Anything referencing
> `sys.*` gets executed before it gets trusted.

Five of those beats two pages of general reflection.

</details>

<details>
<summary>Three slides, not thirty</summary>

Five minutes is roughly 500 words spoken. One diagram, two or three concrete examples, one
recommendation. Nobody needs your table list read aloud — they can read the ERD.

Lead with the most surprising thing you found. That is what the room will remember and what makes
the discussion afterwards worth having.

</details>

---

**Previous:** [09 — Documentation](09-documentation.md) ·
**Back to:** [README](../README.md)
