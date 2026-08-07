# Data Dictionary

**Database:** `MeridianFS` (SQL Server 2022)

Generated from sys.tables, sys.columns and sys.foreign_key_columns rather than written by hand,
so it cannot disagree with what is deployed. Regenerate with the query in
challenges/09-documentation.md after any schema change.

**Coverage:** 16 tables, 120 columns. Every table, view, procedure and function also carries an `MS_Description` extended property (NFR-M6); see `db/schema/180-extended-properties.sql`.

Legend: **PK** primary key · **FK** foreign key · *IDENTITY* / *COMPUTED* generated

---


# Schema `ref`


## ref.Region

Operating regions. Owns technicians, sites, and stock locations.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `RegionId` | `int` | NO |  | **PK** *Identity* | Owning region. |
| `RegionCode` | `char(2)` | NO |  |  | Business key, human-readable. |
| `RegionName` | `nvarchar(60)` | NO |  |  | Display name. |
| `IsActive` | `bit` | NO | `((1))` |  | Soft-delete flag. Rows referenced by history are never physically deleted (NFR-D7). |
| `CreatedAt` | `datetime2` | NO | `(sysutcdatetime())` |  | — |

## ref.WorkOrderStatus

Work order lifecycle (FR-04). Codes are referenced by external systems and are immutable, so ids
are assigned rather than generated.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `WorkOrderStatusId` | `tinyint` | NO |  | **PK** | — |
| `StatusCode` | `varchar(20)` | NO |  |  | Business key, human-readable. |
| `StatusName` | `nvarchar(40)` | NO |  |  | Display name. |
| `SortOrder` | `tinyint` | NO |  |  | — |
| `IsTerminal` | `bit` | NO | `((0))` |  | Whether the status ends the lifecycle. |

# Schema `ops`


## ops.Customer

Organisations that own service sites. Invoicing is out of scope; this exists so sites can be
grouped.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `CustomerId` | `int` | NO |  | **PK** *Identity* | — |
| `CustomerCode` | `varchar(15)` | NO |  |  | Business key, human-readable. |
| `CustomerName` | `nvarchar(120)` | NO |  |  | Display name. |
| `IsActive` | `bit` | NO | `((1))` |  | Soft-delete flag. Rows referenced by history are never physically deleted (NFR-D7). |
| `CreatedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |

## ops.ServiceSite

Physical locations a work order is raised against (FR-01). Carries its own region, which need
not match the customer's.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `SiteId` | `int` | NO |  | **PK** *Identity* | — |
| `SiteCode` | `varchar(15)` | NO |  |  | Business key, human-readable. |
| `SiteName` | `nvarchar(120)` | NO |  |  | Display name. |
| `CustomerId` | `int` | NO |  | FK → `ops.Customer` | References `ops.Customer`. |
| `RegionId` | `int` | NO |  | FK → `ref.Region` | Owning region. |
| `IsActive` | `bit` | NO | `((1))` |  | Soft-delete flag. Rows referenced by history are never physically deleted (NFR-D7). |
| `CreatedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |

## ops.Technician

Field engineers. Extended by db/schema/110-starter-fixes.sql, which widened Email and made
RegionId mandatory.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `TechnicianId` | `int` | NO |  | **PK** *Identity* | The technician. On StockLocation, non-NULL identifies a van. |
| `EmployeeCode` | `varchar(10)` | NO |  |  | Business key, human-readable. |
| `FirstName` | `nvarchar(50)` | NO |  |  | Display name. |
| `LastName` | `nvarchar(50)` | NO |  |  | Display name. |
| `Email` | `nvarchar(256)` | YES |  |  | — |
| `RegionId` | `int` | NO |  | FK → `ref.Region` | Owning region. |
| `HireDate` | `date` | NO |  |  | — |
| `IsActive` | `bit` | NO | `((1))` |  | Soft-delete flag. Rows referenced by history are never physically deleted (NFR-D7). |
| `CreatedAt` | `datetime2` | NO | `(sysutcdatetime())` |  | — |

## ops.WorkOrder

The unit of field work. TotalPartsCost is a maintained aggregate of unreversed lines at their
snapshotted cost.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `WorkOrderId` | `int` | NO |  | **PK** *Identity* | — |
| `WorkOrderNumber` | `varchar(20)` | NO |  |  | WO-<region>-<6 digits> (FR-02). Format enforced by CK_WorkOrder_Number. |
| `SiteId` | `int` | NO |  | FK → `ops.ServiceSite` | References `ops.ServiceSite`. |
| `WorkOrderStatusId` | `tinyint` | NO |  | FK → `ref.WorkOrderStatus` | References `ref.WorkOrderStatus`. |
| `Priority` | `varchar(10)` | NO | `('Normal')` |  | — |
| `FaultDescription` | `nvarchar(500)` | YES |  |  | — |
| `ScheduledStartUtc` | `datetime2` | YES |  |  | — |
| `ActualStartUtc` | `datetime2` | YES |  |  | — |
| `CompletedAtUtc` | `datetime2` | YES |  |  | When the technician finished. Parts may still be added while COMPLETED (decision C3). |
| `ClosedAtUtc` | `datetime2` | YES |  |  | When the record became immutable, 48 hours after completion by default. |
| `TotalPartsCost` | `decimal(19,4)` | NO | `((0))` |  | Maintained sum of unreversed consumption lines. Not derived - see docs/02-erd.md decision 2. |
| `CreatedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |
| `CreatedBy` | `nvarchar(128)` | NO | `(suser_sname())` |  | — |
| `ModifiedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |
| `RowVersion` | `timestamp` | NO |  |  | Optimistic concurrency token. |

