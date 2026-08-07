# Presentation Outline

Markdown source of truth for both decks. Edit here first, then regenerate — the PPTX files are
built on the official GitHub brand template (Mona Sans, GitHub green palette) and the content
should not diverge from this document.

- `trainer-solution-deck.pptx` — ~19 slides, for the debrief a week after the classroom sessions
- `participant-template.pptx` — 5 slides, the starting point for Challenge 10

---

# Trainer deck — Meridian FS Capstone: reference solution

**Audience:** the cohort, a week after they submitted.
**Length:** 35–40 minutes plus discussion.
**Goal:** not to show off the solution. To make the two lessons land — where Copilot is
excellent, and where it fails silently.

---

### 1. Title

**Meridian Field Services Capstone**
Reference solution walkthrough
Module 11 · Effective Use of GitHub Copilot for the MSSQL Development Lifecycle

*Layout: Title and Subtitle*

---

### 2. Where we are

Ten modules, then one build done alone.

- Modules 1–10: technique, one topic at a time
- Module 11: all of it at once, against a requirement that fights back
- Today: what the reference solution decided, and what went wrong on the way

> **Speaker note:** Set expectations early — this is not a model answer to copy. Several decisions
> could reasonably have gone the other way, and submissions that went the other way *and said why*
> scored well.

*Layout: Title and Content*

---

### 3. The brief was deliberately broken

**Nine** contradictions and gaps, planted across three documents.

Not to be unfair. Because requirement analysis is only real work if there is something to analyse
— and because an assistant handed a contradictory brief will resolve it silently and confidently.

> **Speaker note:** Ask the room how many they found before showing the next slide. Expect three
> to five. Anyone who found eight or nine should be asked how.

*Layout: Large number & statement — the number is 9*

---

### 4. The nine

| # | The tension |
| --- | --- |
| C1 | Ops: let van stock go negative · Finance: negative stock is a data error |
| C2 | FR-17: cost at current price · Finance: cost at time of consumption |
| C3 | FR-07: complete = read-only · Support: we need a 48-hour late-entry window |
| C4 | FR-16: whole units only · Stock Control: "2.5 metres of cable" |
| C5 | FR-08: purge at 18 months · NFR-A4: retain audit 7 years |
| C6 | Returns and reversals: never specified at all |
| C7 | Multi-technician jobs: "I don't know how you'd record that" |
| C8 | Serial numbers: mentioned once, in passing |
| C9 | FR-20: "record the date" · NFR-D1: UTC timestamp |

The sample job card in Appendix A quietly violates FR-16 on line 3.

*Layout: Title and Content*

---

### 5. What a good analysis looks like

Not a resolved specification. A visible mess with decisions attached.

For each conflict: **the conflict · both sources quoted · my decision · what it costs if I'm
wrong.**

> "**C1** — Finance wins. Operations' real requirement is *never lose the record*, which is met by
> a stock adjustment path, not by a corrupt balance. **Cost if wrong:** technicians hit a hard stop
> in the field and stop recording — which is exactly the spreadsheet failure we're replacing."

That last column is the one nobody writes and the one that matters.

*Layout: Quote, or Title and Content*

---

### 6. The model

ERD — 16 tables across `ref`, `ops`, `stock`, `audit`.

Three things worth pointing at:

- **Balance *and* ledger.** `PartStock` answers "have I got one"; `StockMovement` answers "what
  touched this location in March". FR-11 asked for the first, FR-24 needs the second.
- **`audit.ChangeLog` has no foreign keys.** Deliberate. An FK would make the 18-month purge either
  fail or cascade into 7-year retention.
- **`WorkOrderTechnician`, not `WorkOrder.TechnicianId`.** Two-person jobs exist.

*Layout: Content and image — ERD from docs/02-erd.md*

---

### 7. The starter schema was also broken

Five planted defects. Most people found three.

