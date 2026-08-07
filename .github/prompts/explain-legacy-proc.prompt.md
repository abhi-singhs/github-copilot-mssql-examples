---
mode: ask
description: Behavioural summary of a legacy procedure, before refactoring it
---

Explain what the selected stored procedure **does**. Not what it should do, and not how it could
be improved — I will ask for that separately.

Structure your answer as:

1. **Inputs** — each parameter and what it actually controls
2. **Preconditions** — each check performed, in order, and exactly what happens when it fails
   (return code, error raised, side effects already committed at that point)
3. **Effects** — every table it writes to, in order, and what it writes
4. **Return codes** — each one and what causes it
5. **Surprising behaviour** — anywhere the effect differs from what a naive reading suggests

Pay particular attention to *cumulative* effects: running totals, and what state is left behind
when a loop exits early or an error fires partway through.

Do not suggest improvements. Do not describe the intended behaviour. Describe the code as written.
