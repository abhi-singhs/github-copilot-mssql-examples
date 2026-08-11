# Challenge 10 — Validate and present

**Points:** 6 · **Capstone step:** 10 · **Module:** 10

---

## Task

Validate the whole thing, then report honestly on what building it with Copilot was actually like.

### a. Validate

Full clean run, start to finish:

```bash
./starter/db/deploy.sh --reset
./starter/db/deploy.sh          # idempotency
./tools/self-check.sh --deploy  # all ten
```
```powershell
.\starter\db\deploy.ps1 -Reset
.\starter\db\deploy.ps1        # idempotency
.\tools\self-check.ps1 -Deploy  # all ten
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

**Worth 2 of this challenge's 6 points.** The challenge is called *validate and present* —
producing the artefact is graded, not assumed.

Three slides or a five-minute talk, covering all three of:

1. **What you built** — the ERD and what the module does
2. **Where Copilot got it wrong** — your best two or three examples, specific enough to be useful
3. **What you'd tell the next person**

Slides, a PDF, a recording, or a markdown file — all fine. Whatever you can produce in twenty
minutes and talk over for five. This exercise ships no template on purpose: the format is yours,
and picking one that suits what you found is part of the exercise.

Markdown saved into `docs/` is the lowest-friction option and the one the reference solution uses
— it version-controls, it diffs, and nobody needs PowerPoint to read it.

**Link it from `SUBMISSION.md`** on a line beginning `**Presentation:**`, followed by a relative
path to the file, or a URL if you have somewhere to put it. The scorecard looks for exactly that,
so a presentation you made but never linked scores zero.

Topic 2 is what the showcase discussion is built around. A presentation covering only what you
built scores 1 of the 2 points.

### d. Submit

`SUBMISSION.md` at the top of your working folder, then present at the showcase session. You will
walk the room through the three topics above with your work on screen — `SUBMISSION.md` and your
scorecard are what get read alongside it.

## Deliverable

- `docs/10-validation.md`
- `SUBMISSION.md`
- A presentation — slides, a recording, or a PDF — linked from `SUBMISSION.md`
- A five-minute walkthrough at the showcase

## Acceptance criteria

- [ ] `docs/10-validation.md` exists with all four sections
- [ ] At least 5 specific instances of Copilot being wrong, each with prompt, output, and fix
- [ ] At least 3 generalised prompt patterns
- [ ] `SUBMISSION.md` exists with a filled-in self-assessment table
- [ ] **A presentation exists and is linked from `SUBMISSION.md` on a `**Presentation:**` line**
- [ ] **The presentation covers all three required topics**
- [ ] `docs/prompt-log.md` covers all ten challenges
- [ ] Full clean deploy passes twice
- [ ] Self-assessment against `rubric/SCORING.md` included in `SUBMISSION.md`
- [ ] Presented at the showcase

## Self-check

```bash
./tools/self-check.sh 10
./tools/self-check.sh            # everything, one last time
```
```powershell
.\tools\self-check.ps1 -Challenge 10
.\tools\self-check.ps1          # everything, one last time
```

## Hints

<details>
<summary>SUBMISSION.md skeleton</summary>

```markdown
# Capstone Submission — <your name>

**Time spent:** <hours>
**Presentation:** docs/10-presentation.md

## Scorecard
<paste the contents of scorecard.md, or a screenshot>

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
