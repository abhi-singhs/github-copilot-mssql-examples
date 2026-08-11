/*==============================================================================
  generate-volume.sql

  Volume data for performance work (Challenge 7) and for making the legacy
  procedure's problems visible (Challenge 8).

  WHAT THIS SCRIPT DOES
  ---------------------
  Fills the LEGACY island (legacy.WorkOrderHeader, legacy.StockOnHand,
  legacy.PartsIssue) with a configurable number of rows. It cannot fill YOUR
  tables, because at the time this template was written your schema did not
  exist yet.

  WHAT YOU MUST DO
  ----------------
  Write your own equivalent at db/data/generate-volume.sql for the tables you
  design in Challenge 2. Copy the tally-table pattern below - it generates
  ~1M rows in seconds without a loop and without a cursor.
  ./tools/self-check.sh --deploy (or .\tools\self-check.ps1 -Deploy) runs your
  script automatically if it exists, and the performance gate depends on it.

  DETERMINISM
  -----------
  Everything here is derived from ROW_NUMBER() and modulo arithmetic, so two
  runs produce identical data (NFR-T2). No RAND(), no GETDATE()-derived keys.

  USAGE
  -----
    :setvar RowCount 200000        -- or edit @RowsWanted below
    Full-scale run:  1100000  (matches the FR volume table)

    The scorecard wants at least 100,000 rows in your main consumption table,
    and measures the performance gate against whatever your generator actually
    produced. Nothing scales the threshold for you, so do not generate less
    than 100,000 and expect the gate to be adjusted.

  RUNTIME: roughly 10-40 seconds for 200k rows, a few minutes for 1.1M
  on emulated x86 (Apple Silicon).
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
GO

DECLARE @RowsWanted INT = 200000;   -- <-- change me for a full-scale local run
DECLARE @n INT;

/*------------------------------------------------------------------------------
  0. Guard: don't double-load.
------------------------------------------------------------------------------*/
IF (SELECT COUNT(*) FROM legacy.PartsIssue) >= @RowsWanted
BEGIN
    PRINT 'Volume data already present. Nothing to do.';
    RETURN;
END

PRINT 'Generating ' + CAST(@RowsWanted AS varchar(10)) + ' legacy issue rows...';

/*------------------------------------------------------------------------------
  1. Work order headers.
     One header per 6 issue lines, so ~33k headers for 200k lines.
------------------------------------------------------------------------------*/
DECLARE @WorkOrders INT = (@RowsWanted / 6) + 1;

;WITH n AS (
    SELECT TOP (@WorkOrders)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM   sys.all_columns AS a
    CROSS JOIN sys.all_columns AS b
)
INSERT INTO legacy.WorkOrderHeader (WorkOrderNo, TechnicianCode, StatusCode, TotalPartsCost, CreatedOn)
SELECT
      'WO-' + CASE n.i % 4 WHEN 0 THEN 'NW' WHEN 1 THEN 'MD' WHEN 2 THEN 'SE' ELSE 'SW' END
            + '-' + RIGHT('000000' + CAST(100000 + n.i AS varchar(7)), 6)
    , 'EMP-' + RIGHT('0000' + CAST(400 + (n.i % 180) AS varchar(5)), 4)
    , CASE WHEN n.i % 10 = 0 THEN 'CLOSED' ELSE 'OPEN' END
    , 0
    -- spread over ~24 months, deterministically
    , DATEADD(HOUR, -(n.i % 17520), CAST('2026-06-30T00:00:00' AS datetime))
FROM n
WHERE NOT EXISTS (
    SELECT 1 FROM legacy.WorkOrderHeader AS w
    WHERE w.WorkOrderNo = 'WO-' + CASE n.i % 4 WHEN 0 THEN 'NW' WHEN 1 THEN 'MD' WHEN 2 THEN 'SE' ELSE 'SW' END
                                + '-' + RIGHT('000000' + CAST(100000 + n.i AS varchar(7)), 6)
);

SELECT @n = COUNT(*) FROM legacy.WorkOrderHeader;
PRINT '  work order headers: ' + CAST(@n AS varchar(10));

/*------------------------------------------------------------------------------
  2. Stock rows: every seeded part at every generated location.
------------------------------------------------------------------------------*/
;WITH van AS (
    SELECT TOP (200)
           'VAN-' + RIGHT('0000' + CAST(400 + ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS varchar(5)), 4) AS LocationCode
    FROM sys.all_columns
)
, locations AS (
    SELECT LocationCode FROM van
    UNION
    SELECT 'WH-NW' UNION SELECT 'WH-MD' UNION SELECT 'WH-SE' UNION SELECT 'WH-SW'
)
INSERT INTO legacy.StockOnHand (PartNumber, LocationCode, QtyOnHand)
SELECT p.PartNumber
     , l.LocationCode
     , 500 + (p.PartId * 7 % 250)
