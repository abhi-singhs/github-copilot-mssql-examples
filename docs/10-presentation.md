# Presentation — Meridian FS Capstone

Challenge 10c. Three slides, five minutes.

Markdown rather than a deck: it version-controls, it diffs, and nobody needs PowerPoint to read
it. Render it with any markdown presenter, or just talk over it. The rubric does not care about
the format — only that a presentation exists, is linked from `SUBMISSION.md`, and covers the
three required topics.

---

## Slide 1 — What I built

**Meridian Field Services: Work Order & Parts Consumption.** 16 tables, 9 procedures, 3 functions,
4 views, 3 triggers, 35 tSQLt tests.

Three design decisions worth defending:

- **Balance *and* ledger.** `PartStock` answers "have I got one"; `StockMovement` answers "what
  touched this location in March". FR-11 asked for the first; FR-24 needs the second.
- **Cost snapshotted on the consumption line.** FR-17 said current price; Finance said cost at
  time of consumption. Finance was right — current-price costing silently re-prices every
  historical job whenever purchasing renegotiates.
- **`audit.ChangeLog` has no foreign keys.** Deliberate. An FK makes the 18-month work order purge
  either fail or cascade into 7-year audit retention.

ERD in [`02-erd.md`](02-erd.md). Nine planted requirement conflicts and how each was resolved in
[`01-analysis.md`](01-analysis.md).

> **Say out loud:** the decision I'm least sure about is C1 — no negative stock. It assumes a stock
> adjustment process that doesn't exist yet. If Operations gets a hard stop in the field with no
> way to correct the balance, they'll stop recording, which is the exact failure we're replacing.

---

## Slide 2 — Where Copilot got it wrong

Five instances in [`10-validation.md`](10-validation.md). The two that mattered:

**A stock decrement that loses updates.** Asked explicitly for concurrency safety. Got
read-then-write inside a transaction — which looks correct, and under `READ COMMITTED` lets two
sessions both pass the check and both decrement. Caught while writing the test list, not by
reading the code.

**A permission check that failed open.** `@LocTechId = @TechnicianId` is `NULL` for warehouses, so
`NULL OR FALSE` is `NULL`, and `IF NOT NULL` never fires. The FR-19 rule silently passed for every
warehouse in every region. The prompt had *told it* the column was NULL for warehouses.

Both were in code that had been read, reviewed, and looked fine. Both were caught by tests.

**The pattern:** every serious failure was about *state*, not syntax — isolation levels, `NULL`
semantics, multi-row trigger behaviour. Syntax errors cost seconds because the error is immediate.
These cost hours, and two of them failed in the direction of *looks like it works*.

---

## Slide 3 — What I'd tell the next person

**The moment generated SQL depends on what another session is doing, or on what happens when a
value is `NULL` — stop reading and start testing.** Those two categories account for every real
defect in this build.

Three prompt patterns that earned their keep:

1. **Enumerate, then generate.** "List the cases. Do not write code yet." Six tests became 31
   candidate behaviours.
2. **Grant permission to find nothing.** "If a category has no findings, write none." Otherwise it
   fills the shape you asked for.
3. **Forbid resolution when you want analysis.** "List the conflicts. Do not resolve them."
   Without this, the requirement analysis came back as a tidy specification that had already
   picked a side on negative stock — the most important thing in the brief, smoothed away.

All three do the same thing: remove the pressure to produce a complete-looking answer.

> **Close on this:** nobody is marked down for Copilot being wrong. Only for not noticing.
