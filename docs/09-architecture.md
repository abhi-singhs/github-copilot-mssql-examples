# 09 — Architecture

How the pieces fit together, and where each decision from `docs/01-analysis.md` actually lives.

---

## Shape

```
                    MFS_AppRole                    MFS_ReportingRole
                  EXECUTE on procs                SELECT on rpt views
                         |                                |
     +-------------------+--------------------+           |
     |                   |                    |           |
  ops.usp_*         stock.usp_*         legacy.usp_*       |
  WorkOrder_*       PartsConsumption_*  ConsumeParts       |
     |                   |                    |           |
     +---------+---------+                    |           |
               |                              |           |
       +-------+-------+                      |           |
       |               |                      |           |
   ops.*           stock.*                 legacy.*    rpt.vw_*
   WorkOrder       PartStock               (frozen)    (4 views)
   Technician      PartsConsumption            |           |
       |           StockMovement               |           |
       |               |                       |           |
       +-------+-------+                       |           |
               |                               |
          audit.ChangeLog  <-- triggers        |
          (append-only, no FKs)                |
                                        stock.Part
                                   (shared by both)
```

Three layers, and the boundary between them is a permission:

1. **Storage** — `ref`, `ops`, `stock`, `audit`. No role has direct DML on any of it.
2. **Behaviour** — procedures and functions in `ops`, `stock`, `audit`. `MFS_AppRole` gets
   `EXECUTE` here and nothing else. Ownership chaining lets these reach the tables; callers cannot.
3. **Reporting** — `rpt` views. `MFS_ReportingRole` reads these and no base table.

`legacy` sits alongside rather than underneath. It has its own tables, its own procedure, and its
own rules — including rules that contradict the new module. It shares exactly one thing with the
rest of the system: `stock.Part`.

## Where each decision lives

| # | Decision | Implementation |
| --- | --- | --- |
| C1 | Stock may not go negative | `CK_PartStock_NonNegative` in `120-stock-core.sql`; error 50115 in `usp_PartsConsumption_Record`. Tested by `[test consuming more than on-hand is rejected]` and `[test the stock balance cannot be driven negative directly]`. |
| C2 | Cost snapshotted at consumption | `PartsConsumption.UnitCostAtConsumption` plus the `PERSISTED` `LineTotal` in `140-stock-consumption.sql`. `rpt.vw_WorkOrderPartsConsumed` reads the line, never `Part.UnitCost`. Tested by `[test consumption snapshots the unit cost at the time]`. |
| C3 | COMPLETED accepts parts, CLOSED does not | `ops.ufn_WorkOrderAcceptsParts` — the single home of the rule — called by both consumption procedures. `ops.usp_WorkOrder_CloseElapsed` enforces the 48-hour bound. Tested from both sides. |
| C4 | Fractional quantity, gated per part | `QuantityConsumed DECIMAL(18,3)`, `Part.AllowsFractionalQty` set from unit of measure in `160-reference-data.sql`, checked as error 50113. Tested from both sides. |
| C5 | Purge and retention are independent | No FK from `audit.ChangeLog` to `ops.WorkOrder`; the key is stored as a value. Tested by `[test the audit trail survives a work order purge]`. |
| C6 | Returns and reversals | `usp_PartsConsumption_Reverse`, a RETURN movement at `UnitCostAtConsumption`, and `ReversedAtUtc` rather than a delete. |
| C7 | Multi-technician work orders | `ops.WorkOrderTechnician` with `UX_WorkOrderTechnician_Primary`; `PartsConsumption.TechnicianId` records who actually fitted the part. |
| C8 | Serial numbers | `Part.IsSerialised`, `PartsConsumption.SerialNumber`, error 50114. |
| C9 | UTC everywhere | `datetime2(3)` and `SYSUTCDATETIME()` throughout; `110-starter-fixes.sql` migrates the starter's `datetime`/`GETDATE()` columns. |

