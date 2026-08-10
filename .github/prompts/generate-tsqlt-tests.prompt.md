---
mode: agent
description: Two-pass tSQLt test generation - enumerate cases first, then write them
---

We are writing tSQLt tests for the selected object. Work in two passes.

**Pass 1 — enumerate. Do not write any code yet.**

List the distinct behaviours that could be tested. Cover every input validation, every business
rule, every failure mode, and every boundary condition. Group them as:

- Happy path
- Negative
- Security
- Concurrency
- Business rules

Number them. Be exhaustive rather than tidy — I will delete the ones I do not want.

**Pass 2 — write. Only after I tell you which numbers.**

For the cases I pick, write tSQLt tests:

- Test class `MFS`
- One procedure per test, `CREATE OR ALTER`
- `tSQLt.FakeTable` for isolation; note in a comment where faking a table also disables a `CHECK`
  constraint the test depends on
- `tSQLt.ExpectException` with the specific error number for failure cases
- Test names describe the behaviour in plain English, in square brackets
- Deterministic: no `GETDATE()`, no reliance on identity values or execution order
