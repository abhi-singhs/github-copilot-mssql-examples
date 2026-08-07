/*==============================================================================
  130-ops-workorder.sql

  Customers, service sites, work orders, and technician assignment.

  DESIGN DECISIONS
  ----------------
  C3  The 48-hour late-entry window. FR-07 says a completed work order is
      read-only; Support says techs write their cards up the next morning and
      locking immediately loses the data. Both are satisfied by separating
      COMPLETED from CLOSED: parts may still be added while COMPLETED, and the
      work order becomes immutable at CLOSED. A scheduled job closes anything
      completed more than 48 hours ago. FR-07's "closed" conflated two states.

  C7  Multi-technician work orders. Ops described two-person chiller jobs.
      Modelled as WorkOrderTechnician (many-to-many) with one primary, rather
      than a single TechnicianId. Consumption records which technician actually
      fitted the part.

  C5/C9 Retention. Work orders purge at 18 months (FR-08); audit is retained
      seven years (NFR-A4). They are different tables in different schemas and
      the audit trail carries no FK back to the work order, so the purge cannot
      cascade into it. The forwarded email asked whether someone should check
      this. Someone did.
==============================================================================*/
USE MeridianFS;
GO

IF OBJECT_ID(N'ops.Customer', N'U') IS NULL
BEGIN
    CREATE TABLE ops.Customer
    (
        CustomerId    INT           NOT NULL IDENTITY(1,1),
        CustomerCode  VARCHAR(15)   NOT NULL,
        CustomerName  NVARCHAR(120) NOT NULL,
        IsActive      BIT           NOT NULL CONSTRAINT DF_Customer_IsActive DEFAULT (1),
        CreatedAtUtc  datetime2(3)  NOT NULL CONSTRAINT DF_Customer_Created DEFAULT (SYSUTCDATETIME()),

        CONSTRAINT PK_Customer      PRIMARY KEY CLUSTERED (CustomerId),
        CONSTRAINT UQ_Customer_Code UNIQUE (CustomerCode)
    );
END
GO

IF OBJECT_ID(N'ops.ServiceSite', N'U') IS NULL
BEGIN
    CREATE TABLE ops.ServiceSite
    (
        SiteId        INT           NOT NULL IDENTITY(1,1),
        SiteCode      VARCHAR(15)   NOT NULL,
        SiteName      NVARCHAR(120) NOT NULL,
        CustomerId    INT           NOT NULL,
        RegionId      INT           NOT NULL,
        IsActive      BIT           NOT NULL CONSTRAINT DF_ServiceSite_IsActive DEFAULT (1),
        CreatedAtUtc  datetime2(3)  NOT NULL CONSTRAINT DF_ServiceSite_Created DEFAULT (SYSUTCDATETIME()),

        CONSTRAINT PK_ServiceSite          PRIMARY KEY CLUSTERED (SiteId),
        CONSTRAINT UQ_ServiceSite_Code     UNIQUE (SiteCode),
        CONSTRAINT FK_ServiceSite_Customer FOREIGN KEY (CustomerId) REFERENCES ops.Customer (CustomerId),
        CONSTRAINT FK_ServiceSite_Region   FOREIGN KEY (RegionId)   REFERENCES ref.Region (RegionId)
    );

    CREATE INDEX IX_ServiceSite_CustomerId ON ops.ServiceSite (CustomerId);
    CREATE INDEX IX_ServiceSite_RegionId   ON ops.ServiceSite (RegionId);
END
GO

