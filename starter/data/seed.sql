/*==============================================================================
  seed.sql

  Small, deterministic seed data.

  Deterministic on purpose (NFR-T2): fixed identity values, fixed dates, fixed
  costs. Your characterization tests in Challenge 8 depend on these numbers not
  moving. Re-running this script resets the seeded rows to their original state
  but leaves anything you have added alone.

  For volume data, see generate-volume.sql.
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
GO

/*------------------------------------------------------------------------------
  ref.Region
------------------------------------------------------------------------------*/
SET IDENTITY_INSERT ref.Region ON;

MERGE ref.Region AS tgt
USING (VALUES
      (1, 'NW', N'North West',  1)
    , (2, 'MD', N'Midlands',    1)
    , (3, 'SE', N'South East',  1)
    , (4, 'SW', N'South West',  1)
) AS src (RegionId, RegionCode, RegionName, IsActive)
   ON tgt.RegionId = src.RegionId
WHEN MATCHED THEN UPDATE SET
      tgt.RegionCode = src.RegionCode
    , tgt.RegionName = src.RegionName
    , tgt.IsActive   = src.IsActive
WHEN NOT MATCHED BY TARGET THEN
    INSERT (RegionId, RegionCode, RegionName, IsActive, CreatedAt)
    VALUES (src.RegionId, src.RegionCode, src.RegionName, src.IsActive, '2026-01-01T00:00:00');

SET IDENTITY_INSERT ref.Region OFF;
GO

/*------------------------------------------------------------------------------
  ref.WorkOrderStatus   (FR-04)
------------------------------------------------------------------------------*/
MERGE ref.WorkOrderStatus AS tgt
USING (VALUES
      (1, 'DRAFT',       N'Draft',        1, 0)
    , (2, 'SCHEDULED',   N'Scheduled',    2, 0)
    , (3, 'IN_PROGRESS', N'In Progress',  3, 0)
    , (4, 'COMPLETED',   N'Completed',    4, 0)
    , (5, 'CLOSED',      N'Closed',       5, 1)
    , (9, 'CANCELLED',   N'Cancelled',   99, 1)
) AS src (WorkOrderStatusId, StatusCode, StatusName, SortOrder, IsTerminal)
   ON tgt.WorkOrderStatusId = src.WorkOrderStatusId
WHEN MATCHED THEN UPDATE SET
      tgt.StatusCode = src.StatusCode
    , tgt.StatusName = src.StatusName
    , tgt.SortOrder  = src.SortOrder
    , tgt.IsTerminal = src.IsTerminal
WHEN NOT MATCHED BY TARGET THEN
    INSERT (WorkOrderStatusId, StatusCode, StatusName, SortOrder, IsTerminal)
    VALUES (src.WorkOrderStatusId, src.StatusCode, src.StatusName, src.SortOrder, src.IsTerminal);
GO

/*------------------------------------------------------------------------------
  ops.Technician
------------------------------------------------------------------------------*/
SET IDENTITY_INSERT ops.Technician ON;

MERGE ops.Technician AS tgt
USING (VALUES
      (1, 'EMP-0417', N'Tunde',   N'Abara',      N'tunde.abara@example.invalid',     1, '2019-04-01', 1)
    , (2, 'EMP-0512', N'Grace',   N'Hollis',     N'grace.hollis@example.invalid',    1, '2020-09-14', 1)
    , (3, 'EMP-0633', N'Marek',   N'Sowinski',   N'marek.sowinski@example.invalid',  2, '2018-02-19', 1)
    , (4, 'EMP-0701', N'Priya',   N'Raghavan',   N'priya.raghavan@example.invalid',  2, '2021-11-08', 1)
    , (5, 'EMP-0844', N'Dele',    N'Fashanu',    N'dele.fashanu@example.invalid',    3, '2017-06-05', 1)
    , (6, 'EMP-0902', N'Erin',    N'Whitlock',   N'erin.whitlock@example.invalid',   3, '2022-03-21', 1)
    , (7, 'EMP-1033', N'Callum',  N'Beattie',    N'callum.beattie@example.invalid',  4, '2016-10-17', 1)
    , (8, 'EMP-1120', N'Nadia',   N'El-Amin',    N'nadia.el-amin@example.invalid',   4, '2023-07-03', 1)
    , (9, 'EMP-1188', N'Stefan',  N'Vukovic',    NULL,                               2, '2015-01-12', 0)
) AS src (TechnicianId, EmployeeCode, FirstName, LastName, Email, RegionId, HireDate, IsActive)
   ON tgt.TechnicianId = src.TechnicianId
WHEN MATCHED THEN UPDATE SET
      tgt.EmployeeCode = src.EmployeeCode
    , tgt.FirstName    = src.FirstName
    , tgt.LastName     = src.LastName
    , tgt.Email        = src.Email
    , tgt.RegionId     = src.RegionId
    , tgt.HireDate     = src.HireDate
    , tgt.IsActive     = src.IsActive
WHEN NOT MATCHED BY TARGET THEN
    INSERT (TechnicianId, EmployeeCode, FirstName, LastName, Email, RegionId, HireDate, IsActive, CreatedAt)
    VALUES (src.TechnicianId, src.EmployeeCode, src.FirstName, src.LastName, src.Email,
            src.RegionId, src.HireDate, src.IsActive, '2026-01-01T00:00:00');

SET IDENTITY_INSERT ops.Technician OFF;
GO

