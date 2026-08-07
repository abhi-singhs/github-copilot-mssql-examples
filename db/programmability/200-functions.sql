/*==============================================================================
  200-functions.sql
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  stock.ufn_WorkOrderPartsCost

  Total cost of parts consumed on a work order, excluding reversed lines.

  Inline table-valued, not scalar: a scalar UDF here would be invoked per row
  by rpt.vw_WorkOrderPartsConsumed and would force serial execution on older
  compatibility levels. See docs/07-optimization.md.

  @WorkOrderId  the work order

  Returns: one row, TotalPartsCost and LineCount. Zero and zero when the work
  order has no unreversed lines.
------------------------------------------------------------------------------*/
CREATE OR ALTER FUNCTION stock.ufn_WorkOrderPartsCost (@WorkOrderId INT)
RETURNS TABLE
AS
RETURN
(
    SELECT
          TotalPartsCost = ISNULL(SUM(pc.LineTotal), 0)
        , LineCount      = COUNT_BIG(*)
    FROM   stock.PartsConsumption AS pc
    WHERE  pc.WorkOrderId   = @WorkOrderId
      AND  pc.ReversedAtUtc IS NULL
);
GO

/*------------------------------------------------------------------------------
  stock.ufn_StockAvailability

  Current on-hand and reorder status for a part across locations.

  @PartId      the part
  @LocationId  a single location, or NULL for every location holding the part

  Returns: one row per location.
------------------------------------------------------------------------------*/
CREATE OR ALTER FUNCTION stock.ufn_StockAvailability (@PartId INT, @LocationId INT)
RETURNS TABLE
AS
RETURN
(
    SELECT
          ps.PartId
        , ps.LocationId
        , sl.LocationCode
        , ps.QtyOnHand
        , ps.ReorderPoint
        , IsBelowReorder = CAST(CASE WHEN ps.QtyOnHand < ps.ReorderPoint THEN 1 ELSE 0 END AS BIT)
    FROM   stock.PartStock    AS ps
    JOIN   stock.StockLocation AS sl ON sl.LocationId = ps.LocationId
    WHERE  ps.PartId = @PartId
      AND (@LocationId IS NULL OR ps.LocationId = @LocationId)
);
GO

/*------------------------------------------------------------------------------
  ops.ufn_WorkOrderAcceptsParts

  Whether a work order may still have consumption recorded against it.

  Implements decision C3: parts may be added up to and including COMPLETED,
  and the work order becomes immutable at CLOSED. FR-07 conflated the two.

  @WorkOrderStatusId  the status to test

  Returns: 1 when parts may be recorded, otherwise 0.
------------------------------------------------------------------------------*/
CREATE OR ALTER FUNCTION ops.ufn_WorkOrderAcceptsParts (@WorkOrderStatusId TINYINT)
RETURNS BIT
AS
BEGIN
    -- 1 DRAFT, 2 SCHEDULED, 3 IN_PROGRESS, 4 COMPLETED accept parts.
    -- 5 CLOSED and 9 CANCELLED do not.
    RETURN CASE WHEN @WorkOrderStatusId IN (1, 2, 3, 4) THEN 1 ELSE 0 END;
END
GO