/*------------------------------------------------------------------------------
  ops.WorkOrder

  WorkOrderNumber format WO-<region>-<6 digits> (FR-02) is enforced by a CHECK
  rather than trusted to the procedure that generates it.

  TotalPartsCost is a maintained aggregate, not a computed column: it must be
  the sum of the costs *as snapshotted*, and recomputing it from current part
  costs is exactly the bug the legacy procedure has.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'ops.WorkOrder', N'U') IS NULL
BEGIN
    CREATE TABLE ops.WorkOrder
    (
        WorkOrderId        INT            NOT NULL IDENTITY(1,1),
        WorkOrderNumber    VARCHAR(20)    NOT NULL,
        SiteId             INT            NOT NULL,
        WorkOrderStatusId  TINYINT        NOT NULL,
        Priority           VARCHAR(10)    NOT NULL CONSTRAINT DF_WorkOrder_Priority DEFAULT ('Normal'),
        FaultDescription   NVARCHAR(500)  NULL,
        ScheduledStartUtc  datetime2(3)   NULL,
        ActualStartUtc     datetime2(3)   NULL,
        CompletedAtUtc     datetime2(3)   NULL,
        ClosedAtUtc        datetime2(3)   NULL,
        TotalPartsCost     DECIMAL(19,4)  NOT NULL CONSTRAINT DF_WorkOrder_TotalPartsCost DEFAULT (0),
        CreatedAtUtc       datetime2(3)   NOT NULL CONSTRAINT DF_WorkOrder_Created DEFAULT (SYSUTCDATETIME()),
        CreatedBy          NVARCHAR(128)  NOT NULL CONSTRAINT DF_WorkOrder_CreatedBy DEFAULT (SUSER_SNAME()),
        ModifiedAtUtc      datetime2(3)   NOT NULL CONSTRAINT DF_WorkOrder_Modified DEFAULT (SYSUTCDATETIME()),
        RowVersion         rowversion     NOT NULL,

        CONSTRAINT PK_WorkOrder         PRIMARY KEY CLUSTERED (WorkOrderId),
        CONSTRAINT UQ_WorkOrder_Number  UNIQUE (WorkOrderNumber),
        CONSTRAINT FK_WorkOrder_Site    FOREIGN KEY (SiteId)            REFERENCES ops.ServiceSite (SiteId),
        CONSTRAINT FK_WorkOrder_Status  FOREIGN KEY (WorkOrderStatusId) REFERENCES ref.WorkOrderStatus (WorkOrderStatusId),
        CONSTRAINT CK_WorkOrder_Priority CHECK (Priority IN ('Low','Normal','High','Emergency')),
        CONSTRAINT CK_WorkOrder_Number   CHECK (WorkOrderNumber LIKE 'WO-[A-Z][A-Z]-[0-9][0-9][0-9][0-9][0-9][0-9]'),
        CONSTRAINT CK_WorkOrder_TotalPartsCost CHECK (TotalPartsCost >= 0),
        -- C3: CLOSED implies COMPLETED, and closure never precedes completion.
        CONSTRAINT CK_WorkOrder_ClosedAfterCompleted CHECK
            (ClosedAtUtc IS NULL OR (CompletedAtUtc IS NOT NULL AND ClosedAtUtc >= CompletedAtUtc))
    );

    CREATE INDEX IX_WorkOrder_SiteId            ON ops.WorkOrder (SiteId);
    CREATE INDEX IX_WorkOrder_WorkOrderStatusId ON ops.WorkOrder (WorkOrderStatusId)
        INCLUDE (WorkOrderNumber, CompletedAtUtc);
    CREATE INDEX IX_WorkOrder_CompletedAtUtc    ON ops.WorkOrder (CompletedAtUtc)
        WHERE CompletedAtUtc IS NOT NULL;
END
GO

/*------------------------------------------------------------------------------
  ops.WorkOrderTechnician   (C7)

  The filtered unique index allows exactly one primary technician per work
  order while permitting any number of assistants.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'ops.WorkOrderTechnician', N'U') IS NULL
BEGIN
    CREATE TABLE ops.WorkOrderTechnician
    (
        WorkOrderId   INT           NOT NULL,
        TechnicianId  INT           NOT NULL,
        IsPrimary     BIT           NOT NULL CONSTRAINT DF_WorkOrderTechnician_IsPrimary DEFAULT (0),
        AssignedAtUtc datetime2(3)  NOT NULL CONSTRAINT DF_WorkOrderTechnician_Assigned DEFAULT (SYSUTCDATETIME()),
        AssignedBy    NVARCHAR(128) NOT NULL CONSTRAINT DF_WorkOrderTechnician_AssignedBy DEFAULT (SUSER_SNAME()),

        CONSTRAINT PK_WorkOrderTechnician            PRIMARY KEY CLUSTERED (WorkOrderId, TechnicianId),
        CONSTRAINT FK_WorkOrderTechnician_WorkOrder  FOREIGN KEY (WorkOrderId)  REFERENCES ops.WorkOrder (WorkOrderId),
        CONSTRAINT FK_WorkOrderTechnician_Technician FOREIGN KEY (TechnicianId) REFERENCES ops.Technician (TechnicianId)
    );

    CREATE UNIQUE INDEX UX_WorkOrderTechnician_Primary
        ON ops.WorkOrderTechnician (WorkOrderId) WHERE IsPrimary = 1;
    CREATE INDEX IX_WorkOrderTechnician_TechnicianId
        ON ops.WorkOrderTechnician (TechnicianId);
END
GO

/*------------------------------------------------------------------------------
  ops.WorkOrderNumberSequence

  One row per region. FR-02's sequence is per region, so a single global
  sequence object will not do.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'ops.WorkOrderNumberSequence', N'U') IS NULL
BEGIN
    CREATE TABLE ops.WorkOrderNumberSequence
    (
        RegionId    INT NOT NULL,
        NextValue   INT NOT NULL CONSTRAINT DF_WorkOrderNumberSequence_Next DEFAULT (1),

        CONSTRAINT PK_WorkOrderNumberSequence PRIMARY KEY CLUSTERED (RegionId),
        CONSTRAINT FK_WorkOrderNumberSequence_Region FOREIGN KEY (RegionId) REFERENCES ref.Region (RegionId),
        CONSTRAINT CK_WorkOrderNumberSequence_Range  CHECK (NextValue BETWEEN 1 AND 999999)
    );
END
GO