FROM stock.Part AS p
CROSS JOIN locations AS l
WHERE NOT EXISTS (
    SELECT 1 FROM legacy.StockOnHand AS s
    WHERE s.PartNumber = p.PartNumber
      AND s.LocationCode = l.LocationCode
);

SELECT @n = COUNT(*) FROM legacy.StockOnHand;
PRINT '  stock rows: ' + CAST(@n AS varchar(10));

/*------------------------------------------------------------------------------
  3. Issue lines - the big table.

     THIS IS THE PATTERN TO COPY for your own generator: a tally derived from
     two cross-joined system views, TOP (@n) to size it, and pure arithmetic
     to fan out attributes. No loop, no cursor, one INSERT.
------------------------------------------------------------------------------*/
;WITH tally AS (
    SELECT TOP (@RowsWanted)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
    FROM       sys.all_columns AS a
    CROSS JOIN sys.all_columns AS b
    CROSS JOIN sys.all_columns AS c
)
, src AS (
    SELECT t.i
         , wo.WorkOrderNo
         , p.PartNumber
         , p.UnitCost
         , 1 + (t.i % 4) AS Qty
    FROM tally AS t
    -- deterministic fan-out across headers and parts
    JOIN legacy.WorkOrderHeader AS wo
      ON wo.WorkOrderNo = 'WO-' + CASE ((t.i / 6) + 1) % 4
                                       WHEN 0 THEN 'NW' WHEN 1 THEN 'MD' WHEN 2 THEN 'SE' ELSE 'SW' END
                                + '-' + RIGHT('000000' + CAST(100000 + ((t.i / 6) + 1) AS varchar(7)), 6)
    JOIN stock.Part AS p
      ON p.PartId = 1 + (t.i % 15)
)
INSERT INTO legacy.PartsIssue
      (WorkOrderNo, PartNumber, LocationCode, Qty, UnitCost, LineTotal, IssuedOn, IssuedBy, IsReversed)
SELECT
      src.WorkOrderNo
    , src.PartNumber
    , CASE WHEN src.i % 20 = 0
           THEN 'WH-' + CASE src.i % 4 WHEN 0 THEN 'NW' WHEN 1 THEN 'MD' WHEN 2 THEN 'SE' ELSE 'SW' END
           ELSE 'VAN-' + RIGHT('0000' + CAST(400 + (src.i % 200) AS varchar(5)), 4)
      END
    , src.Qty
    , src.UnitCost
    , src.UnitCost * src.Qty
    , DATEADD(MINUTE, -(src.i % 1051200), CAST('2026-06-30T00:00:00' AS datetime))
    , 'EMP-' + RIGHT('0000' + CAST(400 + (src.i % 180) AS varchar(5)), 4)
    , CASE WHEN src.i % 97 = 0 THEN 1 ELSE 0 END      -- ~1% reversed
FROM src;

SELECT @n = COUNT(*) FROM legacy.PartsIssue;
PRINT '  issue lines: ' + CAST(@n AS varchar(10));

/*------------------------------------------------------------------------------
  4. Roll the totals up so the headers are consistent with the lines.
------------------------------------------------------------------------------*/
UPDATE wo
SET    wo.TotalPartsCost = x.Total
FROM   legacy.WorkOrderHeader AS wo
JOIN (
    SELECT WorkOrderNo, SUM(LineTotal) AS Total
    FROM   legacy.PartsIssue
    WHERE  IsReversed = 0
    GROUP BY WorkOrderNo
) AS x ON x.WorkOrderNo = wo.WorkOrderNo;

PRINT 'Done.';
GO

/*==============================================================================
  DELIBERATELY NOT DONE HERE
  --------------------------
  No indexes are created on the legacy tables beyond their primary keys.
  legacy.PartsIssue has 200k+ rows and exactly one index - the clustered PK on
  IssueId. Every lookup by WorkOrderNo, PartNumber, or LocationCode is a scan.

  That is not an oversight in this script. It is the starting point for your
  measurements. Capture the "before" numbers with SET STATISTICS IO, TIME ON
  before you add a single index.
==============================================================================*/

/*------------------------------------------------------------------------------
  Quick sanity query - run this after generating.

  SET STATISTICS IO, TIME ON;
  SELECT pi.WorkOrderNo, pi.PartNumber, pi.Qty, pi.LineTotal
  FROM   legacy.PartsIssue AS pi
  WHERE  pi.WorkOrderNo = 'WO-MD-100001';
  SET STATISTICS IO, TIME OFF;
------------------------------------------------------------------------------*/
