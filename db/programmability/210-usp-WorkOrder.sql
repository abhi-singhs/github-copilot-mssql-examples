/*==============================================================================
  210-usp-WorkOrder.sql

  Work order lifecycle procedures.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  ops.usp_WorkOrder_Create

  Raises a work order against a service site and allocates its number.

  @SiteId            the service site (FR-01)
  @Priority          Low | Normal | High | Emergency (FR-05)
  @FaultDescription  free text, optional
  @ScheduledStartUtc UTC, optional
  @CompletedAtUtc    UTC, optional - set when raising paperwork after the fact
                     for an emergency call-out that has already happened
  @CreatedBy         application user
  @WorkOrderId       OUTPUT, the new identity
  @WorkOrderNumber   OUTPUT, the allocated number

  Raises: 50101 site not found, 50102 site inactive.

  Number allocation takes the sequence row under UPDLOCK/HOLDLOCK so two
  concurrent callers in the same region cannot be handed the same number.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE ops.usp_WorkOrder_Create
      @SiteId             INT
    , @Priority           VARCHAR(10)   = 'Normal'
    , @FaultDescription   NVARCHAR(500) = NULL
    , @ScheduledStartUtc  datetime2(3)  = NULL
    , @CompletedAtUtc     datetime2(3)  = NULL
    , @CreatedBy          NVARCHAR(128) = NULL
    , @WorkOrderId        INT           = NULL OUTPUT
    , @WorkOrderNumber    VARCHAR(20)   = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @CreatedBy = ISNULL(@CreatedBy, SUSER_SNAME());


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        DECLARE @RegionId INT, @RegionCode CHAR(2), @IsActive BIT, @Next INT;

        SELECT  @RegionId   = ss.RegionId
              , @RegionCode = r.RegionCode
              , @IsActive   = ss.IsActive
        FROM    ops.ServiceSite AS ss
        JOIN    ref.Region      AS r ON r.RegionId = ss.RegionId
        WHERE   ss.SiteId = @SiteId;

        IF @RegionId IS NULL
            THROW 50101, 'Service site not found.', 1;
        IF @IsActive = 0
            THROW 50102, 'Service site is not active.', 1;

        -- serialise number allocation for this region only
        UPDATE  ops.WorkOrderNumberSequence
        SET     @Next = NextValue, NextValue = NextValue + 1
        WHERE   RegionId = @RegionId;

        SET @WorkOrderNumber = 'WO-' + @RegionCode + '-'
                             + RIGHT('000000' + CAST(@Next AS VARCHAR(7)), 6);

        INSERT INTO ops.WorkOrder
              (WorkOrderNumber, SiteId, WorkOrderStatusId, Priority, FaultDescription
             , ScheduledStartUtc, CompletedAtUtc, CreatedBy)
        VALUES
              (@WorkOrderNumber, @SiteId
             , CASE WHEN @CompletedAtUtc IS NOT NULL THEN 4 ELSE 1 END   -- COMPLETED : DRAFT
             , @Priority, @FaultDescription, @ScheduledStartUtc, @CompletedAtUtc, @CreatedBy);

        SET @WorkOrderId = CAST(SCOPE_IDENTITY() AS INT);

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/*------------------------------------------------------------------------------
  ops.usp_WorkOrder_AssignTechnician

  Assigns a technician to a work order, or promotes an existing assignment to
  primary. Supports multi-technician jobs (decision C7).

  @WorkOrderId   the work order
  @TechnicianId  the technician
  @IsPrimary     1 to make this the primary technician, demoting any other
  @AssignedBy    application user

  Raises: 50103 work order not found, 50104 technician not found or inactive,
          50105 work order is closed or cancelled.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE ops.usp_WorkOrder_AssignTechnician
      @WorkOrderId   INT
    , @TechnicianId  INT
    , @IsPrimary     BIT = 1
    , @AssignedBy    NVARCHAR(128) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @AssignedBy = ISNULL(@AssignedBy, SUSER_SNAME());


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        DECLARE @StatusId TINYINT;

        SELECT @StatusId = wo.WorkOrderStatusId
        FROM   ops.WorkOrder AS wo WITH (UPDLOCK, HOLDLOCK)
        WHERE  wo.WorkOrderId = @WorkOrderId;

        IF @StatusId IS NULL
            THROW 50103, 'Work order not found.', 1;

        IF NOT EXISTS (SELECT 1 FROM ops.Technician
                       WHERE TechnicianId = @TechnicianId AND IsActive = 1)
            THROW 50104, 'Technician not found or not active.', 1;

        IF @StatusId IN (5, 9)
            THROW 50105, 'Work order is closed or cancelled and cannot be reassigned.', 1;

        IF @IsPrimary = 1
            UPDATE ops.WorkOrderTechnician
            SET    IsPrimary = 0
            WHERE  WorkOrderId = @WorkOrderId AND IsPrimary = 1 AND TechnicianId <> @TechnicianId;

        MERGE ops.WorkOrderTechnician AS tgt
        USING (SELECT @WorkOrderId AS WorkOrderId, @TechnicianId AS TechnicianId) AS src
           ON  tgt.WorkOrderId = src.WorkOrderId AND tgt.TechnicianId = src.TechnicianId
        WHEN MATCHED THEN
            UPDATE SET tgt.IsPrimary = @IsPrimary
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (WorkOrderId, TechnicianId, IsPrimary, AssignedBy)
            VALUES (src.WorkOrderId, src.TechnicianId, @IsPrimary, @AssignedBy);

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/*------------------------------------------------------------------------------
  ops.usp_WorkOrder_Complete

  Marks a work order COMPLETED. Parts may still be recorded against it for the
  late-entry window (decision C3); ops.usp_WorkOrder_CloseElapsed makes it
  immutable afterwards.

  @WorkOrderId     the work order
  @CompletedAtUtc  UTC completion time, defaults to now
  @CompletedBy     application user

  Raises: 50103 work order not found, 50106 no technician assigned (BR-01),
          50107 already closed or cancelled.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE ops.usp_WorkOrder_Complete
      @WorkOrderId    INT
    , @CompletedAtUtc datetime2(3)  = NULL
    , @CompletedBy    NVARCHAR(128) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @CompletedAtUtc = ISNULL(@CompletedAtUtc, SYSUTCDATETIME());
    SET @CompletedBy    = ISNULL(@CompletedBy, SUSER_SNAME());


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        DECLARE @StatusId TINYINT;

        SELECT @StatusId = wo.WorkOrderStatusId
        FROM   ops.WorkOrder AS wo WITH (UPDLOCK, HOLDLOCK)
        WHERE  wo.WorkOrderId = @WorkOrderId;

        IF @StatusId IS NULL
            THROW 50103, 'Work order not found.', 1;
        IF @StatusId IN (5, 9)
            THROW 50107, 'Work order is already closed or cancelled.', 1;

        -- BR-01
        IF NOT EXISTS (SELECT 1 FROM ops.WorkOrderTechnician WHERE WorkOrderId = @WorkOrderId)
            THROW 50106, 'Work order cannot be completed with no technician assigned.', 1;

        UPDATE ops.WorkOrder
        SET    WorkOrderStatusId = 4
             , CompletedAtUtc    = @CompletedAtUtc
             , ActualStartUtc    = ISNULL(ActualStartUtc, @CompletedAtUtc)
             , ModifiedAtUtc     = SYSUTCDATETIME()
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
  ops.usp_WorkOrder_CloseElapsed

  Closes work orders completed more than @WindowHours ago, making them
  read-only. This is the second half of decision C3 - the late-entry window
  Support asked for, bounded rather than open-ended.

  Intended to run on a schedule.

  @WindowHours  the late-entry window, default 48 (two working days)
  @Closed       OUTPUT, number of work orders closed

  Raises: nothing.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE ops.usp_WorkOrder_CloseElapsed
      @WindowHours INT = 48
    , @Closed      INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        UPDATE ops.WorkOrder
        SET    WorkOrderStatusId = 5
             , ClosedAtUtc       = SYSUTCDATETIME()
             , ModifiedAtUtc     = SYSUTCDATETIME()
        WHERE  WorkOrderStatusId = 4
          AND  CompletedAtUtc IS NOT NULL
          AND  CompletedAtUtc <= DATEADD(HOUR, -@WindowHours, SYSUTCDATETIME());

        SET @Closed = @@ROWCOUNT;

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
