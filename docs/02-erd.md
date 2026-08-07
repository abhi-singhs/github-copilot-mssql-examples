# 02 — Entity Relationship Diagram

```mermaid
erDiagram
    Region ||--o{ Technician : employs
    Region ||--o{ ServiceSite : contains
    Region ||--o{ StockLocation : contains
    Region ||--|| WorkOrderNumberSequence : "allocates numbers for"

    Customer ||--o{ ServiceSite : owns
    ServiceSite ||--o{ WorkOrder : "is serviced by"

    WorkOrderStatus ||--o{ WorkOrder : classifies
    WorkOrder ||--o{ WorkOrderTechnician : "is worked by"
    Technician ||--o{ WorkOrderTechnician : "works on"

    Technician ||--o| StockLocation : drives
    LocationType ||--o{ StockLocation : classifies

    Part ||--o{ PartStock : "is held as"
    StockLocation ||--o{ PartStock : holds

    WorkOrder ||--o{ PartsConsumption : consumes
    Part ||--o{ PartsConsumption : "is consumed as"
    StockLocation ||--o{ PartsConsumption : "supplies"
    Technician ||--o{ PartsConsumption : fits

    Part ||--o{ StockMovement : moves
    StockLocation ||--o{ StockMovement : "is moved at"
    MovementType ||--o{ StockMovement : classifies
    WorkOrder ||--o{ StockMovement : "is attributed to"
    PartsConsumption ||--o{ StockMovement : "is evidenced by"

    Region {
        int RegionId PK
        char RegionCode UK
        nvarchar RegionName
        bit IsActive
    }
    Technician {
        int TechnicianId PK
        varchar EmployeeCode UK
        nvarchar FirstName
        nvarchar LastName
        nvarchar Email
        int RegionId FK
        date HireDate
        bit IsActive
    }
    Customer {
        int CustomerId PK
        varchar CustomerCode UK
        nvarchar CustomerName
        bit IsActive
    }
    ServiceSite {
        int SiteId PK
        varchar SiteCode UK
        nvarchar SiteName
        int CustomerId FK
        int RegionId FK
    }
    WorkOrderStatus {
        tinyint WorkOrderStatusId PK
        varchar StatusCode UK
        nvarchar StatusName
        bit IsTerminal
    }
    WorkOrder {
        int WorkOrderId PK
        varchar WorkOrderNumber UK
        int SiteId FK
        tinyint WorkOrderStatusId FK
        varchar Priority
        datetime2 ScheduledStartUtc
        datetime2 ActualStartUtc
        datetime2 CompletedAtUtc
        datetime2 ClosedAtUtc
        decimal TotalPartsCost
        rowversion RowVersion
    }
    WorkOrderTechnician {
        int WorkOrderId PK,FK
        int TechnicianId PK,FK
        bit IsPrimary
        datetime2 AssignedAtUtc
    }
    WorkOrderNumberSequence {
        int RegionId PK,FK
        int NextValue
    }
    LocationType {
        tinyint LocationTypeId PK
        varchar TypeCode UK
    }
    StockLocation {
        int LocationId PK
        varchar LocationCode UK
        nvarchar LocationName
        tinyint LocationTypeId FK
        int RegionId FK
        int TechnicianId FK
        bit IsActive
    }
    Part {
        int PartId PK
        varchar PartNumber UK
        nvarchar Description
        varchar UnitOfMeasure
        decimal UnitCost
        bit AllowsFractionalQty
        bit IsSerialised
        bit IsDiscontinued
    }
    PartStock {
        int PartId PK,FK
        int LocationId PK,FK
        decimal QtyOnHand
        decimal ReorderPoint
        datetime2 LastCountedUtc
    }
    PartsConsumption {
        bigint ConsumptionId PK
        int WorkOrderId FK
        int PartId FK
        int LocationId FK
        int TechnicianId FK
        decimal QuantityConsumed
        decimal UnitCostAtConsumption
        decimal LineTotal
        varchar SerialNumber
        datetime2 ConsumedAtUtc
        datetime2 ReversedAtUtc
    }
    MovementType {
        tinyint MovementTypeId PK
        varchar TypeCode UK
        smallint SignConvention
    }
    StockMovement {
        bigint MovementId PK
        int PartId FK
        int LocationId FK
        tinyint MovementTypeId FK
        decimal Quantity
        decimal QtyOnHandAfter
        decimal UnitCost
        int WorkOrderId FK
        bigint ConsumptionId FK
        datetime2 MovedAtUtc
    }
    ChangeLog {
        bigint ChangeLogId PK
        sysname TableSchema
        sysname TableName
        varchar PrimaryKeyValue
        sysname ColumnName
        char Operation
        nvarchar OldValue
        nvarchar NewValue
        datetime2 ChangedAtUtc
        nvarchar ApplicationUser
    }
```

