/*==============================================================================
  ref.WorkOrderStatus

  Lookup for the work order lifecycle. See FR-04 in the business requirement.

  The status codes are stable and referenced by integration partners, so the
  codes themselves must not change. The set of statuses may grow.
==============================================================================*/
USE MeridianFS;
GO

IF OBJECT_ID(N'ref.WorkOrderStatus', N'U') IS NULL
BEGIN
CREATE TABLE ref.WorkOrderStatus
(
    WorkOrderStatusId   TINYINT         NOT NULL,
    StatusCode          VARCHAR(20)     NOT NULL,
    StatusName          NVARCHAR(40)    NOT NULL,
    SortOrder           TINYINT         NOT NULL,
    IsTerminal          BIT             NOT NULL CONSTRAINT DF_WorkOrderStatus_IsTerminal DEFAULT (0),

    CONSTRAINT PK_WorkOrderStatus       PRIMARY KEY CLUSTERED (WorkOrderStatusId),
    CONSTRAINT UQ_WorkOrderStatus_Code  UNIQUE (StatusCode)
);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.extended_properties
               WHERE major_id = OBJECT_ID(N'ref.WorkOrderStatus') AND minor_id = 0 AND name = N'MS_Description')
EXEC sys.sp_addextendedproperty
      @name = N'MS_Description'
    , @value = N'Work order lifecycle statuses. Codes are referenced by external systems and are immutable.'
    , @level0type = N'SCHEMA', @level0name = N'ref'
    , @level1type = N'TABLE',  @level1name = N'WorkOrderStatus';
GO
