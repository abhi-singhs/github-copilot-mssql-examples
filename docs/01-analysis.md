# 01 — Requirement Analysis

**Meridian Field Services: Work Order & Parts Consumption**
Reference solution. Sources: `brief/v1/BUSINESS-REQUIREMENT.md`, `STAKEHOLDER-NOTES.md`,
`NON-FUNCTIONALS.md`.

---

## Entities

| Entity | Purpose | Source |
| --- | --- | --- |
| Region | Operating region; owns technicians and warehouses | FR-02, workshop 4 |
| Customer | The organisation being invoiced | Implied by FR-01, out-of-scope note on invoicing |
| ServiceSite | A physical location a work order is raised against | FR-01 |
| Technician | Field engineer who executes work and consumes parts | FR-03, FR-19 |
| WorkOrder | The unit of work | FR-01 to FR-08 |
| WorkOrderStatus | Lifecycle lookup | FR-04 |
| WorkOrderTechnician | Assignment; many-to-many because of two-person jobs | Workshop 1 |
| Part | Catalogue item | FR-09, FR-13 |
| StockLocation | Warehouse or van | FR-10 |
| PartStock | On-hand balance per part per location | FR-11, FR-12 |
| PartsConsumption | One line per part consumed against a work order | FR-14 to FR-18 |
| StockMovement | Ledger of every change to a balance | Workshop 3, FR-24 |
| MovementType | Consumption, return, replenishment, adjustment, transfer | Workshop 3, BR-04 |
| AuditChangeLog | Append-only audit trail | NFR-A1 to NFR-A5 |
| WorkOrderNumberSequence | Per-region number allocation | FR-02 |

Fifteen entities. The requirement names roughly eight; the rest come from the workshops or from
rules that cannot be satisfied without them.

## Relationships

- `Region` 1 — * `Technician`; 1 — * `ServiceSite`; 1 — * `StockLocation`
- `Customer` 1 — * `ServiceSite` 1 — * `WorkOrder`
- `WorkOrder` * — * `Technician`, through `WorkOrderTechnician`, exactly one primary
- `WorkOrder` 1 — * `PartsConsumption` * — 1 `Part`
- `StockLocation` 1 — 1 `Technician` for vans, 0 for warehouses
- `Part` * — * `StockLocation`, through `PartStock`
- `StockMovement` * — 1 `Part`, `StockLocation`, `MovementType`; optionally 1 `WorkOrder` and
  1 `PartsConsumption`
- `AuditChangeLog` references nothing. Deliberately — see conflict 5.

## Business Rules

| # | Rule | Source |
| --- | --- | --- |
| R1 | A work order belongs to exactly one service site | FR-01 |
| R2 | Work order number is `WO-<region>-<6 digits>`, unique | FR-02 |
| R3 | The number sequence is per region, not global | FR-02 |
| R4 | A work order may be reassigned until it is completed | FR-03 |
| R5 | Status follows Draft → Scheduled → In Progress → Completed → Closed | FR-04 |
| R6 | Cancellation is possible from any status before Completed | FR-04 |
| R7 | A work order cannot be completed with no technician assigned | BR-01 |
| R8 | A discontinued part cannot be consumed, but its history stays visible | BR-02 |
| R9 | A consumption line cannot reference a cancelled work order | BR-03 |
| R10 | Consumption decrements the balance at the named location | FR-15 |
| R11 | Consumption is atomic: both the decrement and the line, or neither | BR-05 |
| R12 | A technician draws from their own van or a warehouse in their own region | FR-19 |
| R13 | Part numbers are case-insensitive | FR-13 |
| R14 | Replenishment adds to stock; consumption subtracts | BR-04 |
| R15 | Below the reorder point, a part appears on a replenishment report | FR-12 |
| R16 | Work order total parts cost is the sum of its lines | FR-18 |
| R17 | Serialised parts carry a serial number for warranty claims | Workshop 3 |
| R18 | Reversals return stock at the cost it left at | Workshop 3 |
| R19 | Audit is append-only and retained 7 years | NFR-A3, NFR-A4 |
| R20 | Finance reads; Finance never writes | Workshop 2 |

