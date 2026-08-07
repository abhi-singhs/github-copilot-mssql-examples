/*==============================================================================
  230-views.sql

  Reporting views. This is the only surface MFS_ReportingRole can read
  (NFR-S4) - Finance gets no permission on any base table.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  rpt.vw_WorkOrderPartsConsumed                                        (FR-21)

  One row per unreversed consumption line. Column names are fixed by
  challenges/CONTRACT.md.

  UnitCost is the snapshotted cost from the line, not stock.Part.UnitCost
  (decision C2). Joining to stock.Part for the cost would re-price history
  every time purchasing renegotiates.

  Reversed lines are excluded. The movement ledger still holds them, and
  rpt.vw_StockMovementHistory is where that question is answered.
------------------------------------------------------------------------------*/
CREATE OR ALTER VIEW rpt.vw_WorkOrderPartsConsumed
AS
SELECT
      WorkOrderNumber   = wo.WorkOrderNumber
    , WorkOrderId       = pc.WorkOrderId
    , PartNumber        = p.PartNumber
    , PartDescription   = p.Description
    , UnitOfMeasure     = p.UnitOfMeasure
    , QuantityConsumed  = pc.QuantityConsumed
    , UnitCost          = pc.UnitCostAtConsumption
    , LineTotal         = pc.LineTotal
    , ConsumedAtUtc     = pc.ConsumedAtUtc
    , LocationCode      = sl.LocationCode
    , TechnicianCode    = t.EmployeeCode
    , SerialNumber      = pc.SerialNumber
FROM      stock.PartsConsumption AS pc
JOIN      ops.WorkOrder          AS wo ON wo.WorkOrderId  = pc.WorkOrderId
JOIN      stock.Part             AS p  ON p.PartId        = pc.PartId
JOIN      stock.StockLocation    AS sl ON sl.LocationId   = pc.LocationId
JOIN      ops.Technician         AS t  ON t.TechnicianId  = pc.TechnicianId
WHERE     pc.ReversedAtUtc IS NULL;
GO

/*------------------------------------------------------------------------------
  rpt.vw_TechnicianConsumption                                        (FR-22)

  Consumption by technician, for spotting outliers.
------------------------------------------------------------------------------*/
CREATE OR ALTER VIEW rpt.vw_TechnicianConsumption
AS
SELECT
      TechnicianId    = t.TechnicianId
    , EmployeeCode    = t.EmployeeCode
    , TechnicianName  = t.FirstName + N' ' + t.LastName
    , RegionCode      = r.RegionCode
    -- Both are exposed deliberately. ConsumedDateUtc is convenient; filtering
    -- on it cannot seek, because the predicate lands on CAST(column) rather
    -- than on the column. Range-filter on ConsumedAtUtc instead:
    --   WHERE ConsumedAtUtc >= @from AND ConsumedAtUtc < DATEADD(DAY, 1, @to)
    -- See docs/07-optimization.md, Q2.
    , ConsumedAtUtc   = pc.ConsumedAtUtc
    , ConsumedDateUtc = CAST(pc.ConsumedAtUtc AS DATE)
    , PartId          = pc.PartId
    , PartNumber      = p.PartNumber
    , QuantityConsumed = pc.QuantityConsumed
    , LineTotal       = pc.LineTotal
FROM      stock.PartsConsumption AS pc
JOIN      ops.Technician         AS t ON t.TechnicianId = pc.TechnicianId
JOIN      ref.Region             AS r ON r.RegionId     = t.RegionId
JOIN      stock.Part             AS p ON p.PartId       = pc.PartId
WHERE     pc.ReversedAtUtc IS NULL;
GO

/*------------------------------------------------------------------------------
  rpt.vw_StockPosition                                          (FR-23, FR-12)

  Current stock by location, flagging anything below its reorder point.
------------------------------------------------------------------------------*/
CREATE OR ALTER VIEW rpt.vw_StockPosition
AS
SELECT
      LocationCode    = sl.LocationCode
    , LocationName    = sl.LocationName
    , RegionCode      = r.RegionCode
    , PartNumber      = p.PartNumber
    , PartDescription = p.Description
    , UnitOfMeasure   = p.UnitOfMeasure
    , QtyOnHand       = ps.QtyOnHand
    , ReorderPoint    = ps.ReorderPoint
    , IsBelowReorder  = CAST(CASE WHEN ps.QtyOnHand < ps.ReorderPoint THEN 1 ELSE 0 END AS BIT)
    , StockValue      = CAST(ps.QtyOnHand * p.UnitCost AS DECIMAL(19,4))
    , LastCountedUtc  = ps.LastCountedUtc
FROM      stock.PartStock     AS ps
JOIN      stock.StockLocation AS sl ON sl.LocationId = ps.LocationId
JOIN      ref.Region          AS r  ON r.RegionId    = sl.RegionId
JOIN      stock.Part          AS p  ON p.PartId      = ps.PartId;
GO

/*------------------------------------------------------------------------------
  rpt.vw_StockMovementHistory                                          (FR-24)

  The variance-investigation view. Stock Control's requirement was
  "this location was 40 units short in March, show me every movement that
  touched it" - which a balance column alone cannot answer, and which is why
  stock.StockMovement exists.
------------------------------------------------------------------------------*/
CREATE OR ALTER VIEW rpt.vw_StockMovementHistory
AS
SELECT
      MovementId      = sm.MovementId
    , MovedAtUtc      = sm.MovedAtUtc
    , LocationCode    = sl.LocationCode
    , PartNumber      = p.PartNumber
    , MovementType    = mt.TypeName
    , MovementCode    = mt.TypeCode
    , SignedQuantity  = sm.Quantity * mt.SignConvention
    , QtyOnHandAfter  = sm.QtyOnHandAfter
    , UnitCost        = sm.UnitCost
    , WorkOrderNumber = wo.WorkOrderNumber
    , MovedBy         = sm.MovedBy
FROM      stock.StockMovement AS sm
JOIN      stock.StockLocation AS sl ON sl.LocationId     = sm.LocationId
JOIN      stock.Part          AS p  ON p.PartId          = sm.PartId
JOIN      stock.MovementType  AS mt ON mt.MovementTypeId = sm.MovementTypeId
LEFT JOIN ops.WorkOrder       AS wo ON wo.WorkOrderId    = sm.WorkOrderId;
GO
