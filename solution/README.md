# Reference solution

**Empty on purpose.**

The reference solution lives on the `solution` branch, not on `main`, so that the template stays
honest when it is reused with the next cohort.

```bash
git fetch origin solution
git switch solution
```

## Please don't look yet

Everything in this exercise is designed around you making the decisions yourself. Reading the
solution first turns a capstone into a transcription task, and the debrief conversation — which is
the actual point — has nothing to work with.

Afterwards it is genuinely worth reading, especially:

- `docs/01-analysis.md` — how the nine planted conflicts were resolved, and what each decision cost
- `docs/08-refactor.md` — the costing bug that was deliberately preserved, and why
- `docs/10-validation.md` — where Copilot got it wrong while building the reference solution

## It is not the only right answer

The reference solution makes specific calls on the contested requirements — negative stock, cost
snapshotting, fractional quantities, the 48-hour window. Several of those could reasonably go the
other way.

A submission that decided differently and *said why* is not wrong. A submission that decided
differently and did not notice there was a decision to make is a different matter.
