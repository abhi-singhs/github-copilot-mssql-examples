/*==============================================================================
  120-stock-core.sql

  Stocking locations, stock balances, and the movement ledger.

  DESIGN DECISIONS (see docs/01-analysis.md)
  ------------------------------------------
  C1  Negative stock: NOT permitted. Finance wins - a negative balance is a
      data error that reaches the balance sheet. Operations' real requirement
      is "never block the technician", which is met by an explicit
      unreconciled-issue path rather than by corrupting the balance.
      Enforced by CK_PartStock_NonNegative.

  C4  Quantity: DECIMAL(18,3). Stock Control issues cable in metres and
      refrigerant in kilograms; FR-16's "whole number of units" is wrong for a
      third of the catalogue. Whole-unit parts are constrained per part via
      Part.AllowsFractionalQty.

  C6  Returns: modelled as a movement of type RETURN plus a reversal flag on
      the consumption line. Stock goes back at the cost it left at.

  Stock is held as BOTH a maintained balance (PartStock) and a full ledger
  (StockMovement). The balance answers "what is on hand now" in one seek; the
  ledger answers "what touched this location in March", which is the whole
  reason Stock Control asked for this system. They are kept consistent inside
  the same transaction.
==============================================================================*/
USE MeridianFS;
GO

/*------------------------------------------------------------------------------
  Part attributes that the starter table did not carry.
------------------------------------------------------------------------------*/
IF COL_LENGTH(N'stock.Part', N'AllowsFractionalQty') IS NULL
    ALTER TABLE stock.Part ADD AllowsFractionalQty BIT NOT NULL
        CONSTRAINT DF_Part_AllowsFractionalQty DEFAULT (0);
GO

IF COL_LENGTH(N'stock.Part', N'IsSerialised') IS NULL
    ALTER TABLE stock.Part ADD IsSerialised BIT NOT NULL
        CONSTRAINT DF_Part_IsSerialised DEFAULT (0);
GO

