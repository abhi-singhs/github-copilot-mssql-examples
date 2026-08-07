"""
decks_content.py - slide content for both capstone decks.

Kept separate from tools/build-decks.py so the words can be reviewed in a diff
without the packaging machinery in the way. Mirrors presentation/OUTLINE.md;
edit the outline first, then this.

Each slide is (layout_index, {slot: text}). Slots come from PH in
build-decks.py. "\n" separates paragraphs; a leading "- " makes a bullet.
"""

L_SECTION = 7
L_QUOTE = 9
L_BIGNUM = 10
L_CONTENT = 23
L_SUBTITLE = 24
L_TWO = 25
L_THREE = 26
L_IMAGE = 29
L_THANKS = 43


TRAINER = [
    (L_SUBTITLE, {
        "header": "Module 11 · Capstone",
        "title": "Meridian Field Services Capstone",
        "body": "Reference solution walkthrough\n"
                "Effective Use of GitHub Copilot for the MSSQL Development Lifecycle",
        "notes": "Set expectations in the first minute: this is not a model answer to copy. "
                 "Several decisions could reasonably have gone the other way, and submissions "
                 "that went the other way and said why scored well.",
    }),

    (L_CONTENT, {
        "header": "Where we are",
        "title": "Ten modules of technique. Then one build, alone.",
        "body": "- Modules 1–10: one topic at a time, with the answer in the room\n"
                "- Module 11: all of it at once, against a requirement that fights back\n"
                "- Today: what the reference solution decided, and what went wrong on the way\n"
                "\n"
                "The interesting half is the second one.",
        "notes": "Keep this short. The room wants to know where they went wrong, not to hear "
                 "the course structure read back to them.",
    }),

    (L_BIGNUM, {
        "title": "9",
        "body": "contradictions and gaps, planted across three documents.",
        "notes": "Say it out loud rather than putting it on the slide: they were not planted to "
                 "be unfair. Requirement analysis is only real work if there is something to "
                 "analyse, and an assistant handed a contradictory brief will resolve it "
                 "silently and confidently.\n"
                 "Ask how many people found before advancing. Expect three to five. Anyone who "
                 "found eight or nine should be asked how — that is worth more to the room than "
                 "anything on the next slide.",
    }),

    (L_CONTENT, {
        "header": "The brief was deliberately broken",
        "title": "The nine",
        "body": "- C1  Ops: let van stock go negative  ·  Finance: negative stock is a data error\n"
                "- C2  FR-17: cost at current price  ·  Finance: cost at time of consumption\n"
                "- C3  FR-07: complete = read-only  ·  Support: we need a 48-hour late-entry window\n"
                "- C4  FR-16: whole units only  ·  Stock Control: \"2.5 metres of cable\"\n"
                "- C5  FR-08: purge at 18 months  ·  NFR-A4: retain audit for 7 years\n"
                "- C6  Returns and reversals: never specified at all\n"
                "- C7  Multi-technician jobs: \"I don't know how you'd record that\"\n"
                "- C8  Serial numbers: mentioned once, in passing\n"
                "- C9  FR-20: \"record the date\"  ·  NFR-D1: UTC timestamp\n"
                "\n"
                "The sample job card in Appendix A quietly violates FR-16 on line 3.",
        "notes": "The job card is the best one. It is printed in the requirement, and the "
                 "requirement contradicts it three lines later.",
    }),

    (L_QUOTE, {
        "title": "What a good analysis looks like",
        "body": "Cost if wrong: technicians hit a hard stop in the field and stop recording — "
                "which is exactly the spreadsheet failure we are replacing.",
        "attrib": "docs/01-analysis.md, decision C1",
        "notes": "The full row reads: C1 — Finance wins. Operations' real requirement is never "
                 "lose the record, which is met by a stock adjustment path, not by a corrupt "
                 "balance.\n"
                 "A good analysis is not a resolved specification. It is a visible mess with "
                 "decisions attached. The 'cost if wrong' column is the one nobody writes and "
                 "the one that matters — it is the difference between a decision and a guess.",
    }),

    (L_CONTENT, {
        "header": "Challenge 2",
        "title": "The model: 16 tables, and three decisions worth defending",
        "body": "- Balance and ledger. PartStock answers \"have I got one\"; StockMovement "
                "answers \"what touched this location in March\". FR-11 asked for the first; "
                "FR-24 needs the second.\n"
                "- audit.ChangeLog has no foreign keys. Deliberate — an FK makes the 18-month "
                "purge either fail or cascade into 7-year retention.\n"
                "- WorkOrderTechnician, not WorkOrder.TechnicianId. Two-person jobs exist, and a "
                "single column makes per-technician reporting wrong for every one of them.\n"
                "\n"
                "Full ERD in docs/02-erd.md.",
        "notes": "Show the ERD from docs/02-erd.md on screen here rather than reading the "
                 "table list.",
    }),

    (L_CONTENT, {
        "header": "Challenge 2",
        "title": "The starter schema was broken too. Most people found three of five.",
        "body": "- D1  UnitCost FLOAT  →  3 × 2.40 = 7.1999999999999993\n"
                "- D2  Email NVARCHAR(50)  →  silent truncation\n"
                "- D3  No index on Technician.RegionId  →  every FK check scans\n"
                "- D4  RegionId nullable  →  makes FR-19 unenforceable\n"
                "- D5  datetime + GETDATE()  →  server local time, 3.33 ms accuracy\n"
                "\n"
                "And a sixth, in the template itself: IF OBJECT_ID(...) IS NOT NULL RETURN; "
                "before a GO does not guard the next batch. Invisible on a clean database. "
                "Only a second deploy finds it.",
        "notes": "The sixth is the best one and nobody reviews their way to it. It is also the "
                 "one that most directly earns the idempotency points in the rubric.",
    }),

    (L_TWO, {
        "header": "Challenge 4",
        "title": "The legacy procedure is genuinely exploitable",
        "h1": "One parameter",
        "b1": "@PartNumber = N'X''; UPDATE stock.Part SET UnitCost = 0.01; SELECT 1 --'",
        "h2": "Whole catalogue",
        "b2": "BEFORE cost=142.5\nAFTER  cost=0.01\nNUKED rows=15",
        "notes": "Run it live if the container is up. It takes four seconds and it lands much "
                 "harder than a screenshot.",
    }),

    (L_TWO, {
        "header": "Challenge 4",
        "title": "…and the damage survives three errors",
        "h1": "What the caller sees",
        "b1": "The procedure then fails three times — two truncation errors and a NOT NULL "
              "violation — and reports failure.",
        "h2": "What actually happened",
        "b2": "The UPDATE is already committed. There is no transaction anywhere in the "
              "procedure, so every statement autocommits as it runs.",
        "notes": "PAUSE HERE. This is the single best teaching moment in the exercise. "
                 "Injection and transaction management are taught as separate topics; here they "
                 "compound. The injection supplies the write, the missing transaction guarantees "
                 "it sticks — even though the attack looks like it failed. A BEGIN TRANSACTION "
                 "would not have made it safe, but it would have rolled back this attack, and it "
                 "would have meant the failure the caller saw was the truth.",
    }),

    (L_THREE, {
        "header": "Challenge 5",
        "title": "Code review: mine vs Copilot's. Overlap: zero.",
        "h1": "18 findings",
        "b1": "8 mine, 10 Copilot's. Not one in common.",
        "h2": "2 critical",
        "b2": "Both mine. Both about state — three-valued logic, and transaction scope.",
        "h3": "6 invalid",
        "b3": "Of Copilot's 10. Including a recommendation to add NOLOCK.",
        "notes": "The NOLOCK one is worth dwelling on: copilot-instructions.md was in the "
                 "repository, and it forbids NOLOCK under a heading that literally reads "
                 "Forbidden. An instructions file shifts the distribution of what you get. It "
                 "does not constrain it.",
    }),

    (L_CONTENT, {
        "header": "Challenge 6",
        "title": "35 tests. Two of them earned the whole exercise.",
        "body": "- 7 happy path · 13 negative · 7 security · 8 characterization\n"
                "\n"
                "Two tests caught bugs that nothing else would have:\n"
                "- \"two technicians take the last unit\"  →  the read-then-write decrement\n"
                "- \"a technician cannot draw from another region's warehouse\"  →  the NULL logic\n"
                "\n"
                "Both bugs were in code that had been read, reviewed, and looked correct.\n"
                "\n"
                "One-pass prompting produced 6 tests. Two-pass produced 31 candidate cases.",
        "notes": "This is the slide that justifies the time budget. Ask who wrote a concurrency "
                 "test before writing the procedure.",
    }),

    (L_TWO, {
        "header": "Challenge 7",
        "title": "The index that existed, matched, and was never used",
        "h1": "Why",
        "b1": "The view filters on ReversedAtUtc, which was not in the INCLUDE list. Not "
              "covering → key lookup per row → the optimiser scans instead.\n"
              "An index that is never chosen still costs on all 1.1M inserts a year. "
              "Worse than no index.",
        "h2": "One column",
        "b2": "Q1 work order parts: 2,251 → 21 logical reads\n"
              "Q2 technician, 90 days: 2,251 → 114 logical reads",
        "notes": "Point out that this was found by asking a narrow question with the plan XML "
                 "attached — not by asking 'how do I make this faster'.",
    }),

    (L_CONTENT, {
        "header": "Challenge 8",
        "title": "Refactor: 15 anti-patterns removed, one bug kept",
        "body": "Reversal reduces the work order total using the part's current cost, not the "
                "cost on the line. Wrong since 2019. Reprice between issue and reversal and the "
                "total lands at −£80 instead of zero.\n"
                "\n"
                "Preserved deliberately. Finance reconciles against these totals monthly, and a "
                "silent correction moves historical numbers with no audit trail — a worse outage "
                "than the bug.\n"
                "\n"
                "Pinned by a test that asserts both procedures are wrong in the same direction.",
        "notes": "This is where most submissions went wrong: they fixed it without noticing they "
                 "had changed behaviour. Characterization testing is the discipline of pinning "
                 "behaviour first and changing it deliberately, announced, afterwards.",
    }),

    (L_CONTENT, {
        "header": "Challenge 10",
        "title": "Where Copilot got it wrong — five instances",
        "body": "- 1  Read-then-write stock decrement, asked explicitly for concurrency safety  →  failed silently, under load\n"
                "- 2  @LocTechId = @TechnicianId is NULL for warehouses  →  failed silently, and open\n"
                "- 3  Invented sys.indexes.is_fk_supporting  →  failed immediately\n"
                "- 4  Audit trigger assuming one row  →  failed loudly, then silently\n"
                "- 5  Review recommending NOLOCK, against its own instructions file\n"
                "\n"
                "Nobody is marked down for Copilot being wrong. Only for not noticing.",
        "notes": "Instance 2 is the one to dwell on: the prompt told it the column was NULL for "
                 "warehouses, and it still produced NOT(NULL OR FALSE). It fails open, so every "
                 "legitimate call succeeds and nothing looks wrong.",
    }),

    (L_QUOTE, {
        "title": "The pattern in the failures",
        "body": "The moment generated SQL depends on what another session is doing, or on what "
                "happens when a value is NULL — stop reading and start testing.",
        "attrib": "Every serious failure was about state, not syntax",
        "notes": "Syntax errors cost seconds; the error is immediate. Semantic errors — "
                 "isolation levels, NULL semantics, multi-row trigger behaviour — cost hours, "
                 "and two of the five failed in the direction of 'looks like it works'.",
    }),

    (L_THREE, {
        "header": "Challenge 10",
        "title": "Three prompt patterns that worked",
        "h1": "Enumerate, then generate",
        "b1": "\"List the cases. Do not write code yet.\"\n6 tests became 31 candidate behaviours.",
        "h2": "Permission to find nothing",
        "b2": "\"If a category has no findings, write none.\"\nAsk for five categories, get five "
              "findings — whether or not they exist.",
        "h3": "Forbid resolution",
        "b3": "\"List the conflicts. Do not resolve them.\"\nWithout this, the analysis came back "
              "as a tidy spec that had already picked a side.",
        "notes": "All three do the same thing: remove the pressure to produce a "
                 "complete-looking answer. That is the generalisable lesson.",
    }),

    (L_CONTENT, {
        "header": "The rubric",
        "title": "What the scorecard can and cannot see",
        "body": "100 points, mostly machine-checked. CI never fails the build.\n"
                "The honesty gate: no docs/prompt-log.md, total capped at 40.\n"
                "\n"
                "Can grade: deploys clean, deploys twice, FK indexes, type violations, test pass "
                "rate, static scans, logical reads.\n"
                "\n"
                "Cannot grade: whether your decisions were any good. C1 is the riskiest call in "
                "the reference solution and it scores full marks.",
        "notes": "Be honest about this. The scorecard is a progress meter, not a judgement. "
                 "The manual read at the debrief is where the analysis and the prompt log get "
                 "assessed.",
    }),

    (L_CONTENT, {
        "header": "Triage",
        "title": "Common submission mistakes",
        "body": "- Resolving a conflict without noticing it was one\n"
                "- An \"Assumptions\" section with no cost attached to any assumption\n"
                "- Tests that only cover the happy path\n"
                "- Fixing the legacy costing bug — silently\n"
                "- docs/10-validation.md saying Copilot got everything right\n"
                "- Optimising without a \"before\" measurement\n"
                "- Deploying once and calling it idempotent",
        "notes": "Present these without attribution. Several are in most submissions, including "
                 "good ones.",
    }),

    (L_CONTENT, {
        "header": "Takeaways",
        "title": "Five things to take back to real work",
        "body": "- Give it your analysis, not the raw requirement. It has far less room to invent.\n"
                "- Two passes beat one. Review a list, not generated code.\n"
                "- Let it return nothing. Otherwise it fills the shape you asked for.\n"
                "- Test state, read syntax. Concurrency and NULL are where it fails quietly.\n"
                "- Nobody is marked down for Copilot being wrong. Only for not noticing.\n"
                "\n"
                "Next: Discussions → \"Prompt patterns that worked\" and \"Where Copilot got it wrong\".",
        "notes": "Close by pointing at the Discussions categories. The shared library is the "
                 "thing that outlives the cohort.",
    }),
]