## Conflicts and Contradictions

| # | Conflict | Source A | Source B | My decision | Cost if wrong |
| --- | --- | --- | --- | --- | --- |
| C1 | May stock go negative? | Workshop 1, D. Marchetti: *"Never block a consumption because stock says zero. Let it go negative and we'll clean it up at the monthly count."* | Workshop 2, R. Vale: *"Stock cannot go negative... it is a data error, and it will end up in the balance sheet."* | **Finance wins.** `CK_PartStock_NonNegative`; consumption raises 50115. Operations' real requirement — never lose the record — is met by a stock adjustment path, not by a corrupt balance. | Technicians hit a hard stop in the field and stop recording, which is precisely the spreadsheet failure we are replacing. Mitigation: the adjustment path must ship in the same release, not later. |
| C2 | Cost at current price or at consumption? | FR-17: *"costed at the part's current unit cost so the work order always reflects up-to-date pricing"* | Workshop 2, R. Vale: *"You must capture the cost at the moment of consumption... otherwise every historical job silently re-prices itself"* | **Snapshot on the line.** `UnitCostAtConsumption`, with `LineTotal` persisted. FR-17 is simply wrong. | If Finance actually wanted live re-pricing, every historical total is now frozen and the change is a data migration, not a config switch. I judge this near-zero risk: FR-17 contradicts its own stated purpose. |
| C3 | Is a completed work order immutable? | FR-07: *"the work order is closed and becomes read-only. No further changes are permitted."* | Workshop 1, NW dispatcher: *"We need a window — two working days feels right — where you can still add a line to a completed job."* | **Split the state.** COMPLETED accepts parts; CLOSED does not. `usp_WorkOrder_CloseElapsed` closes after 48 hours. FR-07 conflated two states. | If Finance needs the total fixed at completion, they are reading a figure that can still move for two days. Mitigation: reporting should filter on CLOSED, and the ledger shows exactly what moved. |
| C4 | Whole units or fractional? | FR-16: *"Quantity consumed is a whole number of units. You cannot consume half a part."* | Workshop 3, P. Nkemelu: *"Cable, refrigerant... The job cards have decimals on them... that will not work for a third of my catalogue."* Also Appendix A: `CB-2200 ... 2.5 <- metres` | **`DECIMAL(18,3)`, gated per part** by `Part.AllowsFractionalQty`, derived from unit of measure. | Over-permissive: someone books 0.5 of a contactor. Mitigated by the per-part flag and test coverage on both sides. |
| C5 | Purge at 18 months or retain 7 years? | FR-08: *"Work order records are purged after 18 months"* | NFR-A4: *"Audit data is retained for 7 years"*, and the forwarded email asking whether anyone had checked | **Both, independently.** No FK from `audit.ChangeLog` to `ops.WorkOrder`; the key is stored as a value. The purge cannot cascade into the audit trail. | If legal expected the *work order* retained 7 years, the purge destroys it. Open question Q2. |
| C9 | A date, or a UTC timestamp? | FR-20: *"must record the date the parts were consumed"* | NFR-D1 and workshop 4: *"a date is not enough... I need a UTC timestamp"* | **`datetime2(3)` UTC** everywhere, via `SYSUTCDATETIME()`. Local rendering is a presentation concern. | None identified. FR-20 is under-specified rather than wrong. |

## Gaps and Unspecified Behaviour

