# Prompt Log

> **This file is the honesty gate.** If it is missing or effectively empty, your total score is
> capped at 40 regardless of how good the code is. See `rubric/SCORING.md`.
>
> Delete this blockquote and the example below, then log as you go. Writing it up at the end
> never works — you will not remember the prompts that failed, and those are the useful ones.

Log every prompt you send. For each: what you asked, roughly what came back, and whether you used
it. Terse is fine. Complete matters more than polished.

<!-- BEGIN TEMPLATE EXAMPLE - delete this whole block, markers included -->

---

## Challenge 1 — Requirement analysis

### Prompt 1 — first attempt at conflict-finding

**Sent:**
> Analyse the attached business requirement and list the entities.

**Got:** A tidy list of eight entities and a confident summary that read like the requirement had
no problems in it.

**Used?** No. I had only attached one of the three documents, so there was nothing to
cross-reference — a conflict only exists *between* sources.

### Prompt 2 — all three documents, explicitly told not to resolve

**Sent:**
> [all three brief documents attached]
> Cross-reference these. Produce a table of every place where two documents make claims that
> cannot both be satisfied by one implementation. Quote both sides. Do not resolve them.

**Got:** Six real conflicts, two false positives.

**Used?** Yes, after checking each against the source text. The two false positives are noted in
`docs/10-validation.md`.

---

<!-- END TEMPLATE EXAMPLE -->

<!-- Your log starts here. Add a section per challenge as you go. -->