## ops.WorkOrderNumberSequence

Next work order number per region (FR-02). A table rather than a SEQUENCE object because the
sequence is per region.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `RegionId` | `int` | NO |  | **PK** FK → `ref.Region` | Owning region. |
| `NextValue` | `int` | NO | `((1))` |  | Next number to allocate for this region. |

## ops.WorkOrderTechnician

Assignment of technicians to work orders. Many-to-many because two-person jobs exist (decision
C7); one primary per work order, enforced by a filtered unique index.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `WorkOrderId` | `int` | NO |  | **PK** FK → `ops.WorkOrder` | References `ops.WorkOrder`. |
| `TechnicianId` | `int` | NO |  | **PK** FK → `ops.Technician` | The technician. On StockLocation, non-NULL identifies a van. |
| `IsPrimary` | `bit` | NO | `((0))` |  | Exactly one primary technician per work order, enforced by UX_WorkOrderTechnician_Primary. |
| `AssignedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |
| `AssignedBy` | `nvarchar(128)` | NO | `(suser_sname())` |  | — |

# Schema `stock`


## stock.LocationType

Lookup: 1 warehouse, 2 van. Drives CK_StockLocation_TechnicianByType.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `LocationTypeId` | `tinyint` | NO |  | **PK** | — |
| `TypeCode` | `varchar(10)` | NO |  |  | Business key, human-readable. |
| `TypeName` | `nvarchar(40)` | NO |  |  | Display name. |

## stock.MovementType

Stock movement kinds. SignConvention is -1 where the movement reduces stock, +1 where it
increases it.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `MovementTypeId` | `tinyint` | NO |  | **PK** | — |
| `TypeCode` | `varchar(20)` | NO |  |  | Business key, human-readable. |
| `TypeName` | `nvarchar(40)` | NO |  |  | Display name. |
| `SignConvention` | `smallint` | NO |  |  | -1 reduces stock, +1 increases it. |

## stock.Part

Parts catalogue. UnitCost was FLOAT in the starter and is corrected to DECIMAL(19,4);
AllowsFractionalQty and IsSerialised were added for decisions C4 and C8.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `PartId` | `int` | NO |  | **PK** *Identity* | — |
| `PartNumber` | `varchar(20)` | NO |  |  | — |
| `Description` | `nvarchar(200)` | NO |  |  | — |
| `UnitOfMeasure` | `varchar(10)` | NO | `('EA')` |  | EA, M, KG, L. Determines AllowsFractionalQty. |
| `UnitCost` | `decimal(19,4)` | NO | `((0))` |  | Current catalogue cost, maintained by the purchasing feed. |
| `IsDiscontinued` | `bit` | NO | `((0))` |  | Discontinued parts cannot be consumed (BR-02) but stay visible in history. |
| `CreatedAt` | `datetime2` | NO | `(sysutcdatetime())` |  | — |
| `AllowsFractionalQty` | `bit` | NO | `((0))` |  | Whether this part may be consumed in fractions. Derived from unit of measure. |
| `IsSerialised` | `bit` | NO | `((0))` |  | Whether a serial number must be captured at consumption. |

## stock.PartsConsumption

One row per part consumed against a work order. Cost is snapshotted (decision C2). Reversal
flags the row; it is never deleted.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `ConsumptionId` | `bigint` | NO |  | **PK** *Identity* | — |
| `WorkOrderId` | `int` | NO |  | FK → `ops.WorkOrder` | References `ops.WorkOrder`. |
| `PartId` | `int` | NO |  | FK → `stock.Part` | References `stock.Part`. |
| `LocationId` | `int` | NO |  | FK → `stock.StockLocation` | References `stock.StockLocation`. |
| `TechnicianId` | `int` | NO |  | FK → `ops.Technician` | The technician. On StockLocation, non-NULL identifies a van. |
| `QuantityConsumed` | `decimal(18,3)` | NO |  |  | Quantity consumed. DECIMAL because a third of the catalogue is issued by metre or kilogram (decision C4). |
| `UnitCostAtConsumption` | `decimal(19,4)` | NO |  |  | The unit cost that applied when the part was consumed. Snapshotted so history does not re-price (decision C2). |
| `LineTotal` | `decimal(19,4)` | YES |  | *Computed* | QuantityConsumed * UnitCostAtConsumption. PERSISTED so it cannot drift from its inputs. |
| `SerialNumber` | `varchar(50)` | YES |  |  | Required for serialised parts, forbidden otherwise (decision C8). |
| `ConsumedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |
| `RecordedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |
| `RecordedBy` | `nvarchar(128)` | NO |  |  | — |
| `ReversedAtUtc` | `datetime2` | YES |  |  | Set when the line is reversed. NULL means active; every report filters on it. |
| `ReversedBy` | `nvarchar(128)` | YES |  |  | Who reversed it. Constrained to be set exactly when ReversedAtUtc is. |

## stock.PartStock

Current on-hand balance per part per location. Constrained non-negative (decision C1). Written
in the same transaction as the matching StockMovement.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `PartId` | `int` | NO |  | **PK** FK → `stock.Part` | References `stock.Part`. |
| `LocationId` | `int` | NO |  | **PK** FK → `stock.StockLocation` | References `stock.StockLocation`. |
| `QtyOnHand` | `decimal(18,3)` | NO | `((0))` |  | Current balance. CHECK >= 0 (decision C1). |
| `ReorderPoint` | `decimal(18,3)` | NO | `((0))` |  | Below this, the part appears on the replenishment report (FR-12). |
| `LastCountedUtc` | `datetime2` | YES |  |  | — |
| `ModifiedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |

