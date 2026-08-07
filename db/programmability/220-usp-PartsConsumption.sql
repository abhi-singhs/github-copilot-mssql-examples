/*==============================================================================
  220-usp-PartsConsumption.sql

  Recording and reversing parts consumption.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  stock.usp_PartsConsumption_Record

  Records a part consumed against a work order: validates, decrements stock,
  writes the consumption line and the stock movement, and updates the work
  order total. Atomic (BR-05).

  @WorkOrderId    the work order
  @PartId         the part consumed
  @LocationId     the stocking location it came from
  @TechnicianId   the technician who fitted it (C7 - not necessarily primary)
  @Quantity       DECIMAL(18,3); fractional only where the part permits (C4)
  @SerialNumber   required for serialised parts, forbidden otherwise (C8)
  @ConsumedAtUtc  UTC, defaults to now
  @RecordedBy     application user
  @ConsumptionId  OUTPUT, the new line

  Raises:
    50103  work order not found
    50108  work order does not accept parts (closed or cancelled)
    50109  part not found
    50110  part is discontinued                                        (BR-02)
    50111  stocking location not found or inactive
    50112  technician may not draw from this location                  (FR-19)
    50113  fractional quantity not permitted for this part             (C4)
    50114  serial number required / not permitted                      (C8)
    50115  insufficient stock                                          (C1)

  CONCURRENCY
  -----------
  The decrement is a single conditional UPDATE:

      UPDATE ... SET QtyOnHand = QtyOnHand - @Quantity
      WHERE  ... AND QtyOnHand >= @Quantity

  The check and the write are one statement, so two sessions racing for the
  last unit cannot both succeed - the loser gets @@ROWCOUNT = 0 and 50115.

  The obvious alternative, SELECT the balance then IF it is sufficient then
  UPDATE, is wrong under READ COMMITTED: the shared lock from the SELECT is
  released immediately and both sessions pass the test. It is also what you
  get if you ask an assistant for a "safe" decrement without being specific.
  See docs/10-validation.md, instance 1.

  Proven by MFS.[test concurrent decrement cannot oversell the last unit].
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE stock.usp_PartsConsumption_Record
      @WorkOrderId    INT
    , @PartId         INT
    , @LocationId     INT
    , @TechnicianId   INT
    , @Quantity       DECIMAL(18,3)
    , @SerialNumber   VARCHAR(50)   = NULL
    , @ConsumedAtUtc  datetime2(3)  = NULL
    , @RecordedBy     NVARCHAR(128) = NULL
    , @ConsumptionId  BIGINT        = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @ConsumedAtUtc = ISNULL(@ConsumedAtUtc, SYSUTCDATETIME());
    SET @RecordedBy    = ISNULL(@RecordedBy, SUSER_SNAME());


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        ------------------------------------------------------------------
        -- validate
        ------------------------------------------------------------------
        DECLARE @StatusId       TINYINT
              , @IsDiscontinued BIT
              , @AllowsFraction BIT
              , @IsSerialised   BIT
              , @UnitCost       DECIMAL(19,4)
              , @LocRegionId    INT
              , @LocTechId      INT
              , @LocActive      BIT
              , @TechRegionId   INT;

        SELECT @StatusId = wo.WorkOrderStatusId
        FROM   ops.WorkOrder AS wo
        WHERE  wo.WorkOrderId = @WorkOrderId;

        IF @StatusId IS NULL
            THROW 50103, 'Work order not found.', 1;

        -- BR-03 and C3 both live in ufn_WorkOrderAcceptsParts
        IF ops.ufn_WorkOrderAcceptsParts(@StatusId) = 0
            THROW 50108, 'Work order is closed or cancelled and does not accept parts.', 1;

        SELECT  @IsDiscontinued = p.IsDiscontinued
              , @AllowsFraction = p.AllowsFractionalQty
              , @IsSerialised   = p.IsSerialised
              , @UnitCost       = p.UnitCost
        FROM    stock.Part AS p
        WHERE   p.PartId = @PartId;

        IF @IsDiscontinued IS NULL
            THROW 50109, 'Part not found.', 1;
        IF @IsDiscontinued = 1
            THROW 50110, 'Part is discontinued and cannot be consumed.', 1;

        SELECT  @LocRegionId = sl.RegionId
              , @LocTechId   = sl.TechnicianId
              , @LocActive   = sl.IsActive
        FROM    stock.StockLocation AS sl
        WHERE   sl.LocationId = @LocationId;

        IF @LocRegionId IS NULL OR @LocActive = 0
            THROW 50111, 'Stocking location not found or not active.', 1;

        SELECT @TechRegionId = t.RegionId
        FROM   ops.Technician AS t
        WHERE  t.TechnicianId = @TechnicianId AND t.IsActive = 1;

        IF @TechRegionId IS NULL
            THROW 50104, 'Technician not found or not active.', 1;

        -- FR-19: own van, or a warehouse in own region.
        -- Support flagged that technicians cross regional boundaries daily, so
        -- this is the rule as written and is the first thing to revisit.
        -- ISNULL is load-bearing. @LocTechId is NULL for a warehouse, so
        -- `@LocTechId = @TechnicianId` evaluates to NULL, `NULL OR FALSE` is
        -- NULL, and `IF NOT NULL` never fires - the rule silently passed for
        -- every warehouse in every region. Caught by
        -- MFS.[test a technician cannot draw from another region warehouse],
        -- and by nothing else. See docs/10-validation.md, instance 2.
        IF NOT (   ISNULL(@LocTechId, -1) = @TechnicianId
                OR (@LocTechId IS NULL AND @LocRegionId = @TechRegionId))
            THROW 50112, 'Technician may only consume from their own van or a warehouse in their own region.', 1;

        IF @Quantity <= 0
            THROW 50113, 'Quantity must be greater than zero.', 1;

        IF @AllowsFraction = 0 AND @Quantity <> FLOOR(@Quantity)
            THROW 50113, 'This part may only be consumed in whole units.', 1;

        IF @IsSerialised = 1 AND (@SerialNumber IS NULL OR LTRIM(RTRIM(@SerialNumber)) = '')
            THROW 50114, 'A serial number is required for this part.', 1;
        IF @IsSerialised = 0 AND @SerialNumber IS NOT NULL
            THROW 50114, 'A serial number may not be supplied for a non-serialised part.', 1;
        IF @IsSerialised = 1 AND @Quantity <> 1
            THROW 50114, 'Serialised parts must be consumed one at a time.', 1;

        ------------------------------------------------------------------
        -- decrement stock - see CONCURRENCY above
        ------------------------------------------------------------------
        DECLARE @QtyAfter DECIMAL(18,3);

        UPDATE  stock.PartStock
        SET     QtyOnHand     = QtyOnHand - @Quantity
              , ModifiedAtUtc = SYSUTCDATETIME()
              , @QtyAfter     = QtyOnHand - @Quantity
        WHERE   PartId     = @PartId
          AND   LocationId = @LocationId
          AND   QtyOnHand >= @Quantity;

        IF @@ROWCOUNT = 0
        BEGIN
            DECLARE @msg NVARCHAR(300) = CONCAT(
                'Insufficient stock: part ', @PartId, ' at location ', @LocationId,
                ' cannot supply ', CAST(@Quantity AS VARCHAR(20)), '.');
            -- NFR-O1: enough context to identify part and location.
            -- NFR-S6: identifiers only, no schema names and no row data.
            THROW 50115, @msg, 1;
        END

        ------------------------------------------------------------------
        -- record - C2: snapshot the cost onto the line
        ------------------------------------------------------------------
        INSERT INTO stock.PartsConsumption
              (WorkOrderId, PartId, LocationId, TechnicianId, QuantityConsumed
             , UnitCostAtConsumption, SerialNumber, ConsumedAtUtc, RecordedBy)
        VALUES
              (@WorkOrderId, @PartId, @LocationId, @TechnicianId, @Quantity
             , @UnitCost, @SerialNumber, @ConsumedAtUtc, @RecordedBy);

        SET @ConsumptionId = SCOPE_IDENTITY();

        INSERT INTO stock.StockMovement
              (PartId, LocationId, MovementTypeId, Quantity, QtyOnHandAfter, UnitCost
             , WorkOrderId, ConsumptionId, MovedAtUtc, MovedBy)
        VALUES
              (@PartId, @LocationId, 1, @Quantity, @QtyAfter, @UnitCost
             , @WorkOrderId, @ConsumptionId, @ConsumedAtUtc, @RecordedBy);

        UPDATE ops.WorkOrder
        SET    TotalPartsCost = TotalPartsCost + CAST(@Quantity * @UnitCost AS DECIMAL(19,4))
             , ModifiedAtUtc  = SYSUTCDATETIME()
        WHERE  WorkOrderId = @WorkOrderId;

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/*------------------------------------------------------------------------------
  stock.usp_PartsConsumption_Reverse

  Reverses a consumption line: puts the stock back, flags the line, writes a
  RETURN movement, and reduces the work order total.

  Decision C6. Stock Control's scenario: a compressor is taken to site, the
  fault turns out to be a relay, the compressor comes back.

  The stock goes back at UnitCostAtConsumption - the cost it left at - and the
  work order total is reduced by the line's own LineTotal, NOT by the part's
  current cost. That is the bug the legacy procedure has and this one does not.
  See docs/08-refactor.md.

  @ConsumptionId  the line to reverse
  @ReversedBy     application user

  Raises:
    50116  consumption line not found
    50117  line has already been reversed
    50118  work order is closed and cannot be amended
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE stock.usp_PartsConsumption_Reverse
      @ConsumptionId BIGINT
    , @ReversedBy    NVARCHAR(128) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @ReversedBy = ISNULL(@ReversedBy, SUSER_SNAME());


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        DECLARE @WorkOrderId INT, @PartId INT, @LocationId INT
              , @Quantity DECIMAL(18,3), @UnitCost DECIMAL(19,4)
              , @LineTotal DECIMAL(19,4), @Reversed datetime2(3)
              , @StatusId TINYINT, @QtyAfter DECIMAL(18,3);

        SELECT  @WorkOrderId = pc.WorkOrderId
              , @PartId      = pc.PartId
              , @LocationId  = pc.LocationId
              , @Quantity    = pc.QuantityConsumed
              , @UnitCost    = pc.UnitCostAtConsumption
              , @LineTotal   = pc.LineTotal
              , @Reversed    = pc.ReversedAtUtc
        FROM    stock.PartsConsumption AS pc WITH (UPDLOCK, HOLDLOCK)
        WHERE   pc.ConsumptionId = @ConsumptionId;

        IF @WorkOrderId IS NULL
            THROW 50116, 'Consumption line not found.', 1;
        IF @Reversed IS NOT NULL
            THROW 50117, 'Consumption line has already been reversed.', 1;

        SELECT @StatusId = wo.WorkOrderStatusId
        FROM   ops.WorkOrder AS wo
        WHERE  wo.WorkOrderId = @WorkOrderId;

        IF ops.ufn_WorkOrderAcceptsParts(@StatusId) = 0
            THROW 50118, 'Work order is closed or cancelled and cannot be amended.', 1;

        UPDATE  stock.PartStock
        SET     QtyOnHand     = QtyOnHand + @Quantity
              , ModifiedAtUtc = SYSUTCDATETIME()
              , @QtyAfter     = QtyOnHand + @Quantity
        WHERE   PartId = @PartId AND LocationId = @LocationId;

        UPDATE  stock.PartsConsumption
        SET     ReversedAtUtc = SYSUTCDATETIME()
              , ReversedBy    = @ReversedBy
        WHERE   ConsumptionId = @ConsumptionId;

        INSERT INTO stock.StockMovement
              (PartId, LocationId, MovementTypeId, Quantity, QtyOnHandAfter, UnitCost
             , WorkOrderId, ConsumptionId, MovedBy)
        VALUES
              (@PartId, @LocationId, 2, @Quantity, @QtyAfter, @UnitCost
             , @WorkOrderId, @ConsumptionId, @ReversedBy);

        -- the line's own total, not a recomputed one
        UPDATE ops.WorkOrder
        SET    TotalPartsCost = TotalPartsCost - @LineTotal
             , ModifiedAtUtc  = SYSUTCDATETIME()
        WHERE  WorkOrderId = @WorkOrderId;

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/*------------------------------------------------------------------------------
  stock.usp_Stock_Replenish

  Applies a replenishment receipt from the purchasing feed (BR-04).

  @PartId      the part
  @LocationId  destination location
  @Quantity    quantity received
  @UnitCost    receipt cost; when supplied it updates the catalogue cost, which
               is how moving average reaches stock.Part
  @ReceivedBy  application user

  Raises: 50109 part not found, 50111 location not found or inactive,
          50113 quantity must be greater than zero.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE stock.usp_Stock_Replenish
      @PartId     INT
    , @LocationId INT
    , @Quantity   DECIMAL(18,3)
    , @UnitCost   DECIMAL(19,4)  = NULL
    , @ReceivedBy NVARCHAR(128)  = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @ReceivedBy = ISNULL(@ReceivedBy, SUSER_SNAME());


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        IF @Quantity <= 0
            THROW 50113, 'Quantity must be greater than zero.', 1;
        IF NOT EXISTS (SELECT 1 FROM stock.Part WHERE PartId = @PartId)
            THROW 50109, 'Part not found.', 1;
        IF NOT EXISTS (SELECT 1 FROM stock.StockLocation
                       WHERE LocationId = @LocationId AND IsActive = 1)
            THROW 50111, 'Stocking location not found or not active.', 1;

        IF @UnitCost IS NOT NULL
            UPDATE stock.Part SET UnitCost = @UnitCost WHERE PartId = @PartId;

        DECLARE @Cost DECIMAL(19,4) =
            ISNULL(@UnitCost, (SELECT UnitCost FROM stock.Part WHERE PartId = @PartId));

        DECLARE @QtyAfter DECIMAL(18,3);

        MERGE stock.PartStock AS tgt
        USING (SELECT @PartId AS PartId, @LocationId AS LocationId) AS src
           ON  tgt.PartId = src.PartId AND tgt.LocationId = src.LocationId
        WHEN MATCHED THEN
            UPDATE SET tgt.QtyOnHand = tgt.QtyOnHand + @Quantity
                     , tgt.ModifiedAtUtc = SYSUTCDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (PartId, LocationId, QtyOnHand) VALUES (src.PartId, src.LocationId, @Quantity);

        SELECT @QtyAfter = QtyOnHand FROM stock.PartStock
        WHERE  PartId = @PartId AND LocationId = @LocationId;

        INSERT INTO stock.StockMovement
              (PartId, LocationId, MovementTypeId, Quantity, QtyOnHandAfter, UnitCost, MovedBy)
        VALUES (@PartId, @LocationId, 3, @Quantity, @QtyAfter, @Cost, @ReceivedBy);

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
