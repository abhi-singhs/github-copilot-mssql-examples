/*==============================================================================
  180-extended-properties.sql

  MS_Description on every object (NFR-M6).

  Kept in one file rather than scattered across the object definitions so that
  coverage can be reviewed in one place, and so a missing description is
  obvious rather than buried.

  Every call is guarded, so redeployment does not fail (NFR-M7). Descriptions
  are updated in place if they change.
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_SetObjectDescription
      @SchemaName SYSNAME
    , @ObjectName SYSNAME
    , @Level1Type VARCHAR(20)     -- 'TABLE', 'VIEW', 'PROCEDURE', 'FUNCTION'
    , @Description NVARCHAR(2000)
AS
/*------------------------------------------------------------------------------
  Adds or updates an MS_Description extended property on an object.

  @SchemaName   containing schema
  @ObjectName   object name
  @Level1Type   TABLE | VIEW | PROCEDURE | FUNCTION
  @Description  the description text

  Raises: nothing. Silently skips objects that do not exist, so the script
  survives partial deployments.
------------------------------------------------------------------------------*/
BEGIN
    SET NOCOUNT ON;

    DECLARE @objectId INT = OBJECT_ID(QUOTENAME(@SchemaName) + N'.' + QUOTENAME(@ObjectName));
    IF @objectId IS NULL RETURN;

    IF EXISTS (SELECT 1 FROM sys.extended_properties
               WHERE major_id = @objectId AND minor_id = 0 AND name = N'MS_Description')
        EXEC sys.sp_updateextendedproperty
              @name = N'MS_Description', @value = @Description
            , @level0type = N'SCHEMA', @level0name = @SchemaName
            , @level1type = @Level1Type, @level1name = @ObjectName;
    ELSE
        EXEC sys.sp_addextendedproperty
              @name = N'MS_Description', @value = @Description
            , @level0type = N'SCHEMA', @level0name = @SchemaName
            , @level1type = @Level1Type, @level1name = @ObjectName;
END
GO

/*------------------------------------------------------------------------------
  Tables
------------------------------------------------------------------------------*/
EXEC dbo.usp_SetObjectDescription 'ops','Customer','TABLE',
     N'Organisations that own service sites. Invoicing itself is out of scope; this exists so sites can be grouped.';
EXEC dbo.usp_SetObjectDescription 'ops','ServiceSite','TABLE',
     N'Physical locations a work order is raised against (FR-01). Carries its own region, which need not match the customer''s.';
EXEC dbo.usp_SetObjectDescription 'ops','WorkOrder','TABLE',
     N'The unit of field work. TotalPartsCost is a maintained aggregate of unreversed consumption lines, held at the cost snapshotted on each line.';
EXEC dbo.usp_SetObjectDescription 'ops','WorkOrderTechnician','TABLE',
     N'Assignment of technicians to work orders. Many-to-many because two-person jobs exist; exactly one row per work order may be primary.';
EXEC dbo.usp_SetObjectDescription 'ops','WorkOrderNumberSequence','TABLE',
     N'Next work order number per region (FR-02). A table rather than a SEQUENCE object because the sequence is per region.';
EXEC dbo.usp_SetObjectDescription 'stock','LocationType','TABLE',
     N'Lookup: 1 warehouse, 2 van. Drives CK_StockLocation_TechnicianByType.';
EXEC dbo.usp_SetObjectDescription 'stock','StockLocation','TABLE',
     N'Places stock is held. A van belongs to exactly one technician; a warehouse belongs to none.';
EXEC dbo.usp_SetObjectDescription 'stock','PartStock','TABLE',
     N'Current on-hand balance per part per location. Constrained non-negative (decision C1). Kept consistent with stock.StockMovement inside the same transaction.';
EXEC dbo.usp_SetObjectDescription 'stock','MovementType','TABLE',
     N'Lookup for stock movement kinds. SignConvention is -1 where the movement reduces stock, +1 where it increases it.';
EXEC dbo.usp_SetObjectDescription 'stock','StockMovement','TABLE',
     N'Append-only ledger of every change to a stock balance. Exists because a balance alone cannot answer FR-24 variance investigation.';
EXEC dbo.usp_SetObjectDescription 'stock','PartsConsumption','TABLE',
     N'One row per part consumed against a work order. UnitCostAtConsumption is snapshotted so history does not re-price (decision C2). Reversal flags the row; it is never deleted.';
EXEC dbo.usp_SetObjectDescription 'audit','ChangeLog','TABLE',
     N'Append-only audit trail, one row per changed column. Deliberately has no foreign keys so the 18-month work order purge cannot cascade into 7-year audit retention.';
GO

/*------------------------------------------------------------------------------
  Views
------------------------------------------------------------------------------*/
EXEC dbo.usp_SetObjectDescription 'rpt','vw_WorkOrderPartsConsumed','VIEW',
     N'FR-21. Unreversed consumption lines with the cost that applied at consumption. Column names are fixed by challenges/CONTRACT.md.';
EXEC dbo.usp_SetObjectDescription 'rpt','vw_TechnicianConsumption','VIEW',
     N'FR-22. Consumption by technician for outlier analysis. Filter on ConsumedAtUtc, not ConsumedDateUtc: the latter cannot seek.';