| | Defect | Why it matters |
| --- | --- | --- |
| D1 | `UnitCost FLOAT` | 3 × 2.40 = **7.1999999999999993** |
| D2 | `Email NVARCHAR(50)` | Silent truncation |
| D3 | No index on `Technician.RegionId` | Every FK check scans |
| D4 | `RegionId` nullable | Makes FR-19 unenforceable |
| D5 | `datetime` + `GETDATE()` | Local time, 3.33 ms accuracy |

**And a sixth, in the template itself:** `IF OBJECT_ID(...) IS NOT NULL RETURN;` before a `GO`
doesn't guard the next batch. Invisible on a clean database. Only a second deploy finds it.

> **Speaker note:** The sixth is the best one. Nobody reviews their way to it.

*Layout: Title and Content*

---

### 8. Security: the legacy procedure is genuinely exploitable

```sql
@PartNumber = N'X''; UPDATE stock.Part SET UnitCost = 0.01; SELECT 1 --'
```

```
BEFORE cost=142.5
AFTER  cost=0.01
NUKED rows=15
```

Every part in the catalogue, one parameter.

*Layout: Content and image, or Two statements*

---

### 9. …and the damage survives three errors

The procedure then fails three times and reports failure to the caller.

**The UPDATE is already committed.** There is no transaction anywhere in the procedure, so every
statement autocommits as it runs.

Injection and transaction management are taught as separate topics. Here they compound: the
injection supplies the write, and the missing transaction guarantees it sticks — even though the
attack *looks* like it failed.

> **Speaker note:** This is the single best teaching moment in the exercise. Pause here.

*Layout: Two statements*

---

### 10. Code review: mine vs Copilot's

**18 findings. 8 mine, 10 Copilot's. Overlap: zero.**

|  | Mine | Copilot's |
| --- | --- | --- |
| Critical | 2 | 0 |
| Valid | 8 / 8 | 4 / 10 |
| Invalid | 0 | **6** |

Both critical findings were about **state** — three-valued logic, and transaction scope. Copilot's
valid findings were all local and mechanical, and genuinely useful.

One of its comments recommended `WITH (NOLOCK)` — with `copilot-instructions.md`, which forbids it
under a heading reading *Forbidden*, in the repository.

*Layout: Two large numbers, or Title and Content*

---

### 11. Testing: 35 tests, and the two that mattered

- 7 happy path · 13 negative · 7 security · 8 characterization

Two tests caught bugs that **nothing else would have**:

1. *"two technicians take the last unit"* → the read-then-write decrement
2. *"a technician cannot draw from another region's warehouse"* → the `NULL` logic

Both bugs were in code that had been read, reviewed, and looked correct.

**One-pass prompting gave 6 tests. Two-pass gave 31 candidate cases.**

*Layout: Title and Content*

---

### 12. Optimization: the index that was never used

`IX_PartsConsumption_TechnicianDate` existed. Matched the filter columns exactly. Plan was still a
full scan.

The view filters on `ReversedAtUtc`, which wasn't in the `INCLUDE` list. Not covering → key lookup
per row → optimiser scans instead.

**An index that is never chosen still costs on all 1.1M inserts a year. Worse than no index.**

| | Before | After |
| --- | --- | --- |
| Q1 work order parts | 2,251 reads | **21** |
| Q2 technician, 90 days | 2,251 reads | **114** |

One column added to an `INCLUDE` list.

*Layout: Two large numbers, or Title and Content*

---

### 13. Refactoring: preserve the bug

`legacy.usp_ConsumeParts_Legacy` → `legacy.usp_ConsumeParts`. 15 anti-patterns removed.

**One bug deliberately kept.** Reversal reduces the work order total using the part's *current*
cost, not the cost on the line. Wrong since 2019. Reprice between issue and reversal and the total
lands at −£80 instead of zero.

Preserved because Finance reconciles against these totals monthly. A silent correction moves
historical numbers with no audit trail — a worse outage than the bug.

Pinned by a test that asserts **both** procedures are wrong in the same direction.

