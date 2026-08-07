# The Brief

The capstone brief is **versioned** so the same ten challenges can be reused with a new domain for
the next cohort without rewriting the exercise.

```
brief/
└── v1/                          <- the active brief
    ├── BUSINESS-REQUIREMENT.md  # the signed-off requirement, deliberately imperfect
    ├── STAKEHOLDER-NOTES.md     # raw workshop notes that contradict it
    └── NON-FUNCTIONALS.md       # perf, security, audit, integrity targets
```

## Current brief

**v1 — Meridian Field Services: Work Order & Parts Consumption.**

A field-maintenance contractor replacing a spreadsheet-based parts consumption process with a
SQL Server module. Field technicians consume spare parts from van stock or regional warehouses
against work orders; Finance needs those parts costed correctly; Stock Control needs to explain
variance.

Read all three documents before you start. The requirement on its own is not sufficient to build
from, and it is not supposed to be.

## Why it is deliberately imperfect

Requirement analysis is the first capstone step, and it is only real work if there is something to
analyse. The brief therefore contains:

- **Direct contradictions** between the signed-off requirement and what stakeholders actually said
- **Silent gaps** — behaviour that nobody specified and that you will have to decide on
- **Statements that are simply wrong** and that a careful reader should challenge

Your job in Challenge 1 is to surface these, state the assumption you are making for each, and
record the question you would ask if the steering group were available. Resolving a conflict
silently — or letting Copilot resolve it silently — loses marks.

## Swapping the brief for a new cohort

1. Copy `v1/` to `v2/` and rewrite the three documents for the new domain.
2. Keep the *shape*: a signed-off requirement, conflicting stakeholder notes, and NFRs.
3. Keep a comparable number of planted conflicts and gaps, spread across all three documents.
4. Rewrite `starter/db/schema/` and `starter/legacy/usp_*.sql` for the new domain, preserving the
   planted schema defects and legacy anti-patterns — those are what Challenges 2, 4, and 8 hang on.
5. Update the domain-specific object names referenced in `tools/scorecard.py` and
   `challenges/*.md`.

The challenge files, rubric, CI workflow, and scorecard logic are domain-agnostic apart from those
object names, and should survive the swap with minimal edits.

## Guardrails

Everything in this brief is synthetic. There is no customer data, no real company, no proprietary
schema, and no branding. Names, volumes, and figures are invented. Keep it that way in any
derivative version.
