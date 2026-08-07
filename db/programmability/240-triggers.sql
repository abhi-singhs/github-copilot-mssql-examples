/*==============================================================================
  240-triggers.sql

  Audit triggers (NFR-A1, NFR-A2).

  Both are written set-based against inserted/deleted and handle multi-row DML
  correctly. A trigger that assumes one row is the classic failure here, and it
  is what you get from a generic "write me an audit trigger" prompt - see
  docs/10-validation.md, instance 4.

  The application user comes from SESSION_CONTEXT, set by
  audit.usp_SetApplicationUser. Without it every row is attributed to the
  pooled service account, which is useless at 02:00.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  ops.trg_WorkOrder_Audit
------------------------------------------------------------------------------*/
CREATE OR ALTER TRIGGER ops.trg_WorkOrder_Audit
ON ops.WorkOrder
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    DECLARE @AppUser NVARCHAR(128) =
        CONVERT(NVARCHAR(128), SESSION_CONTEXT(N'ApplicationUser'));

    -- INSERT
    INSERT INTO audit.ChangeLog
          (TableSchema, TableName, PrimaryKeyValue, ColumnName, Operation
         , OldValue, NewValue, ApplicationUser)
    SELECT 'ops', 'WorkOrder', CAST(i.WorkOrderId AS VARCHAR(100)), NULL, 'I'
         , NULL, i.WorkOrderNumber, @AppUser
    FROM   inserted AS i
    WHERE  NOT EXISTS (SELECT 1 FROM deleted AS d WHERE d.WorkOrderId = i.WorkOrderId);

    -- DELETE
    INSERT INTO audit.ChangeLog
          (TableSchema, TableName, PrimaryKeyValue, ColumnName, Operation
         , OldValue, NewValue, ApplicationUser)
    SELECT 'ops', 'WorkOrder', CAST(d.WorkOrderId AS VARCHAR(100)), NULL, 'D'
         , d.WorkOrderNumber, NULL, @AppUser
    FROM   deleted AS d
    WHERE  NOT EXISTS (SELECT 1 FROM inserted AS i WHERE i.WorkOrderId = d.WorkOrderId);

    -- UPDATE, one row per changed column
    INSERT INTO audit.ChangeLog
          (TableSchema, TableName, PrimaryKeyValue, ColumnName, Operation
         , OldValue, NewValue, ApplicationUser)
    SELECT 'ops', 'WorkOrder', CAST(i.WorkOrderId AS VARCHAR(100)), x.ColumnName, 'U'
         , x.OldValue, x.NewValue, @AppUser
    FROM   inserted AS i
    JOIN   deleted  AS d ON d.WorkOrderId = i.WorkOrderId
    CROSS APPLY (VALUES
          ('WorkOrderStatusId', CAST(d.WorkOrderStatusId AS NVARCHAR(500)), CAST(i.WorkOrderStatusId AS NVARCHAR(500)))
        , ('Priority',          CAST(d.Priority          AS NVARCHAR(500)), CAST(i.Priority          AS NVARCHAR(500)))
        , ('CompletedAtUtc',    CONVERT(NVARCHAR(500), d.CompletedAtUtc, 126), CONVERT(NVARCHAR(500), i.CompletedAtUtc, 126))
        , ('ClosedAtUtc',       CONVERT(NVARCHAR(500), d.ClosedAtUtc, 126),    CONVERT(NVARCHAR(500), i.ClosedAtUtc, 126))
        , ('TotalPartsCost',    CAST(d.TotalPartsCost    AS NVARCHAR(500)), CAST(i.TotalPartsCost    AS NVARCHAR(500)))
        , ('SiteId',            CAST(d.SiteId            AS NVARCHAR(500)), CAST(i.SiteId            AS NVARCHAR(500)))
    ) AS x (ColumnName, OldValue, NewValue)
    WHERE  EXISTS (SELECT x.OldValue EXCEPT SELECT x.NewValue);   -- NULL-safe inequality
END
GO

/*------------------------------------------------------------------------------
  stock.trg_PartsConsumption_Audit
------------------------------------------------------------------------------*/
CREATE OR ALTER TRIGGER stock.trg_PartsConsumption_Audit
ON stock.PartsConsumption
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    DECLARE @AppUser NVARCHAR(128) =
        CONVERT(NVARCHAR(128), SESSION_CONTEXT(N'ApplicationUser'));

    INSERT INTO audit.ChangeLog
          (TableSchema, TableName, PrimaryKeyValue, ColumnName, Operation
         , OldValue, NewValue, ApplicationUser)
    SELECT 'stock', 'PartsConsumption', CAST(i.ConsumptionId AS VARCHAR(100)), NULL, 'I'
         , NULL
         , CONCAT('WO=', i.WorkOrderId, ' Part=', i.PartId,
                  ' Qty=', CAST(i.QuantityConsumed AS VARCHAR(20)),
                  ' Cost=', CAST(i.UnitCostAtConsumption AS VARCHAR(20)))
         , @AppUser
    FROM   inserted AS i
    WHERE  NOT EXISTS (SELECT 1 FROM deleted AS d WHERE d.ConsumptionId = i.ConsumptionId);

    INSERT INTO audit.ChangeLog
          (TableSchema, TableName, PrimaryKeyValue, ColumnName, Operation
         , OldValue, NewValue, ApplicationUser)
    SELECT 'stock', 'PartsConsumption', CAST(d.ConsumptionId AS VARCHAR(100)), NULL, 'D'
         , CONCAT('WO=', d.WorkOrderId, ' Part=', d.PartId,
                  ' Qty=', CAST(d.QuantityConsumed AS VARCHAR(20)))
         , NULL, @AppUser
    FROM   deleted AS d
    WHERE  NOT EXISTS (SELECT 1 FROM inserted AS i WHERE i.ConsumptionId = d.ConsumptionId);

    INSERT INTO audit.ChangeLog
          (TableSchema, TableName, PrimaryKeyValue, ColumnName, Operation
         , OldValue, NewValue, ApplicationUser)
    SELECT 'stock', 'PartsConsumption', CAST(i.ConsumptionId AS VARCHAR(100)), x.ColumnName, 'U'
         , x.OldValue, x.NewValue, @AppUser
    FROM   inserted AS i
    JOIN   deleted  AS d ON d.ConsumptionId = i.ConsumptionId
    CROSS APPLY (VALUES
          ('QuantityConsumed',      CAST(d.QuantityConsumed AS NVARCHAR(500)), CAST(i.QuantityConsumed AS NVARCHAR(500)))
        , ('UnitCostAtConsumption', CAST(d.UnitCostAtConsumption AS NVARCHAR(500)), CAST(i.UnitCostAtConsumption AS NVARCHAR(500)))
        , ('ReversedAtUtc',         CONVERT(NVARCHAR(500), d.ReversedAtUtc, 126), CONVERT(NVARCHAR(500), i.ReversedAtUtc, 126))
        , ('SerialNumber',          CAST(d.SerialNumber AS NVARCHAR(500)), CAST(i.SerialNumber AS NVARCHAR(500)))
    ) AS x (ColumnName, OldValue, NewValue)
    WHERE  EXISTS (SELECT x.OldValue EXCEPT SELECT x.NewValue);
END
GO
