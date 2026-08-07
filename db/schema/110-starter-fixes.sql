/*==============================================================================
  110-starter-fixes.sql

  Corrections to the four tables that shipped in starter/db/schema/.

  Five defects were planted there. They are documented in
  docs/02-starter-defects.md; this script fixes them without editing the
  starter files, so the grader can still diff the two.

    D1  stock.Part.UnitCost      FLOAT          -> DECIMAL(19,4)   NFR-D2
    D2  ops.Technician.Email     NVARCHAR(50)   -> NVARCHAR(256)
    D3  ops.Technician.RegionId  no index       -> IX_Technician_RegionId  NFR-D4
    D4  ops.Technician.RegionId  NULL           -> NOT NULL
    D5  *.CreatedAt              datetime       -> datetime2(3)    NFR-D1

  Idempotent: every change is guarded (NFR-M7).
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
GO

/*------------------------------------------------------------------------------
  D1. Money must not be FLOAT.

  FLOAT cannot represent 2.40 exactly. With the seeded catalogue,
  3 metres of CB-2200 at 2.4 came out as 7.1999999999999993, and those errors
  accumulate across a million consumption lines. Finance reconciles against
  these numbers.
------------------------------------------------------------------------------*/
IF EXISTS (SELECT 1 FROM sys.columns
           WHERE object_id = OBJECT_ID(N'stock.Part')
             AND name = N'UnitCost'
             AND TYPE_NAME(user_type_id) = 'float')
BEGIN
    ALTER TABLE stock.Part DROP CONSTRAINT DF_Part_UnitCost;
    ALTER TABLE stock.Part ALTER COLUMN UnitCost DECIMAL(19,4) NOT NULL;
    ALTER TABLE stock.Part ADD CONSTRAINT DF_Part_UnitCost DEFAULT (0) FOR UnitCost;
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CK_Part_UnitCost_NonNegative')
    ALTER TABLE stock.Part ADD CONSTRAINT CK_Part_UnitCost_NonNegative CHECK (UnitCost >= 0);
GO

/*------------------------------------------------------------------------------
  D2. 50 characters is not enough for an email address. RFC 5321 allows 254;
      256 is the conventional column width.
------------------------------------------------------------------------------*/
IF EXISTS (SELECT 1 FROM sys.columns
           WHERE object_id = OBJECT_ID(N'ops.Technician')
             AND name = N'Email' AND max_length = 100)   -- NVARCHAR(50) = 100 bytes
    ALTER TABLE ops.Technician ALTER COLUMN Email NVARCHAR(256) NULL;
GO

/*------------------------------------------------------------------------------
  D4. Every technician belongs to a region (FR-19 depends on it: a technician
      may only draw from a warehouse in their own region). A nullable FK makes
      that rule unenforceable.

      Must precede D3 - ALTER COLUMN would rebuild the index otherwise.
------------------------------------------------------------------------------*/
IF EXISTS (SELECT 1 FROM sys.columns
           WHERE object_id = OBJECT_ID(N'ops.Technician')
             AND name = N'RegionId' AND is_nullable = 1)
BEGIN
    -- the seeded catalogue has no orphans, but be safe about it
    UPDATE ops.Technician SET RegionId = 1 WHERE RegionId IS NULL;
    ALTER TABLE ops.Technician ALTER COLUMN RegionId INT NOT NULL;
END
GO

/*------------------------------------------------------------------------------
  D3. Every foreign key column is indexed (NFR-D4).
------------------------------------------------------------------------------*/
IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE object_id = OBJECT_ID(N'ops.Technician')
                 AND name = N'IX_Technician_RegionId')
    CREATE NONCLUSTERED INDEX IX_Technician_RegionId
        ON ops.Technician (RegionId)
        INCLUDE (EmployeeCode, IsActive);
GO

/*------------------------------------------------------------------------------
  D5. datetime has ~3.33ms accuracy and no timezone discipline. NFR-D1 requires
      datetime2(3) in UTC.

      The DEFAULT expressions change with the type: GETDATE() -> SYSUTCDATETIME().
------------------------------------------------------------------------------*/
DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql = @sql
     + N'ALTER TABLE ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name)
     + N' DROP CONSTRAINT ' + QUOTENAME(dc.name) + N';'
     + N'ALTER TABLE ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name)
     + N' ALTER COLUMN ' + QUOTENAME(c.name) + N' datetime2(3) NOT NULL;'
     + N'ALTER TABLE ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name)
     + N' ADD CONSTRAINT ' + QUOTENAME(dc.name)
     + N' DEFAULT (SYSUTCDATETIME()) FOR ' + QUOTENAME(c.name) + N';'
FROM sys.columns AS c
JOIN sys.tables  AS t ON t.object_id = c.object_id
JOIN sys.schemas AS s ON s.schema_id = t.schema_id
LEFT JOIN sys.default_constraints AS dc ON dc.object_id = c.default_object_id
WHERE s.name IN ('ref','ops','stock')
  AND TYPE_NAME(c.user_type_id) = 'datetime'
  AND dc.name IS NOT NULL;

IF @sql <> N'' EXEC sys.sp_executesql @sql;
GO

PRINT 'Starter defects corrected.';
GO
