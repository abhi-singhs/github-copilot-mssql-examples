# MSSQL Copilot Capstone — Meridian Field Services

**Module 11 of *Effective Use of GitHub Copilot for the MSSQL Development Lifecycle*.**

You have spent ten modules learning to use Copilot across the SQL Server development lifecycle.
This is where you do the whole thing yourself, end to end, and report back on how it actually went.

> **Get your copy:** clone this repository, or download and unzip it. Everything happens on your
> own machine — you will not push anywhere. Start with
> [`challenges/01-requirement-analysis.md`](challenges/01-requirement-analysis.md).

---

## The brief

**Meridian Field Services** is a field-maintenance contractor replacing a spreadsheet-driven parts
process with a proper SQL Server module. Technicians consume spare parts from van stock and
regional warehouses against work orders. Finance needs those parts costed correctly. Stock Control
needs to explain a £310,000 variance.

Read all three documents in [`brief/v1/`](brief/) before you write anything.

**The brief is deliberately imperfect.** It is incomplete in places and it contradicts itself in
others — the signed-off requirement says one thing, the people who actually do the work said
another. That is not a bug in the exercise, it is the first challenge. There are at least nine
genuine conflicts and gaps planted across the three documents.

Requirement analysis is only real work if there is something to analyse.

## Time budget

**4–6 hours focused, or a week part-time.**

If you are past eight hours, stop and submit what you have. A 65 with an honest write-up of where
things went wrong is a better submission than a 90 that took three days — and it gets more
discussion at the showcase.

## How it works

1. **Get your own copy** of these materials — clone or unzip, wherever you keep your work
2. Work locally with Copilot, one challenge at a time
3. Run `./tools/self-check.sh` whenever you want to know where you are: it deploys your scripts to
   a real SQL Server, runs your tests, and prints a scorecard
4. When you're done, present your work at the showcase session

The scorecard **never blocks you.** A hard failure on work in progress tells you nothing useful.
The scorecard tells you where you are.

## Getting started

```bash
# 1. Bring up SQL Server (Docker Desktop must be running)
docker compose -f starter/db/docker-compose.yml up -d

# 2. Deploy the starter database
./starter/db/deploy.sh

# 3. Confirm you're at zero
./tools/self-check.sh
```

You will also need **tSQLt** for Challenge 6. Install it once, when you get there:

```bash
./tools/install-tsqlt.sh
```

That downloads tSQLt from tsqlt.org, so do it while you have a network connection. If you are
working offline, download the release separately and point the script at it —
`./tools/install-tsqlt.sh --help` explains how.

Once you have tests written, `./tools/self-check.sh --deploy` runs the whole pipeline: deploy
twice, install tSQLt if it is missing, deploy your tests, generate volume data, then score.

**Apple Silicon:** the official SQL Server image is amd64-only. Enable **Settings → General → Use
Rosetta for x86_64/amd64 emulation** in Docker Desktop. It works, it is slower, and your absolute
timings in Challenge 7 will not meet the raw NFR targets. Report the *relative* improvement and say
why. You are not marked down for your hardware.

## The ten challenges

| # | Challenge | Points | Deliverable |
| --- | --- | --- | --- |
| [1](challenges/01-requirement-analysis.md) | Analyze the requirement | 8 | `docs/01-analysis.md` |
| [2](challenges/02-database-design.md) | Design the database | 12 | `db/schema/` + Mermaid ERD |
| [3](challenges/03-sql-development.md) | Develop SQL objects | 12 | ≥4 procs, 1 fn, 1 view, 1 trigger |
| [4](challenges/04-secure-coding.md) | Secure coding | 12 | Roles, audit, injection tests |
| [5](challenges/05-code-review.md) | Code review | 8 | `docs/05-review.md` + a reviewed diff |
| [6](challenges/06-test-cases.md) | Test cases | 12 | tSQLt class `MFS`, ≥15 tests |
| [7](challenges/07-optimization.md) | Optimize | 10 | Before/after evidence + plans |
| [8](challenges/08-refactor-legacy.md) | Refactor legacy code | 12 | `legacy.usp_ConsumeParts` |
| [9](challenges/09-documentation.md) | Documentation | 8 | `docs/DATA-DICTIONARY.md` |
| [10](challenges/10-validate-and-present.md) | Validate and present | 6 | `SUBMISSION.md` + a presentation |

Full breakdown in [`rubric/SCORING.md`](rubric/SCORING.md). The small set of names the scorecard
depends on is in [`challenges/CONTRACT.md`](challenges/CONTRACT.md) — everything else is your design.

## Rules of engagement

### You must log your prompts

`docs/prompt-log.md` records the prompts you actually used, for every challenge. **If it is missing
or empty, your total is capped at 40** regardless of how good the code is.

This is not busywork. The prompt log is the learning artifact — it is what gets reviewed, what the
showcase discussion is built on, and what becomes the cohort's shared prompt library. Log the
failures too; they are the more interesting half.

### AI output is a draft, not an answer

Everything Copilot produces here should be treated as work from a fast, confident, occasionally
wrong colleague. The capstone is deliberately built so that accepting output uncritically will cost
you marks:

- The starter schema contains defects Copilot will happily build on top of
- The legacy procedure contains anti-patterns Copilot will copy if you ask it to "write something
  similar"
- The brief contains conflicts Copilot will silently resolve for you if you let it
- At least one costing bug will survive a refactor unless you characterize the behaviour first

**Nobody is marked down for Copilot being wrong. People are marked down for not noticing.**

### Use it properly

This is not an exercise in avoiding Copilot. Use it for everything. The point is to find out where
it is excellent, where it is dangerous, and how to tell which is which before you ship.

### Ask

If a challenge is ambiguous, that may be deliberate — or it may be a bug in the exercise. Ask your
facilitator. Both outcomes are useful.

## What's in here

```
brief/v1/            the requirement, stakeholder notes, and NFRs
starter/db/          docker-compose + a partial schema you must review and extend
starter/legacy/      the frozen legacy island for Challenge 8
starter/data/        deterministic seed + a volume generator
challenges/          the ten challenges, plus CONTRACT.md
.github/             the standards you're graded against, and a reduced prompt set
rubric/SCORING.md    100 points, and how each one is earned
tools/               self-check.sh, scorecard.py, install-tsqlt.sh
```

The reference solution is **not** included. Your facilitator releases it after the showcase, so
the exercise stays honest across cohorts — and then it is genuinely worth reading, particularly
`docs/08-refactor.md`.

## Submitting

1. Run `./tools/self-check.sh --deploy` one last time and keep the `scorecard.md` it writes
2. Write `SUBMISSION.md` — your name, presentation link, self-assessment
3. Make sure `docs/prompt-log.md` covers all ten challenges
4. Present your work at the showcase session

The showcase is the submission. You walk through what you built, where Copilot got it wrong, and
what you'd tell the next person — the detail is in
[Challenge 10](challenges/10-validate-and-present.md).

## Licence

MIT. Everything here is synthetic: no customer data, no real company, no proprietary schema. Keep
it that way in your copy.