`audit.ChangeLog` is drawn without relationships **on purpose**. See design decision 5 below.

---

## Design decisions

### 1. `PartStock` and `StockMovement`, not one or the other

FR-11 asks only for a balance per part per location. FR-24 asks for variance analysis — *"this
location was 40 units short in March, here is every movement that touched it"* — which a balance
cannot answer.

So both: `PartStock` carries the current balance and is the thing consumption seeks and updates in
one page read; `StockMovement` is the ledger. They are written in the same transaction and can
never disagree. The duplication is deliberate and is the classic balance-plus-ledger trade-off:
a derived-only balance means summing 2.8M rows a year to answer "have I got one", and a
ledger-less balance means never being able to explain a variance.

### 2. `UnitCostAtConsumption` on the line, and `LineTotal` persisted

Decision C2. Cost is snapshotted so history does not re-price itself.

`LineTotal` is a `PERSISTED` computed column rather than a plain column, so it cannot drift from
`QuantityConsumed * UnitCostAtConsumption` — there is no code path that can write one without the
other. It is also indexable, which matters for the reporting rollups.

### 3. `DECIMAL(18,3)` for quantity, `DECIMAL(19,4)` for money

Decision C4 forces a decimal quantity. Three decimal places covers metres, kilograms and litres
with room to spare.

`FLOAT` is banned outright (NFR-D2). The starter schema used it for `UnitCost`, and it shows: with
the seeded catalogue, 3 metres of `CB-2200` at 2.40 came out as `7.1999999999999993`. Those errors
accumulate across a million lines and Finance reconciles against the total.

### 4. `WorkOrderTechnician` rather than `WorkOrder.TechnicianId`

Decision C7. A single column makes per-technician reporting (FR-22) wrong for every two-person
job. The filtered unique index `UX_WorkOrderTechnician_Primary` allows exactly one primary and any
number of assistants — a constraint rather than a convention.

`PartsConsumption.TechnicianId` records who actually fitted the part, which need not be the
primary.

### 5. `audit.ChangeLog` has no foreign keys

Decision C5. FR-08 purges work orders at 18 months; NFR-A4 retains audit for 7 years. A foreign
key would force one of two bad outcomes: the purge fails, or it cascades and destroys the audit
trail. Storing the key as a value decouples the two lifecycles entirely.

One row per changed column rather than a JSON blob per row. It costs more space, and it makes
*"who changed the cost on this line, and when"* a single index seek instead of a scan plus a JSON
parse. That is the question that actually gets asked at 02:00.

### 6. Negative stock is a `CHECK` constraint, not procedure logic

Decision C1. `CK_PartStock_NonNegative` means the rule holds even when someone bypasses the
procedure — which is what NFR-D5 asks for and what
`MFS.[test the stock balance cannot be driven negative directly]` proves.

Note the deliberate asymmetry: the **legacy** island has no such constraint and
`legacy.usp_ConsumeParts` still drives balances negative. Two different answers to the same
question, because the legacy contract cannot change. See `docs/08-refactor.md`.

### 7. Status split into COMPLETED and CLOSED

Decision C3. FR-07 conflated "the technician has finished" with "the record is immutable".
Separating them satisfies both Support's late-entry window and Finance's need for a fixed total,
and makes `ops.ufn_WorkOrderAcceptsParts` the single place the rule lives.

### 8. Per-region number sequence as a table, not a `SEQUENCE`

FR-02's sequence is per region. A `SEQUENCE` object is global, so four of them would be needed and
adding a fifth region would be a schema change. `WorkOrderNumberSequence` is a row per region,
allocated under `UPDLOCK` inside the creating transaction.

### 9. Indexing

Every FK column is indexed (NFR-D4). Beyond that, indexes exist only where a documented access
path needs one:

| Index | Serves |
| --- | --- |
| `IX_PartsConsumption_WorkOrderId` (covering) | FR-21, and the CI performance gate |
| `IX_PartsConsumption_TechnicianDate` (covering) | FR-22 |
| `IX_PartStock_BelowReorder` | FR-12, FR-23 |
| `IX_StockMovement_PartLocationDate` | FR-24, variance investigation |
| `IX_PartsConsumption_Active` (filtered) | The unreversed-lines path, which is every report |

This is a write-heavy table — 1.1M lines a year rising to 2.8M — so each index has to earn its
write cost. See `docs/07-optimization.md` for the measurements.
