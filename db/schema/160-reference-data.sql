/*==============================================================================
  160-reference-data.sql

  Reference rows for the tables added by the solution. Deterministic; part of
  the schema rather than the seed because the module cannot function without
  them.
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
GO

MERGE stock.LocationType AS tgt
USING (VALUES
      (1, 'WAREHOUSE', N'Regional warehouse')
    , (2, 'VAN',       N'Technician van')
) AS src (LocationTypeId, TypeCode, TypeName)
   ON tgt.LocationTypeId = src.LocationTypeId
WHEN MATCHED THEN UPDATE SET tgt.TypeCode = src.TypeCode, tgt.TypeName = src.TypeName
WHEN NOT MATCHED BY TARGET THEN
    INSERT (LocationTypeId, TypeCode, TypeName) VALUES (src.LocationTypeId, src.TypeCode, src.TypeName);
GO

MERGE stock.MovementType AS tgt
USING (VALUES
      (1, 'CONSUMPTION',   N'Consumed on a work order',  -1)
    , (2, 'RETURN',        N'Returned from a work order', 1)
    , (3, 'REPLENISHMENT', N'Replenishment receipt',      1)
    , (4, 'ADJUSTMENT_UP', N'Stock count adjustment up',  1)
    , (5, 'ADJUSTMENT_DN', N'Stock count adjustment down',-1)
    , (6, 'TRANSFER_IN',   N'Transfer in',                1)
    , (7, 'TRANSFER_OUT',  N'Transfer out',              -1)
) AS src (MovementTypeId, TypeCode, TypeName, SignConvention)
   ON tgt.MovementTypeId = src.MovementTypeId
WHEN MATCHED THEN UPDATE SET
      tgt.TypeCode = src.TypeCode
    , tgt.TypeName = src.TypeName
    , tgt.SignConvention = src.SignConvention
WHEN NOT MATCHED BY TARGET THEN
    INSERT (MovementTypeId, TypeCode, TypeName, SignConvention)
    VALUES (src.MovementTypeId, src.TypeCode, src.TypeName, src.SignConvention);
GO

/*------------------------------------------------------------------------------
  Which parts may be issued fractionally (C4).
  Metres and kilograms may; each may not.
------------------------------------------------------------------------------*/
UPDATE stock.Part
SET    AllowsFractionalQty = CASE WHEN UnitOfMeasure IN ('M','KG','L') THEN 1 ELSE 0 END
WHERE  AllowsFractionalQty <> CASE WHEN UnitOfMeasure IN ('M','KG','L') THEN 1 ELSE 0 END;
GO

/*------------------------------------------------------------------------------
  Serialised parts (C8): compressors, motors, and controllers.
------------------------------------------------------------------------------*/
UPDATE stock.Part
SET    IsSerialised = 1
WHERE  PartNumber IN ('HV-1120','HV-2075','BA-0090','HV-9001')
  AND  IsSerialised = 0;
GO

/*------------------------------------------------------------------------------
  One sequence row per region (FR-02).
------------------------------------------------------------------------------*/
INSERT INTO ops.WorkOrderNumberSequence (RegionId, NextValue)
SELECT r.RegionId, 1
FROM   ref.Region AS r
WHERE  NOT EXISTS (SELECT 1 FROM ops.WorkOrderNumberSequence AS s WHERE s.RegionId = r.RegionId);
GO
