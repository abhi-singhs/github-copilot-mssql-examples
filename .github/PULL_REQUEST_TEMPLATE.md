## What this changes

<!-- Which challenge(s), and what you built. -->

## Challenge

- [ ] 01 Requirement analysis
- [ ] 02 Database design
- [ ] 03 SQL objects
- [ ] 04 Secure coding
- [ ] 05 Code review
- [ ] 06 Test cases
- [ ] 07 Optimization
- [ ] 08 Legacy refactor
- [ ] 09 Documentation
- [ ] 10 Validate and present

## Decisions

<!--
Any requirement conflict you resolved here, and which way you went.
If this PR implements a Challenge 1 decision, link to it.
-->

## Checklist

- [ ] Deploys clean into an empty database
- [ ] Deploys a **second** time without error (NFR-M7)
- [ ] `tSQLt.Run 'MFS'` passes
- [ ] No `SELECT *`, `NOLOCK`, `PRINT`, or concatenated dynamic SQL
- [ ] New objects have an `MS_Description` extended property
- [ ] Prompts logged in `docs/prompt-log.md`

## For the reviewer

<!--
Requesting Copilot code review? Say what you want it to look at.
The most useful thing to flag is anything you are unsure about - concurrency,
a type choice, an index you are not certain earns its write cost.
-->
