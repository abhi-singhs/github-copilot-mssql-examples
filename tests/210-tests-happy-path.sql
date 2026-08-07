/*==============================================================================
  210-tests-happy-path.sql

  The normal flow works.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE MFS.[test creating a work order allocates a formatted number]
AS
BEGIN
    DECLARE @id1 INT, @id2 INT, @n1 VARCHAR(20), @n2 VARCHAR(20);

    EXEC ops.usp_WorkOrder_Create @SiteId = 1, @CreatedBy = N'tsqlt'
       , @WorkOrderId = @id1 OUTPUT, @WorkOrderNumber = @n1 OUTPUT;
    EXEC ops.usp_WorkOrder_Create @SiteId = 1, @CreatedBy = N'tsqlt'
       , @WorkOrderId = @id2 OUTPUT, @WorkOrderNumber = @n2 OUTPUT;

    -- FR-02 format, and the regional sequence advances
    IF @n1 NOT LIKE 'WO-NW-[0-9][0-9][0-9][0-9][0-9][0-9]'
        EXEC tSQLt.Fail 'Work order number does not match the FR-02 format: ', @n1;
    IF @n1 = @n2
        EXEC tSQLt.Fail 'Two work orders were allocated the same number.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test consumption reduces on-hand by exactly the quantity]
AS
BEGIN
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    DECLARE @before DECIMAL(18,3) =
        (SELECT QtyOnHand FROM stock.PartStock WHERE PartId = @part AND LocationId = @loc);

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 3, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;

    DECLARE @after    DECIMAL(18,3) =
        (SELECT QtyOnHand FROM stock.PartStock WHERE PartId = @part AND LocationId = @loc);
    DECLARE @expected DECIMAL(18,3) = @before - 3;

    EXEC tSQLt.AssertEquals @expected, @after;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test consumption snapshots the unit cost at the time]
AS
BEGIN
    -- Decision C2. Finance was right and FR-17 was wrong: a historical job
    -- must not re-price itself when purchasing renegotiates.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    DECLARE @costThen DECIMAL(19,4) = (SELECT UnitCost FROM stock.Part WHERE PartId = @part);

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;

    -- purchasing reprices the part afterwards
    UPDATE stock.Part SET UnitCost = @costThen * 2 WHERE PartId = @part;

    DECLARE @onLine DECIMAL(19,4) =
        (SELECT UnitCostAtConsumption FROM stock.PartsConsumption WHERE ConsumptionId = @cid);

    EXEC tSQLt.AssertEquals @costThen, @onLine
       , 'The consumption line re-priced itself when the catalogue cost changed.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test the reporting view returns the consumed line]
AS
BEGIN
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;
    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 2, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;

    DECLARE @lines INT =
        (SELECT COUNT(*) FROM rpt.vw_WorkOrderPartsConsumed WHERE WorkOrderId = @wo);
    DECLARE @total DECIMAL(19,4) =
        (SELECT LineTotal FROM rpt.vw_WorkOrderPartsConsumed WHERE WorkOrderId = @wo);
    DECLARE @expected DECIMAL(19,4) = 2 * (SELECT UnitCost FROM stock.Part WHERE PartId = @part);

    EXEC tSQLt.AssertEquals 1, @lines, 'Expected exactly one line in the view';
    EXEC tSQLt.AssertEquals @expected, @total;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test fractional quantity is allowed for a metred part]
AS
BEGIN
    -- Decision C4. Stock Control issues cable by the metre; FR-16's
    -- "whole number of units" is wrong for a third of the catalogue.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('CB-2200');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 2.5, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;

    DECLARE @qty DECIMAL(18,3) =
        (SELECT QuantityConsumed FROM stock.PartsConsumption WHERE ConsumptionId = @cid);
    DECLARE @expected DECIMAL(18,3) = 2.5;

    EXEC tSQLt.AssertEquals @expected, @qty;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test reversal returns stock at the cost it left at]
AS
BEGIN
    -- Decision C6, and the bug the legacy procedure has.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    DECLARE @before DECIMAL(18,3) =
        (SELECT QtyOnHand FROM stock.PartStock WHERE PartId = @part AND LocationId = @loc);

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 2, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;

    -- purchasing reprices between consumption and return
    UPDATE stock.Part SET UnitCost = UnitCost * 3 WHERE PartId = @part;

    EXEC stock.usp_PartsConsumption_Reverse @ConsumptionId = @cid, @ReversedBy = N'tsqlt';

    DECLARE @after DECIMAL(18,3) =
        (SELECT QtyOnHand FROM stock.PartStock WHERE PartId = @part AND LocationId = @loc);
    DECLARE @total DECIMAL(19,4) =
        (SELECT TotalPartsCost FROM ops.WorkOrder WHERE WorkOrderId = @wo);
    DECLARE @zero  DECIMAL(19,4) = 0;

    EXEC tSQLt.AssertEquals @before, @after, 'Stock was not fully returned';
    EXEC tSQLt.AssertEquals @zero, @total
       , 'Work order total did not return to zero - the reversal used the wrong cost';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test replenishment increases stock and writes a movement]
AS
BEGIN
    DECLARE @loc INT = MFS.LocationId('WH-NW'), @part INT = MFS.PartId('HV-2075');

    DECLARE @before DECIMAL(18,3) =
        (SELECT QtyOnHand FROM stock.PartStock WHERE PartId = @part AND LocationId = @loc);

    EXEC stock.usp_Stock_Replenish @PartId = @part, @LocationId = @loc
       , @Quantity = 25, @ReceivedBy = N'tsqlt';

    DECLARE @after    DECIMAL(18,3) =
        (SELECT QtyOnHand FROM stock.PartStock WHERE PartId = @part AND LocationId = @loc);
    DECLARE @expected DECIMAL(18,3) = @before + 25;
    DECLARE @moves INT = (SELECT COUNT(*) FROM stock.StockMovement
                          WHERE PartId = @part AND LocationId = @loc AND MovementTypeId = 3);

    EXEC tSQLt.AssertEquals @expected, @after;
    EXEC tSQLt.AssertEquals 1, @moves, 'Expected exactly one replenishment movement';
END
GO
