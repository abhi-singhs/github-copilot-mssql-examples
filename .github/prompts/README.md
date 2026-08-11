# Prompts

Four reusable prompts. That is deliberately fewer than you had in Modules 1–10.

| File | Use it for |
| --- | --- |
| `review-tsql.prompt.md` | Challenge 5 — constrained review instead of generic feedback |
| `generate-tsqlt-tests.prompt.md` | Challenge 6 — two-pass test generation |
| `explain-legacy-proc.prompt.md` | Challenge 8 — behavioural summary before refactoring |
| `data-dictionary.prompt.md` | Challenge 9 — format catalog output without inventing |

Everything else you write yourself. Challenges 1, 2, 3, 4, 7 and 10 have no prompt file, and that
is the point — writing the prompt is the skill being assessed, and the prompts you write are the
deliverable in `docs/prompt-log.md`.

## What these four have in common

Read them as examples rather than just running them. Every one does the same four things:

1. **Assigns a role** — "as a SQL Server specialist"
2. **Constrains the scope** — an explicit list of what to assess, and permission to skip the rest
3. **Fixes the output shape** — headings, columns, ordering, so results are comparable between runs
4. **Forbids invention** — "if a category has no findings, write none", "use only what I paste",
   "do not add a column that is not in the input"

The fourth is the one people leave out, and it is the one that prevents most of the wrong answers.
A model asked for five categories of feedback will produce five categories of feedback whether or
not the problems exist. Told it may return "none", it usually will.

Two of them also split the work into passes — enumerate, then generate. Reviewing an intermediate
list is far cheaper than reviewing generated code, and the list is a good artifact for your prompt
log.

## Using them

In Copilot Chat, type `/` and pick the prompt, or reference the file directly. They assume the
relevant object is selected or attached.

Adapt them. If you improve one, say so in `docs/prompt-log.md` — improved prompts are exactly
what the showcase discussion is for.