/*------------------------------------------------------------------------------
  stock.Part

  Note the units of measure. Three of these are not issued in whole units,
  whatever FR-16 says.
------------------------------------------------------------------------------*/
SET IDENTITY_INSERT stock.Part ON;

MERGE stock.Part AS tgt
USING (VALUES
      (1,  'HV-1120', N'Fan motor 1/3 HP 240V',              'EA',  142.5000, 0)
    , (2,  'HV-0034', N'Contactor 25A 3-pole',               'EA',   38.7500, 0)
    , (3,  'CB-2200', N'Flexible cable 3-core 1.5mm',        'M',     2.4000, 0)
    , (4,  'MS-0001', N'Assorted fixings pack',              'EA',    6.2000, 0)
    , (5,  'RF-0410', N'Refrigerant R410A',                  'KG',   28.9000, 0)
    , (6,  'HV-2075', N'Scroll compressor 5HP',              'EA', 1187.0000, 0)
    , (7,  'BA-0090', N'Room controller BACnet',             'EA',  212.4000, 0)
    , (8,  'SL-0012', N'Silicone sealant cartridge',         'EA',    4.9500, 0)
    , (9,  'HV-0112', N'Condenser fan blade 400mm',          'EA',   61.0000, 0)
    , (10, 'HV-0450', N'Thermal overload relay 9-13A',       'EA',   44.2500, 0)
    , (11, 'FL-0301', N'Panel filter G4 595x595',            'EA',   11.8000, 0)
    , (12, 'BA-0155', N'Differential pressure switch',       'EA',   79.9000, 0)
    , (13, 'HV-9001', N'Rotary compressor 2HP (obsolete)',   'EA',  640.0000, 1)
    , (14, 'CB-2210', N'Flexible cable 3-core 2.5mm',        'M',     3.6500, 0)
    , (15, 'MS-0044', N'Vibration mount set of 4',           'EA',   18.4000, 0)
) AS src (PartId, PartNumber, Description, UnitOfMeasure, UnitCost, IsDiscontinued)
   ON tgt.PartId = src.PartId
WHEN MATCHED THEN UPDATE SET
      tgt.PartNumber     = src.PartNumber
    , tgt.Description    = src.Description
    , tgt.UnitOfMeasure  = src.UnitOfMeasure
    , tgt.UnitCost       = src.UnitCost
    , tgt.IsDiscontinued = src.IsDiscontinued
WHEN NOT MATCHED BY TARGET THEN
    INSERT (PartId, PartNumber, Description, UnitOfMeasure, UnitCost, IsDiscontinued, CreatedAt)
    VALUES (src.PartId, src.PartNumber, src.Description, src.UnitOfMeasure,
            src.UnitCost, src.IsDiscontinued, '2026-01-01T00:00:00');

SET IDENTITY_INSERT stock.Part OFF;
GO

/*==============================================================================
  Legacy island seed.

  Challenge 8's characterization tests run against these rows. The numbers are
  fixed. If you change them, your before/after comparison stops meaning
  anything.
==============================================================================*/

MERGE legacy.WorkOrderHeader AS tgt
USING (VALUES
      ('WO-NW-004182', 'EMP-0417', 'OPEN',   0.0)
    , ('WO-NW-004183', 'EMP-0512', 'OPEN',   0.0)
    , ('WO-MD-002914', 'EMP-0633', 'OPEN',   0.0)
    , ('WO-SE-007701', 'EMP-0844', 'CLOSED', 0.0)
) AS src (WorkOrderNo, TechnicianCode, StatusCode, TotalPartsCost)
   ON tgt.WorkOrderNo = src.WorkOrderNo
WHEN MATCHED THEN UPDATE SET
      tgt.TechnicianCode = src.TechnicianCode
    , tgt.StatusCode     = src.StatusCode
    , tgt.TotalPartsCost = src.TotalPartsCost
WHEN NOT MATCHED BY TARGET THEN
    INSERT (WorkOrderNo, TechnicianCode, StatusCode, TotalPartsCost, CreatedOn)
    VALUES (src.WorkOrderNo, src.TechnicianCode, src.StatusCode, src.TotalPartsCost, '2026-03-01T08:00:00');
GO

MERGE legacy.StockOnHand AS tgt
USING (VALUES
      ('HV-1120', 'VAN-0417',  4)
    , ('HV-0034', 'VAN-0417', 12)
    , ('CB-2200', 'VAN-0417', 50)
    , ('MS-0001', 'VAN-0417', 20)
    , ('HV-1120', 'WH-NW',    38)
    , ('HV-0034', 'WH-NW',   140)
    , ('HV-2075', 'WH-NW',     3)
    , ('HV-1120', 'VAN-0512',  1)
    , ('HV-0034', 'VAN-0633',  0)
) AS src (PartNumber, LocationCode, QtyOnHand)
   ON  tgt.PartNumber = src.PartNumber
   AND tgt.LocationCode = src.LocationCode
WHEN MATCHED THEN UPDATE SET tgt.QtyOnHand = src.QtyOnHand
WHEN NOT MATCHED BY TARGET THEN
    INSERT (PartNumber, LocationCode, QtyOnHand) VALUES (src.PartNumber, src.LocationCode, src.QtyOnHand);
GO

-- Issue history is left empty. The characterization tests build their own.
DELETE FROM legacy.PartsIssue;
GO

PRINT 'Seed data applied.';
GO