Every decision is enforced by a constraint or by a single named function — never by a convention
that has to be remembered. Where the rule needed another table and could not be a `CHECK`, it is a
numbered error in exactly one procedure, and there is a test that names the number.

## Consumption, end to end

`stock.usp_PartsConsumption_Record` is the path everything else supports:

1. Validate — eleven checks, all before the transaction opens, each with its own error number
2. Open a transaction, but **only if the caller has not already opened one**
3. Decrement stock with a conditional `UPDATE ... WHERE QtyOnHand >= @Quantity`, then check
   `@@ROWCOUNT` — the check and the write are one atomic statement
4. Insert the consumption line with the snapshotted cost
5. Insert the matching `StockMovement`, carrying the balance after
6. Update `WorkOrder.TotalPartsCost`
7. Commit; triggers write the audit rows inside the same transaction

Steps 3 to 6 are one unit (BR-05). The triggers fire inside it, so a rollback leaves no audit trace
of a write that never happened (NFR-A5).

**Two details that are load-bearing:**

*Validation happens before the transaction.* With `SET XACT_ABORT ON`, a `THROW` inside a
transaction dooms it. Validating first means an ordinary rejection — a discontinued part, a bad
quantity — never dooms anything, so a caller batching several calls is not punished for one
failing.

*Transactions are only rolled back by whoever started them.* An unguarded `ROLLBACK` in `CATCH`
unwinds to the outermost transaction and discards a caller's unrelated work. The `@OwnTran` flag
prevents it. This was found by the tests, not by review — see `docs/05-review.md` S2.

## Deployment

Fixed order, no manual steps (NFR-O3), all of it idempotent (NFR-M7):

```
starter/db/00-database.sql       database and base schemas
starter/db/schema/*.sql          the four starter tables, as shipped
starter/legacy/*.sql             the frozen legacy island
starter/data/seed.sql            reference and seed data
db/schema/*.sql                  100 schemas, 110 starter fixes, 120-160 model,
                                 170 index tuning, 180 extended properties
db/programmability/*.sql         200 functions, 210-250 procedures, views, triggers
db/security/*.sql                300 roles and grants
db/data/*.sql                    320 solution seed and a worked example
```

Seed data lands **before** the participant scripts so migrations in `110-starter-fixes.sql` run
against populated tables — which is what happens in production, and which is where a bad `ALTER`
actually fails.

`db/data/generate-volume.sql` is excluded from the ordinary deploy and run separately by CI and
`tools/self-check.sh`.

## Testing

35 tSQLt tests in class `MFS`, all passing, in five files:

| File | Covers |
| --- | --- |
| `200-test-class.sql` | Class, `SetUp`, and helpers |
| `210-tests-happy-path.sql` | 7 tests — the normal flow |
| `220-tests-negative.sql` | 13 tests — rejections and business rules |
| `230-tests-security.sql` | 7 tests — injection and privilege boundaries |
| `240-tests-characterization.sql` | 8 tests — legacy behavioural equivalence |

Tests run against the real schema and real seed data, relying on tSQLt's automatic per-test
transaction rollback rather than `FakeTable`. That is deliberate: `FakeTable` strips constraints,
and several of the rules under test *are* constraints. The tests would pass against a schema with
no `CHECK` constraints at all, which would make them worthless.

## Known limitations

- **Concurrency is tested by mechanism, not by race.** tSQLt cannot open two connections. The
  conditional-`UPDATE` property is asserted; a genuine two-session race is not.
- **The performance gate runs at 150,000 rows,** not the 1.1M in the FR volume table. Access paths
  are all seeks so the shape holds, but it has not been demonstrated at full scale.
- **No purge job.** C5 designs the retention boundary; the job that acts on it is assumption A6
  and is not built.
- **No stock adjustment path.** C1 rejects negative stock on the assumption that adjustments
  exist. They do not yet, which makes C1 the riskiest decision in the build.
- **`legacy` is untouched apart from the new procedure.** Its money is still `FLOAT`, its times
  are still local, and its reversal costing is still wrong on purpose.
