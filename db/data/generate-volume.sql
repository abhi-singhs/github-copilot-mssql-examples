/*==============================================================================
  generate-volume.sql

  Volume data for the solution's own tables (Challenge 7).

  Uses the same tally pattern as starter/data/generate-volume.sql: a tally
  derived from cross-joined system views, TOP (@n) to size it, and pure
  arithmetic to fan out attributes. No loop, no cursor, one INSERT per table.

  Deterministic (NFR-T2): everything derives from ROW_NUMBER() and modulo
  arithmetic. No RAND(), no GETDATE()-derived keys.

  CI runs this automatically. It is sized for CI by default; raise @RowsWanted
  to 1,100,000 for a full-scale local run matching the FR volume table.

  RUNTIME  ~10s at 150k rows, a few minutes at 1.1M on emulated x86.
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

DECLARE @RowsWanted INT = 150000;      -- <-- 1100000 for a full-scale local run
DECLARE @n INT;

IF (SELECT COUNT(*) FROM stock.PartsConsumption) >= @RowsWanted
BEGIN
    PRINT 'Volume data already present. Nothing to do.';
    RETURN;
END

PRINT 'Generating ' + CAST(@RowsWanted AS varchar(10)) + ' consumption lines...';

/*------------------------------------------------------------------------------
  1. Work orders. One per 6 consumption lines.

     Inserted directly rather than through ops.usp_WorkOrder_Create: the
     procedure serialises number allocation per region, which is correct for
     real traffic and hopeless for bulk loading. The numbers here are
     allocated from a high block so they cannot collide with sequence-issued
     ones.
------------------------------------------------------------------------------*/
DECLARE @WorkOrders INT = (@RowsWanted / 6) + 1;

-- audit triggers would write ~200k rows we do not need for a perf fixture
DISABLE TRIGGER ops.trg_WorkOrder_Audit ON ops.WorkOrder;
DISABLE TRIGGER stock.trg_PartsConsumption_Audit ON stock.PartsConsumption;

;WITH n AS (
    SELECT TOP (@WorkOrders) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM sys.all_columns AS a CROSS JOIN sys.all_columns AS b
)
INSERT INTO ops.WorkOrder
      (WorkOrderNumber, SiteId, WorkOrderStatusId, Priority
     , ScheduledStartUtc, ActualStartUtc, CompletedAtUtc, TotalPartsCost, CreatedAtUtc, CreatedBy)
SELECT
      'WO-' + CASE n.i % 4 WHEN 0 THEN 'NW' WHEN 1 THEN 'MD' WHEN 2 THEN 'SE' ELSE 'SW' END
            + '-' + RIGHT('000000' + CAST(500000 + n.i AS varchar(7)), 6)
    , 1 + (n.i % 5)
    , CASE WHEN n.i % 10 = 0 THEN 5 ELSE 4 END
    , CASE n.i % 4 WHEN 0 THEN 'Low' WHEN 1 THEN 'Normal' WHEN 2 THEN 'High' ELSE 'Emergency' END
    , DATEADD(HOUR, -(n.i % 17520), CAST('2026-06-30T00:00:00' AS datetime2(3)))
    , DATEADD(HOUR, -(n.i % 17520), CAST('2026-06-30T00:00:00' AS datetime2(3)))
    , DATEADD(HOUR, -(n.i % 17520) + 3, CAST('2026-06-30T00:00:00' AS datetime2(3)))
    , 0
    , DATEADD(HOUR, -(n.i % 17520), CAST('2026-06-30T00:00:00' AS datetime2(3)))
    , N'volume-generator'
FROM n;

SELECT @n = COUNT(*) FROM ops.WorkOrder;
PRINT '  work orders: ' + CAST(@n AS varchar(10));

/*------------------------------------------------------------------------------
  2. One technician per work order.
------------------------------------------------------------------------------*/
INSERT INTO ops.WorkOrderTechnician (WorkOrderId, TechnicianId, IsPrimary, AssignedBy)
SELECT wo.WorkOrderId
     , 1 + (wo.WorkOrderId % 8)
     , 1
     , N'volume-generator'
FROM   ops.WorkOrder AS wo
WHERE  wo.CreatedBy = N'volume-generator'
  AND  NOT EXISTS (SELECT 1 FROM ops.WorkOrderTechnician AS wt
                   WHERE wt.WorkOrderId = wo.WorkOrderId);

/*------------------------------------------------------------------------------
  3. Make sure every part is stocked everywhere, so the consumption fan-out
     always finds a stock row. Balances are set high enough that the volume
     load never trips CK_PartStock_NonNegative.
------------------------------------------------------------------------------*/
INSERT INTO stock.PartStock (PartId, LocationId, QtyOnHand, ReorderPoint)
SELECT p.PartId, sl.LocationId, 1000000, 40
FROM   stock.Part AS p
CROSS JOIN stock.StockLocation AS sl
WHERE  NOT EXISTS (SELECT 1 FROM stock.PartStock AS ps
                   WHERE ps.PartId = p.PartId AND ps.LocationId = sl.LocationId);

