# Challenge 1 — Analyze the requirement

**Points:** 8 · **Capstone step:** 1 · **Module:** 3

---

## Task

Read all three brief documents, then produce a technical analysis of what you have actually been
asked to build.

- `brief/v1/BUSINESS-REQUIREMENT.md`
- `brief/v1/STAKEHOLDER-NOTES.md`
- `brief/v1/NON-FUNCTIONALS.md`

The requirement is signed off. It is also incomplete, and in several places it directly
contradicts what stakeholders said in workshops. Both things are true at once, which is normal.

Your analysis must:

1. **Identify the entities** and the relationships between them
2. **Extract the business rules**, including the ones stated implicitly or only in the notes
3. **Find the conflicts** — places where two sources disagree
4. **Find the gaps** — behaviour nobody specified
5. **State an assumption** for each conflict and gap, and say what it costs you if the assumption
   is wrong
6. **Write the open questions** you would put to the steering group

The point is not to produce a resolved, tidy specification. It is to make the mess visible and
then make a defensible call on each piece of it.

> There are **at least nine** genuine conflicts or gaps planted across the three documents. If you
> find three, you have not looked hard enough. If you find fifteen, some of them are probably
> not real — say which ones you are unsure about.

## Deliverable

`docs/01-analysis.md`, containing these headings exactly:

```markdown
## Entities
## Relationships
## Business Rules
## Conflicts and Contradictions
## Gaps and Unspecified Behaviour
## Assumptions
## Open Questions
```

Under **Conflicts and Contradictions**, use a table:

| # | Conflict | Source A | Source B | My decision | Cost if wrong |
| --- | --- | --- | --- | --- | --- |

## Acceptance criteria

- [ ] `docs/01-analysis.md` exists
- [ ] All seven required headings are present
- [ ] At least 8 entities identified
- [ ] At least 12 business rules extracted
- [ ] At least 5 conflicts documented, each citing both sources
- [ ] At least 3 gaps documented
- [ ] At least 3 open questions, phrased as questions
- [ ] Every assumption states what it costs if it turns out to be wrong
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 01
```
```powershell
.\tools\self-check.ps1 -Challenge 1
```

## Hints

<details>
<summary>How to get Copilot to do the boring half of this well</summary>

Attach all three brief documents to the chat context at once. Analysing them one at a time is
what causes Copilot to miss the conflicts — a conflict only exists *between* two documents.

A prompt shape that works:

> You are a database architect reviewing a requirement package for build readiness. I have
> attached three documents: a signed-off business requirement, raw stakeholder workshop notes,
> and a set of non-functional requirements.
>
> Cross-reference them. Produce a table of every place where two documents make claims that
> cannot both be satisfied by a single implementation. For each row give: the conflict, an exact
> quotation from source A, an exact quotation from source B, and why they are incompatible.
>
> Do not resolve the conflicts. Do not suggest which side is right. List them only.

The "do not resolve" instruction matters. Left to itself, Copilot will pick a side and write a
confident specification that hides the problem — which is exactly the failure mode this challenge
is about.

</details>

<details>
<summary>Places worth looking</summary>

- Anywhere Operations and Finance both had an opinion
- Anywhere the requirement uses an absolute — "always", "never", "once … then"
- The units of measure in the seed data versus what FR-16 says about quantity
- The retention numbers
- The sample job card in Appendix A of the requirement, line by line, against the rules
- The "Open items" section of the requirement — some of those are not as open as it claims
- Anything Stock Control said, since Stock Control was not consulted before sign-off

</details>

<details>
<summary>What a weak answer looks like</summary>

A restatement of the requirement in bullet points, with an "Assumptions" section containing
things like "assume standard auditing" and "assume normal performance". That is a summary, not an
analysis, and it is what you get if you paste the requirement into Copilot and ask it to
"analyse this".

A strong answer names a specific conflict, quotes both sides, picks one, and explains what breaks
if the pick is wrong.

</details>

---

**Next:** [02 — Design the database](02-database-design.md)