| # | Gap | Decision | Rationale |
| --- | --- | --- | --- |
| C6 | **Returns and reversals are never specified.** Workshop 3 describes a compressor taken to site and brought back; the requirement has no path for it. | `usp_PartsConsumption_Reverse`. The line is flagged, never deleted; a RETURN movement puts stock back at `UnitCostAtConsumption`. | Deleting the line loses the fact that it happened, which is what Stock Control needs for variance. |
| C7 | **Multi-technician work orders.** *"a big chiller strip-down is a two-person task and both of them fit parts. I don't know how you'd record that."* | `WorkOrderTechnician`, many-to-many, one primary enforced by a filtered unique index. Consumption records which technician actually fitted each part. | A single `TechnicianId` makes per-technician reporting (FR-22) wrong for every two-person job. |
| C8 | **Serial numbers.** Mentioned only in passing; nobody asked for tracking. | `Part.IsSerialised` and a nullable `SerialNumber`, required when serialised, forbidden when not, quantity forced to 1. | *"you will be asked for it the moment the first warranty claim gets rejected."* The column costs nothing now and is a migration later. |
| G4 | **Movements versus balances.** FR-11 asks only for a balance. FR-24 asks for variance analysis, which a balance cannot answer. | Both: `PartStock` for the current balance, `StockMovement` for the ledger, written in the same transaction. | *"If all you store is a current on-hand number, I can't do that. I need the movements."* |
| G5 | **Emergency call-outs raised after the fact.** *"a work order can be created with a completion time in the past."* | `usp_WorkOrder_Create` accepts `@CompletedAtUtc` and opens the work order directly in COMPLETED. | Otherwise dispatch has to create, then complete, then back-date — three writes and a lie in the audit trail. |

## Assumptions

| # | Assumption | Cost if wrong |
| --- | --- | --- |
| A1 | The nightly replenishment feed can be modelled as a call to `usp_Stock_Replenish` per receipt. | If it arrives as a bulk file, the per-row procedure is too slow and needs a set-based variant. Cost: one additional procedure, no schema change. |
| A2 | Moving-average cost is maintained by the purchasing system, and we only consume the result. | If we must compute it, `stock.Part` needs cost layers and receipt history. Cost: substantial — a new table and a rewrite of replenishment. |
| A3 | Four regions today, and a technician belongs to exactly one. | Workshop 4 says technicians cross boundaries daily. If a technician needs multiple regions, `Technician.RegionId` becomes a bridge table and FR-19's check changes. Cost: moderate, and I consider this the most likely assumption to break. |
| A4 | The 48-hour window is wall-clock, not working hours. | *"two working days"* was the phrase used. Over a bank holiday weekend these differ by two days and parts get lost. Cost: low — a calendar table and a different `DATEADD`. |
| A5 | `TotalPartsCost` is worth maintaining on the work order rather than deriving it. | If contention on the header becomes the bottleneck at 2.8M lines a year, it must become derived. Cost: low, and `ufn_WorkOrderPartsCost` already computes it independently. |
| A6 | Purging work orders is out of scope for this build; only the retention *design* is required. | If the purge job is expected in this release, it is missing. Cost: one procedure. |

## Open Questions

1. **Does Finance accept that a completed work order's total can still move for 48 hours?**
   C3 resolves the conflict in Operations' favour and Finance has not seen it. If not, the window
   has to shrink to zero and we need a different answer for late card entry.
2. **Does the 18-month purge apply to work orders only, or to consumption lines too — and has
   legal confirmed the 7-year audit retention covers what they think it covers?** The forwarded
   email suggests nobody has checked.
3. **Can a technician legitimately draw stock from a neighbouring region's warehouse?** FR-19 says
   no; workshop 4 says the Midlands boundary runs through a city and this will generate support
   calls on day one. Implemented as written, and it is the first rule I expect to be asked to
   relax.
4. **Who owns a stock adjustment, and what is the approval path?** C1 rejects negative stock on the
   assumption that adjustments exist. If they do not, Operations is right and I am wrong.
5. **Should serialised parts be tracked through to the installed asset, or only recorded at
   consumption?** Warranty claims may need the former.
6. **Is "two working days" a working-day calculation?** See A4.
