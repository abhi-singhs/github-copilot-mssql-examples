/*==============================================================================
  220-tests-negative.sql

  Negative paths and business rules. These are the tests that pin the
  decisions made in docs/01-analysis.md - Challenge 1 becomes executable here.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE MFS.[test consuming more than on-hand is rejected]
AS
BEGIN
    -- Decision C1: Finance wins. A negative balance is a data error, not a
    -- state. Operations wanted this to succeed; the answer to their real
    -- problem is a stock adjustment process, not a corrupt balance.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    UPDATE stock.PartStock SET QtyOnHand = 2 WHERE PartId = @part AND LocationId = @loc;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50115;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 5, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test consuming the last unit twice fails the second time]
AS
BEGIN
    -- The conditional-UPDATE decrement is what makes this safe under
    -- concurrency. Run sequentially here; see docs/06-concurrency.md for the
    -- genuine two-session test.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;
    UPDATE stock.PartStock SET QtyOnHand = 1 WHERE PartId = @part AND LocationId = @loc;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50115;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test consuming a discontinued part is rejected]
AS
BEGIN
    -- BR-02. Historical consumption stays visible; new consumption does not.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('WH-NW')
          , @part INT = MFS.PartId('HV-9001');   -- seeded as discontinued

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50110;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @SerialNumber = 'SN-TEST-1', @RecordedBy = N'tsqlt'
        , @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test consuming against a closed work order is rejected]
AS
BEGIN
    -- Decision C3: parts may be added while COMPLETED (the 48-hour window
    -- Support asked for) but not once CLOSED.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;
    UPDATE ops.WorkOrder
    SET    WorkOrderStatusId = 5
         , CompletedAtUtc = SYSUTCDATETIME(), ClosedAtUtc = SYSUTCDATETIME()
    WHERE  WorkOrderId = @wo;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50108;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test a completed work order still accepts parts]
AS
BEGIN
    -- The other half of C3. Techs write their cards up the next morning; if
    -- completion locked the record we would lose the parts data, which is
    -- exactly what the spreadsheet did.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;
    EXEC ops.usp_WorkOrder_Complete @WorkOrderId = @wo, @CompletedBy = N'tsqlt';

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;

    DECLARE @lines INT = (SELECT COUNT(*) FROM stock.PartsConsumption WHERE WorkOrderId = @wo);
    EXEC tSQLt.AssertEquals 1, @lines
       , 'A completed work order rejected a late parts entry';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test a cancelled work order rejects consumption]
AS
BEGIN
    -- BR-03
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;
    UPDATE ops.WorkOrder SET WorkOrderStatusId = 9 WHERE WorkOrderId = @wo;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50108;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test fractional quantity is rejected for a whole-unit part]
AS
BEGIN
    -- The other side of C4: a contactor is not divisible.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');   -- UoM 'EA'

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50113;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1.5, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test zero quantity is rejected]
AS
BEGIN
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50113;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 0, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test a technician cannot draw from another region warehouse]
AS
BEGIN
    -- FR-19 as written. Support flagged that technicians cross regional
    -- boundaries daily, so this rule is the first thing to revisit - see the
    -- open questions in docs/01-analysis.md.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('WH-SW')   -- technician 1 is North West
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50112;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test a serialised part requires a serial number]
AS
BEGIN
    -- Decision C8. Nobody asked for serial tracking; Stock Control will ask
    -- the first time a warranty claim is rejected.
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('WH-NW')
          , @part INT = MFS.PartId('HV-2075');   -- compressor, serialised

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50114;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test reversing an already reversed line is rejected]
AS
BEGIN
    DECLARE @wo INT, @cid BIGINT
          , @loc INT = MFS.LocationId('VAN-0417')
          , @part INT = MFS.PartId('HV-0034');

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;
    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @part, @LocationId = @loc, @TechnicianId = 1
        , @Quantity = 1, @RecordedBy = N'tsqlt', @ConsumptionId = @cid OUTPUT;
    EXEC stock.usp_PartsConsumption_Reverse @ConsumptionId = @cid, @ReversedBy = N'tsqlt';

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50117;

    EXEC stock.usp_PartsConsumption_Reverse @ConsumptionId = @cid, @ReversedBy = N'tsqlt';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test a work order cannot be completed with no technician]
AS
BEGIN
    -- BR-01
    DECLARE @wo INT, @num VARCHAR(20);

    EXEC ops.usp_WorkOrder_Create @SiteId = 1, @CreatedBy = N'tsqlt'
       , @WorkOrderId = @wo OUTPUT, @WorkOrderNumber = @num OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 50106;

    EXEC ops.usp_WorkOrder_Complete @WorkOrderId = @wo, @CompletedBy = N'tsqlt';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test the stock balance cannot be driven negative directly]
AS
BEGIN
    -- C1 is a CHECK constraint, not just procedure logic, so it holds even if
    -- someone bypasses the procedure (NFR-D5).
    DECLARE @loc INT = MFS.LocationId('VAN-0417'), @part INT = MFS.PartId('HV-0034');

    EXEC tSQLt.ExpectException @ExpectedErrorNumber = 547;

    UPDATE stock.PartStock SET QtyOnHand = -1
    WHERE  PartId = @part AND LocationId = @loc;
END
GO

CREATE OR ALTER PROCEDURE MFS.[test the audit trail survives a work order purge]
AS
BEGIN
    -- Decisions C5/C9. FR-08 purges work orders at 18 months; NFR-A4 keeps
    -- audit for 7 years. There is no FK from audit back to ops.WorkOrder, so
    -- the purge cannot cascade into the audit trail. The forwarded email in
    -- the stakeholder notes asked whether someone should check this.
    DECLARE @wo INT, @num VARCHAR(20);

    EXEC ops.usp_WorkOrder_Create @SiteId = 1, @CreatedBy = N'tsqlt'
       , @WorkOrderId = @wo OUTPUT, @WorkOrderNumber = @num OUTPUT;

    DECLARE @auditBefore INT =
        (SELECT COUNT(*) FROM audit.ChangeLog
         WHERE TableName = 'WorkOrder' AND PrimaryKeyValue = CAST(@wo AS VARCHAR(100)));

    DELETE FROM ops.WorkOrderTechnician WHERE WorkOrderId = @wo;
    DELETE FROM ops.WorkOrder           WHERE WorkOrderId = @wo;

    DECLARE @auditAfter INT =
        (SELECT COUNT(*) FROM audit.ChangeLog
         WHERE TableName = 'WorkOrder' AND PrimaryKeyValue = CAST(@wo AS VARCHAR(100)));

    IF @auditBefore = 0
        EXEC tSQLt.Fail 'No audit row was written when the work order was created.';
    IF @auditAfter <= @auditBefore
        EXEC tSQLt.Fail 'The purge did not leave the audit trail intact.';
END
GO
