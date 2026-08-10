/*==============================================================================
  ref.Region

  Operating regions. Slow-changing; four rows today, may reach six.

  NOTE TO PARTICIPANT
  -------------------
  The starter schema was written in a hurry by someone who has since left.
  It deploys, and the seed data loads. That does not mean it is correct.
  Challenge 2 expects you to review what you have been given, not just extend it.
==============================================================================*/
USE MeridianFS;
GO

IF OBJECT_ID(N'ref.Region', N'U') IS NULL
BEGIN
CREATE TABLE ref.Region
(
    RegionId        INT             NOT NULL IDENTITY(1, 1),
    RegionCode      CHAR(2)         NOT NULL,
    RegionName      NVARCHAR(60)    NOT NULL,
    IsActive        BIT             NOT NULL CONSTRAINT DF_Region_IsActive DEFAULT (1),
    CreatedAt       datetime        NOT NULL CONSTRAINT DF_Region_CreatedAt DEFAULT (GETDATE()),

    CONSTRAINT PK_Region        PRIMARY KEY CLUSTERED (RegionId),
    CONSTRAINT UQ_Region_Code   UNIQUE (RegionCode)
);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.extended_properties
               WHERE major_id = OBJECT_ID(N'ref.Region') AND minor_id = 0 AND name = N'MS_Description')
EXEC sys.sp_addextendedproperty
      @name = N'MS_Description'
    , @value = N'Operating regions. One region owns many technicians and many warehouses.'
    , @level0type = N'SCHEMA', @level0name = N'ref'
    , @level1type = N'TABLE',  @level1name = N'Region';
GO