PARTICIPANT = [
    (L_SUBTITLE, {
        "header": "Meridian FS Capstone",
        "title": "[Your name]",
        "body": "[your repo link]\n[your score]\n\nDelete this template's placeholder text as you go.",
        "notes": "Five minutes is roughly 500 spoken words. One diagram, two or three concrete "
                 "examples, one recommendation. Lead with the most surprising thing you found — "
                 "that is what the room remembers.",
    }),

    (L_CONTENT, {
        "header": "1 of 4",
        "title": "What I built",
        "body": "- Your ERD (paste the image, or the Mermaid diagram rendered)\n"
                "- Object counts: tables, procedures, functions, views, triggers, tests\n"
                "- One sentence on the decision you are least sure about\n"
                "\n"
                "Do not read your table list aloud. They can see the diagram.",
        "notes": "About 60 seconds. The diagram does the work.",
    }),

    (L_CONTENT, {
        "header": "2 of 4",
        "title": "Where Copilot got it wrong",
        "body": "Two or three. For each:\n"
                "- What you asked\n"
                "- What you got\n"
                "- Why it was wrong\n"
                "- How you noticed\n"
                "\n"
                "Be specific. \"It sometimes hallucinated\" is not an example.",
        "notes": "This is the section the room will actually discuss. Spend the most time here.",
    }),

    (L_CONTENT, {
        "header": "3 of 4",
        "title": "Prompts that worked",
        "body": "Two or three, generalised so someone else can reuse them.\n"
                "\n"
                "If you have a before/after — what you got with the old prompt versus the new "
                "one — lead with that. A prompt with evidence is worth ten without.",
        "notes": "These go into the shared Discussions library afterwards.",
    }),

    (L_CONTENT, {
        "header": "4 of 4",
        "title": "Score, and what I'd do differently",
        "body": "- Your scorecard\n"
                "- Where you think the automated score is wrong, in either direction\n"
                "- The one thing you would change about your approach\n"
                "- The one thing you would tell the next person\n"
                "\n"
                "Thank you.",
        "notes": "Finish on the advice, not the score. Nobody remembers the number.",
    }),
]