/*------------------------------------------------------------------------------
  stock.LocationType
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'stock.LocationType', N'U') IS NULL
BEGIN
    CREATE TABLE stock.LocationType
    (
        LocationTypeId  TINYINT      NOT NULL,
        TypeCode        VARCHAR(10)  NOT NULL,
        TypeName        NVARCHAR(40) NOT NULL,

        CONSTRAINT PK_LocationType      PRIMARY KEY CLUSTERED (LocationTypeId),
        CONSTRAINT UQ_LocationType_Code UNIQUE (TypeCode)
    );
END
GO

/*------------------------------------------------------------------------------
  stock.StockLocation

  A van belongs to exactly one technician (FR-10); a warehouse belongs to none.
  CK_StockLocation_TechnicianByType enforces that pairing declaratively rather
  than leaving it to procedure code.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'stock.StockLocation', N'U') IS NULL
BEGIN
    CREATE TABLE stock.StockLocation
    (
        LocationId      INT           NOT NULL IDENTITY(1,1),
        LocationCode    VARCHAR(10)   NOT NULL,
        LocationName    NVARCHAR(80)  NOT NULL,
        LocationTypeId  TINYINT       NOT NULL,
        RegionId        INT           NOT NULL,
        TechnicianId    INT           NULL,
        IsActive        BIT           NOT NULL CONSTRAINT DF_StockLocation_IsActive DEFAULT (1),
        CreatedAtUtc    datetime2(3)  NOT NULL CONSTRAINT DF_StockLocation_Created DEFAULT (SYSUTCDATETIME()),

        CONSTRAINT PK_StockLocation             PRIMARY KEY CLUSTERED (LocationId),
        CONSTRAINT UQ_StockLocation_Code        UNIQUE (LocationCode),
        CONSTRAINT FK_StockLocation_Type        FOREIGN KEY (LocationTypeId) REFERENCES stock.LocationType (LocationTypeId),
        CONSTRAINT FK_StockLocation_Region      FOREIGN KEY (RegionId)       REFERENCES ref.Region (RegionId),
        CONSTRAINT FK_StockLocation_Technician  FOREIGN KEY (TechnicianId)   REFERENCES ops.Technician (TechnicianId),
        CONSTRAINT CK_StockLocation_TechnicianByType CHECK
            (   (LocationTypeId = 1 AND TechnicianId IS NULL)      -- warehouse
             OR (LocationTypeId = 2 AND TechnicianId IS NOT NULL)  -- van
            )
    );

    CREATE UNIQUE INDEX UX_StockLocation_Technician
        ON stock.StockLocation (TechnicianId) WHERE TechnicianId IS NOT NULL;
    CREATE INDEX IX_StockLocation_RegionId     ON stock.StockLocation (RegionId);
    CREATE INDEX IX_StockLocation_LocationTypeId ON stock.StockLocation (LocationTypeId);
END
GO

/*------------------------------------------------------------------------------
  stock.PartStock

  Current balance per part per location. The clustered PK is the access path
  used by every consumption - a single seek under UPDLOCK.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'stock.PartStock', N'U') IS NULL
BEGIN
    CREATE TABLE stock.PartStock
    (
        PartId          INT             NOT NULL,
        LocationId      INT             NOT NULL,
        QtyOnHand       DECIMAL(18,3)   NOT NULL CONSTRAINT DF_PartStock_QtyOnHand DEFAULT (0),
        ReorderPoint    DECIMAL(18,3)   NOT NULL CONSTRAINT DF_PartStock_ReorderPoint DEFAULT (0),
        LastCountedUtc  datetime2(3)    NULL,
        ModifiedAtUtc   datetime2(3)    NOT NULL CONSTRAINT DF_PartStock_Modified DEFAULT (SYSUTCDATETIME()),

        CONSTRAINT PK_PartStock            PRIMARY KEY CLUSTERED (PartId, LocationId),
        CONSTRAINT FK_PartStock_Part       FOREIGN KEY (PartId)     REFERENCES stock.Part (PartId),
        CONSTRAINT FK_PartStock_Location   FOREIGN KEY (LocationId) REFERENCES stock.StockLocation (LocationId),
        -- C1: Finance wins. A negative balance is a data error, not a state.
        CONSTRAINT CK_PartStock_NonNegative    CHECK (QtyOnHand >= 0),
        CONSTRAINT CK_PartStock_ReorderPoint   CHECK (ReorderPoint >= 0)
    );

    CREATE INDEX IX_PartStock_LocationId ON stock.PartStock (LocationId) INCLUDE (QtyOnHand);
    CREATE INDEX IX_PartStock_BelowReorder
        ON stock.PartStock (LocationId, PartId) INCLUDE (QtyOnHand, ReorderPoint);
END
GO

/*------------------------------------------------------------------------------
  stock.MovementType
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'stock.MovementType', N'U') IS NULL
BEGIN
    CREATE TABLE stock.MovementType
    (
        MovementTypeId  TINYINT      NOT NULL,
        TypeCode        VARCHAR(20)  NOT NULL,
        TypeName        NVARCHAR(40) NOT NULL,
        SignConvention  SMALLINT     NOT NULL,   -- -1 reduces stock, +1 increases

        CONSTRAINT PK_MovementType      PRIMARY KEY CLUSTERED (MovementTypeId),
        CONSTRAINT UQ_MovementType_Code UNIQUE (TypeCode),
        CONSTRAINT CK_MovementType_Sign CHECK (SignConvention IN (-1, 1))
    );
END
GO

/*------------------------------------------------------------------------------
  stock.StockMovement

  The ledger. Append-only in practice: nothing in this module updates or
  deletes a movement. Answers Stock Control's variance question (FR-24).
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'stock.StockMovement', N'U') IS NULL
BEGIN
    CREATE TABLE stock.StockMovement
    (
        MovementId      BIGINT          NOT NULL IDENTITY(1,1),
        PartId          INT             NOT NULL,
        LocationId      INT             NOT NULL,
        MovementTypeId  TINYINT         NOT NULL,
        Quantity        DECIMAL(18,3)   NOT NULL,   -- always positive; direction comes from the type
        QtyOnHandAfter  DECIMAL(18,3)   NOT NULL,
        UnitCost        DECIMAL(19,4)   NOT NULL,
        WorkOrderId     INT             NULL,
        ConsumptionId   BIGINT          NULL,
        MovedAtUtc      datetime2(3)    NOT NULL CONSTRAINT DF_StockMovement_MovedAt DEFAULT (SYSUTCDATETIME()),
        MovedBy         NVARCHAR(128)   NOT NULL,

        CONSTRAINT PK_StockMovement          PRIMARY KEY CLUSTERED (MovementId),
        CONSTRAINT FK_StockMovement_Part     FOREIGN KEY (PartId)         REFERENCES stock.Part (PartId),
        CONSTRAINT FK_StockMovement_Location FOREIGN KEY (LocationId)     REFERENCES stock.StockLocation (LocationId),
        CONSTRAINT FK_StockMovement_Type     FOREIGN KEY (MovementTypeId) REFERENCES stock.MovementType (MovementTypeId),
        CONSTRAINT CK_StockMovement_Quantity CHECK (Quantity > 0)
    );

    CREATE INDEX IX_StockMovement_PartLocationDate
        ON stock.StockMovement (PartId, LocationId, MovedAtUtc)
        INCLUDE (MovementTypeId, Quantity, QtyOnHandAfter);
    CREATE INDEX IX_StockMovement_LocationDate
        ON stock.StockMovement (LocationId, MovedAtUtc) INCLUDE (PartId, Quantity);
    CREATE INDEX IX_StockMovement_MovementTypeId ON stock.StockMovement (MovementTypeId);
    CREATE INDEX IX_StockMovement_WorkOrderId
        ON stock.StockMovement (WorkOrderId) WHERE WorkOrderId IS NOT NULL;
END
GO