UPDATE stock.PartStock SET QtyOnHand = 1000000 WHERE QtyOnHand < 1000000;

/*------------------------------------------------------------------------------
  4. Consumption lines - the big table.

     Cost is taken from stock.Part at load time and written to
     UnitCostAtConsumption, which is exactly what the procedure does. LineTotal
     is computed and persisted, so it is not supplied.
------------------------------------------------------------------------------*/
;WITH tally AS (
    SELECT TOP (@RowsWanted) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM       sys.all_columns AS a
    CROSS JOIN sys.all_columns AS b
    CROSS JOIN sys.all_columns AS c
)
, wo AS (
    SELECT WorkOrderId, rn = ROW_NUMBER() OVER (ORDER BY WorkOrderId)
    FROM   ops.WorkOrder WHERE CreatedBy = N'volume-generator'
)
, loc AS (
    SELECT LocationId, rn = ROW_NUMBER() OVER (ORDER BY LocationId)
    FROM   stock.StockLocation
)
, prt AS (
    SELECT PartId, UnitCost, AllowsFractionalQty, IsSerialised
         , rn = ROW_NUMBER() OVER (ORDER BY PartId)
    FROM   stock.Part WHERE IsDiscontinued = 0 AND IsSerialised = 0
)
INSERT INTO stock.PartsConsumption
      (WorkOrderId, PartId, LocationId, TechnicianId, QuantityConsumed
     , UnitCostAtConsumption, ConsumedAtUtc, RecordedAtUtc, RecordedBy, ReversedAtUtc, ReversedBy)
SELECT
      wo.WorkOrderId
    , prt.PartId
    , loc.LocationId
    , 1 + (t.i % 8)
    , CASE WHEN prt.AllowsFractionalQty = 1 THEN 1.5 ELSE 1 END + (t.i % 3)
    , prt.UnitCost
    , DATEADD(MINUTE, -(t.i % 1051200), CAST('2026-06-30T00:00:00' AS datetime2(3)))
    , DATEADD(MINUTE, -(t.i % 1051200), CAST('2026-06-30T00:00:00' AS datetime2(3)))
    , N'volume-generator'
    , CASE WHEN t.i % 97 = 0 THEN CAST('2026-06-30T00:00:00' AS datetime2(3)) ELSE NULL END
    , CASE WHEN t.i % 97 = 0 THEN N'volume-generator' ELSE NULL END
FROM       tally AS t
JOIN       wo  ON wo.rn  = ((t.i - 1) / 6) + 1
CROSS APPLY (SELECT TOP 1 LocationId FROM loc WHERE loc.rn = 1 + (t.i % (SELECT COUNT(*) FROM loc))) AS loc
CROSS APPLY (SELECT TOP 1 PartId, UnitCost, AllowsFractionalQty
             FROM prt WHERE prt.rn = 1 + (t.i % (SELECT COUNT(*) FROM prt))) AS prt;

SELECT @n = COUNT(*) FROM stock.PartsConsumption;
PRINT '  consumption lines: ' + CAST(@n AS varchar(10));

/*------------------------------------------------------------------------------
  5. Reconcile derived data so the fixture is internally consistent.
------------------------------------------------------------------------------*/
UPDATE wo
SET    wo.TotalPartsCost = x.Total
FROM   ops.WorkOrder AS wo
JOIN (
    SELECT WorkOrderId, Total = SUM(LineTotal)
    FROM   stock.PartsConsumption
    WHERE  ReversedAtUtc IS NULL
    GROUP BY WorkOrderId
) AS x ON x.WorkOrderId = wo.WorkOrderId;

INSERT INTO stock.StockMovement
      (PartId, LocationId, MovementTypeId, Quantity, QtyOnHandAfter, UnitCost
     , WorkOrderId, ConsumptionId, MovedAtUtc, MovedBy)
SELECT pc.PartId, pc.LocationId, 1, pc.QuantityConsumed, 0, pc.UnitCostAtConsumption
     , pc.WorkOrderId, pc.ConsumptionId, pc.ConsumedAtUtc, pc.RecordedBy
FROM   stock.PartsConsumption AS pc
WHERE  pc.RecordedBy = N'volume-generator'
  AND  NOT EXISTS (SELECT 1 FROM stock.StockMovement AS sm
                   WHERE sm.ConsumptionId = pc.ConsumptionId);

ENABLE TRIGGER ops.trg_WorkOrder_Audit ON ops.WorkOrder;
ENABLE TRIGGER stock.trg_PartsConsumption_Audit ON stock.PartsConsumption;

UPDATE STATISTICS stock.PartsConsumption;
UPDATE STATISTICS ops.WorkOrder;
UPDATE STATISTICS stock.StockMovement;

PRINT 'Done.';
GO
