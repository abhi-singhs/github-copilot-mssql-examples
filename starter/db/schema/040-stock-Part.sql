/*==============================================================================
  stock.Part

  The parts catalogue. ~14,000 rows today, projected 22,000.

  PartNumber is alphanumeric, up to 20 characters, and case-insensitive
  (FR-13). The database collation is CI, so equality comparison already
  ignores case.
==============================================================================*/
USE MeridianFS;
GO

IF OBJECT_ID(N'stock.Part', N'U') IS NULL
BEGIN
CREATE TABLE stock.Part
(
    PartId          INT             NOT NULL IDENTITY(1, 1),
    PartNumber      VARCHAR(20)     NOT NULL,
    Description     NVARCHAR(200)   NOT NULL,
    UnitOfMeasure   VARCHAR(10)     NOT NULL CONSTRAINT DF_Part_UnitOfMeasure DEFAULT ('EA'),
    UnitCost        FLOAT           NOT NULL CONSTRAINT DF_Part_UnitCost DEFAULT (0),
    IsDiscontinued  BIT             NOT NULL CONSTRAINT DF_Part_IsDiscontinued DEFAULT (0),
    CreatedAt       datetime        NOT NULL CONSTRAINT DF_Part_CreatedAt DEFAULT (GETDATE()),

    CONSTRAINT PK_Part              PRIMARY KEY CLUSTERED (PartId),
    CONSTRAINT UQ_Part_PartNumber   UNIQUE (PartNumber)
);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.extended_properties
               WHERE major_id = OBJECT_ID(N'stock.Part') AND minor_id = 0 AND name = N'MS_Description')
EXEC sys.sp_addextendedproperty
      @name = N'MS_Description'
    , @value = N'Parts catalogue. UnitCost is maintained by the purchasing system feed.'
    , @level0type = N'SCHEMA', @level0name = N'stock'
    , @level1type = N'TABLE',  @level1name = N'Part';
GO