## stock.StockLocation

Places stock is held. A van belongs to exactly one technician, a warehouse to none.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `LocationId` | `int` | NO |  | **PK** *Identity* | — |
| `LocationCode` | `varchar(10)` | NO |  |  | Business key, human-readable. |
| `LocationName` | `nvarchar(80)` | NO |  |  | Display name. |
| `LocationTypeId` | `tinyint` | NO |  | FK → `stock.LocationType` | References `stock.LocationType`. |
| `RegionId` | `int` | NO |  | FK → `ref.Region` | Owning region. |
| `TechnicianId` | `int` | YES |  | FK → `ops.Technician` | The technician. On StockLocation, non-NULL identifies a van. |
| `IsActive` | `bit` | NO | `((1))` |  | Soft-delete flag. Rows referenced by history are never physically deleted (NFR-D7). |
| `CreatedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |

## stock.StockMovement

Append-only ledger of every change to a balance. Exists because a balance alone cannot answer
FR-24.

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `MovementId` | `bigint` | NO |  | **PK** *Identity* | — |
| `PartId` | `int` | NO |  | FK → `stock.Part` | References `stock.Part`. |
| `LocationId` | `int` | NO |  | FK → `stock.StockLocation` | References `stock.StockLocation`. |
| `MovementTypeId` | `tinyint` | NO |  | FK → `stock.MovementType` | References `stock.MovementType`. |
| `Quantity` | `decimal(18,3)` | NO |  |  | — |
| `QtyOnHandAfter` | `decimal(18,3)` | NO |  |  | Balance immediately after this movement. Makes variance investigation a read rather than a running sum. |
| `UnitCost` | `decimal(19,4)` | NO |  |  | Current catalogue cost, maintained by the purchasing feed. |
| `WorkOrderId` | `int` | YES |  | FK → `ops.WorkOrder` | References `ops.WorkOrder`. |
| `ConsumptionId` | `bigint` | YES |  | FK → `stock.PartsConsumption` | References `stock.PartsConsumption`. |
| `MovedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |
| `MovedBy` | `nvarchar(128)` | NO |  |  | — |

# Schema `audit`


## audit.ChangeLog

Append-only audit trail, one row per changed column. No foreign keys, deliberately: the 18-month
work order purge must not cascade into 7-year audit retention (decision C5).

| Column | Type | Null | Default | Key | Description |
| --- | --- | --- | --- | --- | --- |
| `ChangeLogId` | `bigint` | NO |  | **PK** *Identity* | — |
| `TableSchema` | `sysname(256)` | NO |  |  | — |
| `TableName` | `sysname(256)` | NO |  |  | Display name. |
| `PrimaryKeyValue` | `varchar(100)` | NO |  |  | Key of the audited row, stored as a value. Not a foreign key - see the table note. |
| `ColumnName` | `sysname(256)` | YES |  |  | Which column changed. NULL for inserts and deletes. |
| `Operation` | `char(1)` | NO |  |  | I insert, U update, D delete. |
| `OldValue` | `nvarchar(500)` | YES |  |  | — |
| `NewValue` | `nvarchar(500)` | YES |  |  | — |
| `ChangedAtUtc` | `datetime2` | NO | `(sysutcdatetime())` |  | UTC timestamp (NFR-D1). |
| `DatabasePrincipal` | `nvarchar(128)` | NO | `(suser_sname())` |  | SUSER_SNAME() at the time of the change. |
| `ApplicationUser` | `nvarchar(128)` | YES |  |  | End user from SESSION_CONTEXT. The database principal is MFS_AppRole for every row and tells you nothing. |
| `HostName` | `nvarchar(128)` | YES | `(host_name())` |  | Display name. |

---

## Not documented here

The `legacy` schema (`legacy.WorkOrderHeader`, `legacy.StockOnHand`, `legacy.PartsIssue`) is the
frozen legacy island shipped with the template. It is described in `docs/08-refactor.md` rather
than here, because it is not part of the new module and its shape is not ours to change.

