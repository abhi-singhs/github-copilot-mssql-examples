/*==============================================================================
  140-stock-consumption.sql

  Parts consumption - the centre of the module.

  DESIGN DECISIONS
  ----------------
  C2  Cost snapshot. UnitCostAtConsumption is stored on the line. Finance was
      right and FR-17 was wrong: costing at current unit cost silently
      re-prices every historical job whenever purchasing renegotiates, which
      makes year-on-year comparison meaningless. LineTotal is a PERSISTED
      computed column so it cannot drift from its inputs.

  C6  Returns. A consumption line is never deleted. A reversal writes
      ReversedAtUtc plus a RETURN movement that puts the stock back at
      UnitCostAtConsumption - the cost it left at, not today's.

  C8  Serial numbers. SerialNumber is nullable and constrained: required when
      the part is serialised, forbidden when it is not. Stock Control was not
      asked for this; they will be, the first time a warranty claim is
      rejected.
==============================================================================*/
USE MeridianFS;
GO

IF OBJECT_ID(N'stock.PartsConsumption', N'U') IS NULL
BEGIN
    CREATE TABLE stock.PartsConsumption
    (
        ConsumptionId          BIGINT         NOT NULL IDENTITY(1,1),
        WorkOrderId            INT            NOT NULL,
        PartId                 INT            NOT NULL,
        LocationId             INT            NOT NULL,
        TechnicianId           INT            NOT NULL,
        QuantityConsumed       DECIMAL(18,3)  NOT NULL,
        -- C2: the cost that applied at this moment, not the current one.
        UnitCostAtConsumption  DECIMAL(19,4)  NOT NULL,
        LineTotal AS (CAST(QuantityConsumed * UnitCostAtConsumption AS DECIMAL(19,4))) PERSISTED,
        SerialNumber           VARCHAR(50)    NULL,
        ConsumedAtUtc          datetime2(3)   NOT NULL CONSTRAINT DF_PartsConsumption_ConsumedAt DEFAULT (SYSUTCDATETIME()),
        RecordedAtUtc          datetime2(3)   NOT NULL CONSTRAINT DF_PartsConsumption_RecordedAt DEFAULT (SYSUTCDATETIME()),
        RecordedBy             NVARCHAR(128)  NOT NULL,
        ReversedAtUtc          datetime2(3)   NULL,
        ReversedBy             NVARCHAR(128)  NULL,

        CONSTRAINT PK_PartsConsumption            PRIMARY KEY CLUSTERED (ConsumptionId),
        CONSTRAINT FK_PartsConsumption_WorkOrder  FOREIGN KEY (WorkOrderId)  REFERENCES ops.WorkOrder (WorkOrderId),
        CONSTRAINT FK_PartsConsumption_Part       FOREIGN KEY (PartId)       REFERENCES stock.Part (PartId),
        CONSTRAINT FK_PartsConsumption_Location   FOREIGN KEY (LocationId)   REFERENCES stock.StockLocation (LocationId),
        CONSTRAINT FK_PartsConsumption_Technician FOREIGN KEY (TechnicianId) REFERENCES ops.Technician (TechnicianId),
        CONSTRAINT CK_PartsConsumption_Quantity   CHECK (QuantityConsumed > 0),
        CONSTRAINT CK_PartsConsumption_UnitCost   CHECK (UnitCostAtConsumption >= 0),
        -- a reversal records who did it, or it did not happen
        CONSTRAINT CK_PartsConsumption_Reversal   CHECK
            ((ReversedAtUtc IS NULL AND ReversedBy IS NULL)
          OR (ReversedAtUtc IS NOT NULL AND ReversedBy IS NOT NULL))
    );

    CREATE INDEX IX_PartsConsumption_WorkOrderId
        ON stock.PartsConsumption (WorkOrderId)
        INCLUDE (PartId, QuantityConsumed, UnitCostAtConsumption, LineTotal, ConsumedAtUtc);
    CREATE INDEX IX_PartsConsumption_PartId       ON stock.PartsConsumption (PartId);
    CREATE INDEX IX_PartsConsumption_LocationId   ON stock.PartsConsumption (LocationId);
    -- ReversedAtUtc is in the INCLUDE list because rpt.vw_TechnicianConsumption
    -- filters on it. Without it the index is not covering, the optimiser
    -- prefers a scan, and the index earns its write cost while doing nothing.
    -- 2251 logical reads -> 114. See docs/07-optimization.md, Q2.
    CREATE INDEX IX_PartsConsumption_TechnicianDate
        ON stock.PartsConsumption (TechnicianId, ConsumedAtUtc)
        INCLUDE (PartId, QuantityConsumed, LineTotal, ReversedAtUtc);
    CREATE INDEX IX_PartsConsumption_Active
        ON stock.PartsConsumption (WorkOrderId, PartId) WHERE ReversedAtUtc IS NULL;
END
GO

/*------------------------------------------------------------------------------
  Cross-table invariants that a CHECK constraint cannot express (they need
  another table) are enforced in stock.usp_PartsConsumption_Record:

    * part is not discontinued            (BR-02)
    * work order is not cancelled         (BR-03)
    * work order accepts parts            (C3 - DRAFT..COMPLETED, not CLOSED)
    * technician's region matches         (FR-19)
    * fractional quantity permitted       (C4 - Part.AllowsFractionalQty)
    * serial number present when required (C8)

  Each of these has a test in tests/220-consumption-rules.sql.
------------------------------------------------------------------------------*/

/*------------------------------------------------------------------------------
  Late FK back to consumption, now that the table exists.
------------------------------------------------------------------------------*/
IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_StockMovement_Consumption')
    ALTER TABLE stock.StockMovement ADD CONSTRAINT FK_StockMovement_Consumption
        FOREIGN KEY (ConsumptionId) REFERENCES stock.PartsConsumption (ConsumptionId);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE object_id = OBJECT_ID(N'stock.StockMovement')
                 AND name = N'IX_StockMovement_ConsumptionId')
    CREATE INDEX IX_StockMovement_ConsumptionId
        ON stock.StockMovement (ConsumptionId) WHERE ConsumptionId IS NOT NULL;
GO

IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_StockMovement_WorkOrder')
    ALTER TABLE stock.StockMovement ADD CONSTRAINT FK_StockMovement_WorkOrder
        FOREIGN KEY (WorkOrderId) REFERENCES ops.WorkOrder (WorkOrderId);
GO