> **Speaker note:** This is the point of characterization testing, and it is the thing most
> submissions got wrong — they "fixed" it without noticing they'd changed behaviour.

*Layout: Title and Content*

---

### 14. Where Copilot got it wrong — five instances

| # | What | Failed |
| --- | --- | --- |
| 1 | Read-then-write stock decrement, asked for concurrency safety | **Silently**, under load |
| 2 | `@LocTechId = @TechnicianId` is `NULL` for warehouses | **Silently, open** |
| 3 | Invented `sys.indexes.is_fk_supporting` | Immediately |
| 4 | Audit trigger assuming one row | Loudly, then silently |
| 5 | Review recommending `NOLOCK`, against its own instructions file | — |

*Layout: Title and Content*

---

### 15. The pattern

**Every serious failure was about state, not syntax.**

Isolation levels. `NULL` semantics. Multi-row trigger behaviour.

Syntax errors cost **seconds** — the error is immediate.
Semantic errors cost **hours** — and two of them failed in the direction of *looks like it works*.

> The moment generated SQL depends on what another session is doing, or on what happens when a
> value is `NULL` — stop reading and start testing.

*Layout: Quote*

---

### 16. Three prompt patterns that worked

**1. Enumerate, then generate.**
*"List the cases. Do not write code yet."* → 6 tests became 31 candidate behaviours.

**2. Grant permission to find nothing.**
*"If a category has no findings, write none. Do not invent one."* → ask for five categories, get
five findings, whether or not they exist.

**3. Forbid resolution when you want analysis.**
*"List the conflicts. Do not resolve them."* → without this, the analysis came back as a tidy
specification that had silently picked a side.

All three do the same thing: **remove the pressure to produce a complete-looking answer.**

*Layout: Three statements*

---

### 17. The scorecard

100 points, mostly machine-checked. CI never fails the build.

**The honesty gate:** no `docs/prompt-log.md`, total capped at 40.

What it can grade: deploys clean, deploys twice, FK indexes, type violations, test pass rate,
static scans, logical reads.

What it **cannot** grade: whether your decisions were any good. C1 is the riskiest call in the
reference solution and it scores full marks.

*Layout: Title and Content*

---

### 18. Common submission mistakes

- Resolving a conflict without noticing it was one
- An "Assumptions" section with no cost attached
- Tests that only cover the happy path
- Fixing the legacy costing bug — silently
- `docs/10-validation.md` saying Copilot got everything right
- Optimising without a "before" measurement
- Deploying once and calling it idempotent

*Layout: Title and Content*

---

### 19. Takeaways

1. **Give it your analysis, not the raw requirement.** It has far less room to invent.
2. **Two passes beat one.** Review a list, not generated code.
3. **Let it return nothing.** Otherwise it fills the shape you asked for.
4. **Test state, read syntax.** Concurrency and `NULL` are where it fails silently.
5. **Nobody is marked down for Copilot being wrong. Only for not noticing.**

Next: Discussions → *Prompt patterns that worked* · *Where Copilot got it wrong*

*Layout: Thank you*

---
---

# Participant template — 5 slides

Starting point for Challenge 10. Five minutes ≈ 500 spoken words. One diagram, two or three
concrete examples, one recommendation.

### 1. Title
Your name · your repo link · your score

### 2. What I built
The ERD. Object counts. One sentence on the decision you're least sure about.

### 3. Where Copilot got it wrong
Two or three. For each: what you asked, what you got, how you noticed.
*Be specific. "It sometimes hallucinated" is not an example.*

### 4. Prompts that worked
Two or three, generalised so someone else can reuse them. Before/after if you have it.

### 5. Score, and what I'd do differently
Your scorecard. The one thing you'd change. The one thing you'd tell the next person.

> **Lead with the most surprising thing you found.** That's what the room remembers, and it's what
> makes the discussion afterwards worth having. Nobody needs your table list read aloud.