EXEC dbo.usp_SetObjectDescription 'rpt','vw_StockPosition','VIEW',
     N'FR-23 and FR-12. Current stock by location with a below-reorder flag and stock value at current catalogue cost.';
EXEC dbo.usp_SetObjectDescription 'rpt','vw_StockMovementHistory','VIEW',
     N'FR-24. Every movement that touched a location, signed by movement type. The variance-investigation view.';
GO

/*------------------------------------------------------------------------------
  Procedures
------------------------------------------------------------------------------*/
EXEC dbo.usp_SetObjectDescription 'ops','usp_WorkOrder_Create','PROCEDURE',
     N'Raises a work order and allocates its regional number. Accepts a past completion time so emergency call-outs can be papered afterwards.';
EXEC dbo.usp_SetObjectDescription 'ops','usp_WorkOrder_AssignTechnician','PROCEDURE',
     N'Assigns a technician, or promotes an existing assignment to primary. Supports multi-technician work orders.';
EXEC dbo.usp_SetObjectDescription 'ops','usp_WorkOrder_Complete','PROCEDURE',
     N'Marks a work order COMPLETED. Parts may still be recorded during the late-entry window; usp_WorkOrder_CloseElapsed makes it immutable.';
EXEC dbo.usp_SetObjectDescription 'ops','usp_WorkOrder_CloseElapsed','PROCEDURE',
     N'Closes work orders completed more than @WindowHours ago (default 48). Second half of decision C3. Intended to run on a schedule.';
EXEC dbo.usp_SetObjectDescription 'stock','usp_PartsConsumption_Record','PROCEDURE',
     N'Records a part consumed against a work order: validates, decrements stock atomically, writes the line and the movement, updates the work order total.';
EXEC dbo.usp_SetObjectDescription 'stock','usp_PartsConsumption_Reverse','PROCEDURE',
     N'Reverses a consumption line, returning stock at the cost it left at and reducing the work order total by the line''s own total.';
EXEC dbo.usp_SetObjectDescription 'stock','usp_Stock_Replenish','PROCEDURE',
     N'Applies a replenishment receipt (BR-04). Supplying @UnitCost also updates the catalogue cost, which is how moving-average cost reaches stock.Part.';
EXEC dbo.usp_SetObjectDescription 'audit','usp_SetApplicationUser','PROCEDURE',
     N'Records the end user for the session so audit triggers attribute changes to a person rather than the pooled service account.';
EXEC dbo.usp_SetObjectDescription 'legacy','usp_ConsumeParts','PROCEDURE',
     N'Refactored replacement for usp_ConsumeParts_Legacy. Identical signature, return codes and observable behaviour, including the 2019 reversal costing bug, which is preserved deliberately. See docs/08-refactor.md.';
EXEC dbo.usp_SetObjectDescription 'dbo','usp_SetObjectDescription','PROCEDURE',
     N'Adds or updates an MS_Description extended property. Used by this script to keep documentation coverage at 100%.';
GO

/*------------------------------------------------------------------------------
  Functions
------------------------------------------------------------------------------*/
EXEC dbo.usp_SetObjectDescription 'stock','ufn_WorkOrderPartsCost','FUNCTION',
     N'Total cost and line count of unreversed consumption for a work order. Inline TVF, not scalar, so it does not execute per row.';
EXEC dbo.usp_SetObjectDescription 'stock','ufn_StockAvailability','FUNCTION',
     N'On-hand quantity and reorder status for a part, at one location or all of them.';
EXEC dbo.usp_SetObjectDescription 'ops','ufn_WorkOrderAcceptsParts','FUNCTION',
     N'Whether a work order status still accepts consumption. The single home of decision C3: DRAFT..COMPLETED accept parts, CLOSED and CANCELLED do not.';
EXEC dbo.usp_SetObjectDescription 'legacy','fn_PartCost','FUNCTION',
     N'LEGACY. Current unit cost of a part. Retained because usp_ConsumeParts_Legacy is frozen; not used by the refactored procedure.';
GO

/*------------------------------------------------------------------------------
  Coverage check. Prints anything still undocumented so the gap is visible in
  the deploy log rather than only in the scorecard.
------------------------------------------------------------------------------*/
DECLARE @missing INT = (
    SELECT COUNT(*)
    FROM   sys.objects AS o
    JOIN   sys.schemas AS s ON s.schema_id = o.schema_id
    WHERE  o.is_ms_shipped = 0
      AND  o.type IN ('U','V','P','FN','IF','TF')
      AND  s.name IN ('ref','ops','stock','audit','rpt')
      AND  NOT EXISTS (SELECT 1 FROM sys.extended_properties AS ep
                       WHERE ep.major_id = o.object_id AND ep.minor_id = 0
                         AND ep.name = N'MS_Description'));

IF @missing = 0
    PRINT 'Documentation coverage: 100%.';
ELSE
    PRINT 'Documentation coverage: ' + CAST(@missing AS varchar(10)) + ' object(s) undocumented.';
GO
