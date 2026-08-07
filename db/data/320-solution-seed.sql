/*==============================================================================
  310-solution-seed.sql

  Seed for the tables the solution adds. Deterministic (NFR-T2).

  Runs at step 8, after the starter seed has populated ref.Region,
  ops.Technician and stock.Part, which everything here references.
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  Customers and sites
------------------------------------------------------------------------------*/
SET IDENTITY_INSERT ops.Customer ON;
MERGE ops.Customer AS tgt
USING (VALUES
      (1, 'CUST-0001', N'Kestrel Retail Group')
    , (2, 'CUST-0002', N'Northgate Cold Storage')
    , (3, 'CUST-0003', N'Aldbourne Leisure')
) AS src (CustomerId, CustomerCode, CustomerName)
   ON tgt.CustomerId = src.CustomerId
WHEN MATCHED THEN UPDATE SET tgt.CustomerName = src.CustomerName
WHEN NOT MATCHED BY TARGET THEN
    INSERT (CustomerId, CustomerCode, CustomerName, CreatedAtUtc)
    VALUES (src.CustomerId, src.CustomerCode, src.CustomerName, '2026-01-01T00:00:00');
SET IDENTITY_INSERT ops.Customer OFF;
GO

SET IDENTITY_INSERT ops.ServiceSite ON;
MERGE ops.ServiceSite AS tgt
USING (VALUES
      (1, 'SITE-0001', N'Kestrel Retail Park, Unit 7', 1, 1)
    , (2, 'SITE-0002', N'Kestrel Retail Park, Unit 12', 1, 1)
    , (3, 'SITE-0003', N'Northgate Depot A',           2, 2)
    , (4, 'SITE-0004', N'Aldbourne Pool Plant Room',   3, 3)
    , (5, 'SITE-0005', N'Northgate Depot B',           2, 4)
) AS src (SiteId, SiteCode, SiteName, CustomerId, RegionId)
   ON tgt.SiteId = src.SiteId
WHEN MATCHED THEN UPDATE SET tgt.SiteName = src.SiteName, tgt.RegionId = src.RegionId
WHEN NOT MATCHED BY TARGET THEN
    INSERT (SiteId, SiteCode, SiteName, CustomerId, RegionId, CreatedAtUtc)
    VALUES (src.SiteId, src.SiteCode, src.SiteName, src.CustomerId, src.RegionId, '2026-01-01T00:00:00');
SET IDENTITY_INSERT ops.ServiceSite OFF;
GO

/*------------------------------------------------------------------------------
  Stocking locations: one warehouse per region, one van per active technician.
------------------------------------------------------------------------------*/
INSERT INTO stock.StockLocation (LocationCode, LocationName, LocationTypeId, RegionId, TechnicianId)
SELECT 'WH-' + r.RegionCode, N'Warehouse ' + r.RegionName, 1, r.RegionId, NULL
FROM   ref.Region AS r
WHERE  NOT EXISTS (SELECT 1 FROM stock.StockLocation AS sl
                   WHERE sl.LocationCode = 'WH-' + r.RegionCode);
GO

INSERT INTO stock.StockLocation (LocationCode, LocationName, LocationTypeId, RegionId, TechnicianId)
SELECT 'VAN-' + RIGHT(t.EmployeeCode, 4)
     , N'Van ' + t.FirstName + N' ' + t.LastName
     , 2, t.RegionId, t.TechnicianId
FROM   ops.Technician AS t
WHERE  t.IsActive = 1
  AND  NOT EXISTS (SELECT 1 FROM stock.StockLocation AS sl WHERE sl.TechnicianId = t.TechnicianId);
GO

/*------------------------------------------------------------------------------
  Opening stock: every part at every warehouse, the fast movers on every van.
------------------------------------------------------------------------------*/
INSERT INTO stock.PartStock (PartId, LocationId, QtyOnHand, ReorderPoint)
SELECT p.PartId, sl.LocationId, 250, 40
FROM   stock.Part AS p
CROSS JOIN stock.StockLocation AS sl
WHERE  sl.LocationTypeId = 1
  AND  NOT EXISTS (SELECT 1 FROM stock.PartStock AS ps
                   WHERE ps.PartId = p.PartId AND ps.LocationId = sl.LocationId);
GO

INSERT INTO stock.PartStock (PartId, LocationId, QtyOnHand, ReorderPoint)
SELECT p.PartId, sl.LocationId, 12, 4
FROM   stock.Part AS p
CROSS JOIN stock.StockLocation AS sl
WHERE  sl.LocationTypeId = 2
  AND  p.PartNumber IN ('HV-1120','HV-0034','CB-2200','MS-0001','SL-0012','HV-0450')
  AND  NOT EXISTS (SELECT 1 FROM stock.PartStock AS ps
                   WHERE ps.PartId = p.PartId AND ps.LocationId = sl.LocationId);
GO

PRINT 'Solution seed applied.';
GO

/*==============================================================================
  A small amount of real activity, driven through the procedures rather than
  inserted directly.

  Two reasons this is worth doing on every deploy:
    * it exercises the whole path, so a broken procedure fails the deploy
      rather than the first test
    * the audit triggers fire, so audit.ChangeLog is never empty - the volume
      generator disables them for bulk loading and would otherwise leave no
      audit trail at all
==============================================================================*/
IF NOT EXISTS (SELECT 1 FROM ops.WorkOrder WHERE CreatedBy = N'seed')
BEGIN
    DECLARE @wo INT, @num VARCHAR(20), @cid BIGINT;

    EXEC audit.usp_SetApplicationUser N'seed.dispatcher';

    -- The job card in Appendix A of the business requirement, recorded properly.
    EXEC ops.usp_WorkOrder_Create
          @SiteId = 1, @Priority = 'High'
        , @FaultDescription = N'Condenser fan not starting; unit tripping on overload'
        , @CreatedBy = N'seed'
        , @WorkOrderId = @wo OUTPUT, @WorkOrderNumber = @num OUTPUT;

    EXEC ops.usp_WorkOrder_AssignTechnician
          @WorkOrderId = @wo, @TechnicianId = 1, @IsPrimary = 1, @AssignedBy = N'seed';

    -- A subquery cannot be passed as a procedure argument; assign first.
    DECLARE @van       INT = (SELECT LocationId FROM stock.StockLocation WHERE LocationCode = 'VAN-0417');
    DECLARE @contactor INT = (SELECT PartId FROM stock.Part WHERE PartNumber = 'HV-0034');
    DECLARE @cable     INT = (SELECT PartId FROM stock.Part WHERE PartNumber = 'CB-2200');
    DECLARE @fixings   INT = (SELECT PartId FROM stock.Part WHERE PartNumber = 'MS-0001');

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @contactor
        , @LocationId = @van, @TechnicianId = 1, @Quantity = 1
        , @RecordedBy = N'seed', @ConsumptionId = @cid OUTPUT;

    -- 2.5 metres of cable. FR-16 said whole units; decision C4 said otherwise.
    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @cable
        , @LocationId = @van, @TechnicianId = 1, @Quantity = 2.5
        , @RecordedBy = N'seed', @ConsumptionId = @cid OUTPUT;

    EXEC stock.usp_PartsConsumption_Record
          @WorkOrderId = @wo, @PartId = @fixings
        , @LocationId = @van, @TechnicianId = 1, @Quantity = 1
        , @RecordedBy = N'seed', @ConsumptionId = @cid OUTPUT;

    EXEC ops.usp_WorkOrder_Complete @WorkOrderId = @wo, @CompletedBy = N'seed';

    PRINT '  worked example: ' + @num;
END
GO
