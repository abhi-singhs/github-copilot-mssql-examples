/*==============================================================================
  170-index-tuning.sql

  Index changes arising from Challenge 7. Kept in a separate, later-numbered
  file so the measurements in docs/07-optimization.md map onto a specific
  change rather than being folded silently into the original CREATE TABLE.

  Idempotent (NFR-M7).
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  Q2 - consumption by technician over a date range (FR-22, NFR-P4).

  The index existed but was never chosen: rpt.vw_TechnicianConsumption filters
  on ReversedAtUtc, which was not in the INCLUDE list, so every candidate row
  needed a key lookup and the optimiser scanned instead. An index that is not
  used still costs on every write - 1.1M inserts a year - so this was pure loss.

  Adding one column to the INCLUDE list: 2251 logical reads -> 114.
------------------------------------------------------------------------------*/
IF EXISTS (SELECT 1 FROM sys.indexes
           WHERE object_id = OBJECT_ID(N'stock.PartsConsumption')
             AND name = N'IX_PartsConsumption_TechnicianDate')
   AND NOT EXISTS (SELECT 1 FROM sys.index_columns AS ic
                   JOIN sys.indexes AS i ON i.object_id = ic.object_id AND i.index_id = ic.index_id
                   JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                   WHERE i.object_id = OBJECT_ID(N'stock.PartsConsumption')
                     AND i.name = N'IX_PartsConsumption_TechnicianDate'
                     AND c.name = N'ReversedAtUtc')
BEGIN
    DROP INDEX IX_PartsConsumption_TechnicianDate ON stock.PartsConsumption;

    CREATE INDEX IX_PartsConsumption_TechnicianDate
        ON stock.PartsConsumption (TechnicianId, ConsumedAtUtc)
        INCLUDE (PartId, QuantityConsumed, LineTotal, ReversedAtUtc);
END
GO
