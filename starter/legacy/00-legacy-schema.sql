/*==============================================================================
  00-legacy-schema.sql

  The legacy parts-issue island.

  Context: the purchasing system's reversal path was bolted on in 2014 with its
  own tables. It reads the shared parts catalogue (stock.Part) but keeps its own
  stock and issue records. It has been in production ever since and the nightly
  purchasing job depends on it.

  DO NOT MODIFY THESE TABLES OR usp_ConsumeParts_Legacy.
  They are the frozen reference behaviour for Challenge 8. Your refactored
  procedure must reproduce that behaviour exactly.
==============================================================================*/
USE MeridianFS;
GO

IF SCHEMA_ID(N'legacy') IS NULL EXEC (N'CREATE SCHEMA legacy AUTHORIZATION dbo;');
GO

/*------------------------------------------------------------------------------
  legacy.WorkOrderHeader
  A thin work order header. Predates the module you are building.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'legacy.WorkOrderHeader', N'U') IS NULL
BEGIN
    CREATE TABLE legacy.WorkOrderHeader
    (
        WorkOrderNo     VARCHAR(20)     NOT NULL,
        TechnicianCode  VARCHAR(10)     NULL,
        StatusCode      VARCHAR(20)     NOT NULL CONSTRAINT DF_LegacyWOH_Status DEFAULT ('OPEN'),
        TotalPartsCost  FLOAT           NOT NULL CONSTRAINT DF_LegacyWOH_Total  DEFAULT (0),
        CreatedOn       datetime        NOT NULL CONSTRAINT DF_LegacyWOH_Created DEFAULT (GETDATE()),

        CONSTRAINT PK_LegacyWorkOrderHeader PRIMARY KEY CLUSTERED (WorkOrderNo)
    );
END
GO

/*------------------------------------------------------------------------------
  legacy.StockOnHand
  Quantity on hand per part per location code. No FK to stock.Part - the two
  were never joined up.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'legacy.StockOnHand', N'U') IS NULL
BEGIN
    CREATE TABLE legacy.StockOnHand
    (
        StockOnHandId   INT             NOT NULL IDENTITY(1, 1),
        PartNumber      VARCHAR(20)     NOT NULL,
        LocationCode    VARCHAR(10)     NOT NULL,
        QtyOnHand       INT             NOT NULL CONSTRAINT DF_LegacySOH_Qty DEFAULT (0),
        LastCountedOn   datetime        NULL,

        CONSTRAINT PK_LegacyStockOnHand PRIMARY KEY CLUSTERED (StockOnHandId),
        CONSTRAINT UQ_LegacyStockOnHand UNIQUE (PartNumber, LocationCode)
    );
END
GO

/*------------------------------------------------------------------------------
  legacy.PartsIssue
  One row per part issued to a work order. Reversals flip IsReversed rather
  than deleting.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'legacy.PartsIssue', N'U') IS NULL
BEGIN
    CREATE TABLE legacy.PartsIssue
    (
        IssueId         INT             NOT NULL IDENTITY(1, 1),
        WorkOrderNo     VARCHAR(20)     NOT NULL,
        PartNumber      VARCHAR(20)     NOT NULL,
        LocationCode    VARCHAR(10)     NOT NULL,
        Qty             INT             NOT NULL,
        UnitCost        FLOAT           NOT NULL,
        LineTotal       FLOAT           NOT NULL,
        IssuedOn        datetime        NOT NULL CONSTRAINT DF_LegacyPI_IssuedOn DEFAULT (GETDATE()),
        IssuedBy        VARCHAR(50)     NOT NULL,
        IsReversed      BIT             NOT NULL CONSTRAINT DF_LegacyPI_IsReversed DEFAULT (0),
        ReversedOn      datetime        NULL,

        CONSTRAINT PK_LegacyPartsIssue PRIMARY KEY CLUSTERED (IssueId)
    );
END
GO

/*------------------------------------------------------------------------------
  legacy.fn_PartCost
  Scalar function returning the current unit cost of a part.
  Used - unwisely - inside a WHERE clause in usp_ConsumeParts_Legacy.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'legacy.fn_PartCost', N'FN') IS NOT NULL
    DROP FUNCTION legacy.fn_PartCost;
GO

CREATE FUNCTION legacy.fn_PartCost (@PartNumber VARCHAR(20))
RETURNS FLOAT
AS
BEGIN
    DECLARE @Cost FLOAT;

    SELECT @Cost = p.UnitCost
    FROM   stock.Part AS p
    WHERE  p.PartNumber = @PartNumber;

    RETURN ISNULL(@Cost, 0);
END
GO

PRINT 'Legacy island ready.';
GO
