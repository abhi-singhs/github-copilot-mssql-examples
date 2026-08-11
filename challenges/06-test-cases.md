# Challenge 6 — Test cases

**Points:** 12 · **Capstone step:** 6 · **Module:** 7

---

## Task

Write a tSQLt test suite for your module. At least **15 tests**, in a test class named `MFS`
(required by the contract).

The distribution matters more than the count:

| Category | Minimum | What it covers |
| --- | --- | --- |
| Happy path | 3 | The normal flow works |
| Negative | 5 | Invalid input, missing rows, wrong state, boundary conditions |
| Security | 3 | Injection payloads, privilege boundaries |
| Concurrency | 1 | The lost-update scenario from Challenge 3 |
| Business rules | 3 | The rules you extracted in Challenge 1, especially the contested ones |

Tests must be deterministic (NFR-T2): no dependence on today's date, on identity seed values, or
on the order they run in. Use `tSQLt.FakeTable` so each test controls its own data.

**Test the decisions you made, not just the code you wrote.** If you decided stock may not go
negative, there is a test asserting a consumption that would take it negative is rejected. If you
decided it may, there is a test asserting the balance goes negative and the line is still written.
Either way the decision is pinned, and Challenge 1 becomes executable.

## Deliverable

`tests/*.sql` — numbered, `CREATE OR ALTER`, all in class `MFS`.

Install tSQLt with `./tools/install-tsqlt.sh` (or `.\tools\install-tsqlt.ps1` on Windows). Note in
your prompt log or write-up how it gets installed — a test suite nobody else can run is not much of
a test suite.

## Acceptance criteria

- [ ] tSQLt test class `MFS` exists
- [ ] At least 15 tests
- [ ] At least 5 negative tests (names containing `fail`, `invalid`, `reject`, `error`, or `negative`)
- [ ] At least 3 security tests (names containing `injection`, `security`, `permission`, or `privilege`)
- [ ] `tSQLt.Run 'MFS'` completes with a pass rate of 100%
- [ ] Tests pass when run twice in a row
- [ ] Prompts logged in `docs/prompt-log.md`

## Self-check

```bash
./tools/self-check.sh 06
```
```powershell
.\tools\self-check.ps1 -Challenge 6
```

## Hints

<details>
<summary>Installing tSQLt</summary>

```bash
./tools/install-tsqlt.sh          # bash
.\tools\install-tsqlt.ps1         # PowerShell
```

That does the whole thing: enables CLR, marks the database trustworthy, downloads tSQLt from
tsqlt.org and installs it. It is idempotent — running it again when tSQLt is already there is a
no-op. Offline? `./tools/install-tsqlt.sh --help`, or `Get-Help .\tools\install-tsqlt.ps1`,
explains how to point it at a copy you already have.

Under the covers it needs CLR enabled and the database marked trustworthy:

```sql
EXEC sp_configure 'show advanced options', 1; RECONFIGURE;
EXEC sp_configure 'clr enabled', 1;           RECONFIGURE;
EXEC sp_configure 'clr strict security', 0;   RECONFIGURE;
ALTER DATABASE MeridianFS SET TRUSTWORTHY ON;
```

tSQLt is downloaded rather than committed — this repository does not redistribute it.

`clr strict security` off and `TRUSTWORTHY ON` are acceptable on a disposable test container and
are **not** acceptable in production. Worth a sentence in your validation write-up.

</details>

<details>
<summary>Test skeleton</summary>

```sql
CREATE OR ALTER PROCEDURE MFS.[test consuming more than on-hand is rejected]
AS
BEGIN
    EXEC tSQLt.FakeTable @TableName = 'stock.PartStock';
    EXEC tSQLt.FakeTable @TableName = 'stock.PartsConsumption';

    INSERT INTO stock.PartStock (PartId, LocationId, QtyOnHand) VALUES (1, 1, 2);

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50010;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = 1, @PartId = 1, @LocationId = 1
        , @Quantity = 5, @RecordedBy = N'test';
END
```

`tSQLt.FakeTable` drops the constraints too, which is usually what you want in a unit test and
occasionally hides a bug. If a rule is enforced by a `CHECK` constraint, `FakeTable` will disable
it — test that rule against the real table instead, in its own test.

</details>

<details>
<summary>Testing concurrency in a single session</summary>

You cannot open two real connections from inside tSQLt. Two options:

**Test the mechanism, not the race.** If you used a conditional `UPDATE ... WHERE QtyOnHand >= @n`,
assert that the statement affects zero rows when the balance is too low, and that the procedure
raises on `@@ROWCOUNT = 0`. That is the property that makes it safe.

**Test it for real, outside tSQLt.** A separate script that opens two sessions and interleaves
them deterministically, run manually and captured in `docs/07-optimization.md` or
`docs/10-validation.md`. More convincing, more effort.

Either is acceptable. Say which you did.

</details>

<details>
<summary>Prompting for tests that are worth having</summary>

Asking for "unit tests for this procedure" gets you five happy-path tests with different numbers
in them. Ask for the cases instead:

> Here is a stored procedure and its schema. Before writing any code, list the distinct behaviours
> that could be tested — every input validation, every business rule, every failure mode, every
> boundary. Group them as happy path, negative, security, and concurrency. Do not write tests yet.

Review that list, delete the duplicates, add what it missed, then:

> Write tSQLt tests for cases 3, 7, 9 and 14 from that list. One procedure per test, in class MFS,
> using tSQLt.FakeTable for isolation and tSQLt.ExpectException for the failure cases. Test names
> should describe the behaviour in plain English.

Two passes produce a noticeably better suite than one, and the intermediate list is a good thing
to paste into your prompt log.

</details>

<details>
<summary>Cases that are easy to miss</summary>

- Quantity of zero, and negative quantity
- A part that is discontinued (BR-02)
- A work order that is cancelled (BR-03)
- A technician drawing from a location that is not theirs (FR-19)
- Multi-row DML firing your audit trigger
- The very first consumption against a location with no stock row at all
- A part number differing only in case (FR-13)
- Reversing more than was ever consumed

</details>

---

**Previous:** [05 — Code review](05-code-review.md) ·
**Next:** [07 — Optimize](07-optimization.md)
