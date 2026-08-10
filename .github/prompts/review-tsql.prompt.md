---
mode: ask
description: Review a T-SQL object against the capstone standards
---

Review the selected T-SQL object as a SQL Server specialist.

Assess **only** these five areas, in this order. Skip everything else — I am not interested in
formatting, naming style, or comment density here.

1. **Correctness under concurrency.** Walk two sessions executing this simultaneously against the
   same row. Does anything get lost, double-spent, or deadlock?
2. **Transaction and error handling.** What does the caller see for each failure mode? Is the
   rollback path deterministic? Is `XACT_STATE()` checked before rolling back?
3. **Index usability.** Any type mismatch, function on a column, or non-sargable predicate that
   makes an index unusable.
4. **Standards compliance** against `.github/copilot-instructions.md`.
5. **Behaviour at scale.** Anything that works at 10 rows and does not at 1,000,000.

For each finding give: the line, the problem, the concrete consequence, and the fix.

If a category has no findings, write "none". Do not invent a finding to fill a category.
