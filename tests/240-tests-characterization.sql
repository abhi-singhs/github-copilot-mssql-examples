/*==============================================================================
  240-tests-characterization.sql

  Challenge 8. These pin the behaviour of legacy.usp_ConsumeParts_Legacy and
  assert that legacy.usp_ConsumeParts reproduces it exactly - including the
  behaviour that is wrong.

  METHOD
  ------
  Two identical fixtures, A and B. The legacy procedure runs against A, the
  refactored one against B, and the resulting state is compared. Building the
  fixtures identically is the whole trick; if they diverge the comparison is
  meaningless.

  A characterization test does not assert what the code should do. It records
  what it does, so that a rewrite reveals immediately whether anything moved.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

/*------------------------------------------------------------------------------
  MFS.CharFixture - two identical legacy fixtures.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE MFS.CharFixture
      @PartNumber VARCHAR(20) = 'HV-1120'
    , @Qty        INT         = 10
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM legacy.PartsIssue      WHERE WorkOrderNo IN ('WO-CHR-A','WO-CHR-B');
    DELETE FROM legacy.StockOnHand     WHERE LocationCode IN ('CHR-A','CHR-B');
    DELETE FROM legacy.WorkOrderHeader WHERE WorkOrderNo IN ('WO-CHR-A','WO-CHR-B');

    INSERT INTO legacy.WorkOrderHeader (WorkOrderNo, TechnicianCode, StatusCode, TotalPartsCost, CreatedOn)
    VALUES ('WO-CHR-A', 'EMP-0417', 'OPEN', 0, '2026-03-01T08:00:00')
         , ('WO-CHR-B', 'EMP-0417', 'OPEN', 0, '2026-03-01T08:00:00');

    INSERT INTO legacy.StockOnHand (PartNumber, LocationCode, QtyOnHand)
    VALUES (@PartNumber, 'CHR-A', @Qty)
         , (@PartNumber, 'CHR-B', @Qty);
END
GO

CREATE OR ALTER PROCEDURE MFS.[test char issue produces identical stock and totals]
AS
BEGIN
    EXEC MFS.CharFixture;

    EXEC legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-1120', 3, 'CHR-A', 'chr';
    EXEC legacy.usp_ConsumeParts        'WO-CHR-B', N'HV-1120', 3, 'CHR-B', 'chr';

    DECLARE @stockA INT = (SELECT QtyOnHand FROM legacy.StockOnHand
                           WHERE PartNumber = 'HV-1120' AND LocationCode = 'CHR-A');
    DECLARE @stockB INT = (SELECT QtyOnHand FROM legacy.StockOnHand
                           WHERE PartNumber = 'HV-1120' AND LocationCode = 'CHR-B');
    DECLARE @totalA FLOAT = (SELECT TotalPartsCost FROM legacy.WorkOrderHeader WHERE WorkOrderNo = 'WO-CHR-A');
    DECLARE @totalB FLOAT = (SELECT TotalPartsCost FROM legacy.WorkOrderHeader WHERE WorkOrderNo = 'WO-CHR-B');

    EXEC tSQLt.AssertEquals @stockA, @stockB, 'Stock differs between legacy and refactored';
    EXEC tSQLt.AssertEquals @totalA, @totalB, 'Work order total differs';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test char issue writes an identical issue row]
AS
BEGIN
    EXEC MFS.CharFixture;

    EXEC legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-1120', 2, 'CHR-A', 'chr';
    EXEC legacy.usp_ConsumeParts        'WO-CHR-B', N'HV-1120', 2, 'CHR-B', 'chr';

    SELECT PartNumber, Qty, UnitCost, LineTotal, IssuedBy, IsReversed
    INTO   #expected
    FROM   legacy.PartsIssue WHERE WorkOrderNo = 'WO-CHR-A';

    SELECT PartNumber, Qty, UnitCost, LineTotal, IssuedBy, IsReversed
    INTO   #actual
    FROM   legacy.PartsIssue WHERE WorkOrderNo = 'WO-CHR-B';

    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test char reversal uses current cost not issue cost]
AS
BEGIN
    /*
      THE PRESERVED BUG.

      Issue at one cost, reprice the part, then reverse. The reversal reduces
      TotalPartsCost by qty * the part's CURRENT cost rather than by the cost
      stored on the issue row, so the total does not return to zero.

      Wrong since 2019. Preserved deliberately: Finance reconciles against
      these totals, and silently correcting them would move historical numbers
      with no audit trail. The fix is proposed in docs/08-refactor.md as a
      separate, announced change.

      This test asserts the two procedures are wrong in the SAME way.
    */
    EXEC MFS.CharFixture;

    DECLARE @original DECIMAL(19,4) = (SELECT UnitCost FROM stock.Part WHERE PartNumber = 'HV-1120');

    EXEC legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-1120', 2, 'CHR-A', 'chr';
    EXEC legacy.usp_ConsumeParts        'WO-CHR-B', N'HV-1120', 2, 'CHR-B', 'chr';

    -- purchasing reprices between issue and reversal
    UPDATE stock.Part SET UnitCost = @original + 40 WHERE PartNumber = 'HV-1120';

    EXEC legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-1120', 2, 'CHR-A', 'chr', 1;
    EXEC legacy.usp_ConsumeParts        'WO-CHR-B', N'HV-1120', 2, 'CHR-B', 'chr', 1;

    DECLARE @totalA FLOAT = (SELECT TotalPartsCost FROM legacy.WorkOrderHeader WHERE WorkOrderNo = 'WO-CHR-A');
    DECLARE @totalB FLOAT = (SELECT TotalPartsCost FROM legacy.WorkOrderHeader WHERE WorkOrderNo = 'WO-CHR-B');

    EXEC tSQLt.AssertEquals @totalA, @totalB
       , 'The refactored procedure does not reproduce the legacy costing behaviour';

    -- and both are wrong in the same direction: 2 * 40 too low
    DECLARE @expected FLOAT = -80;
    EXEC tSQLt.AssertEquals @expected, @totalA
       , 'The legacy costing bug did not reproduce - check the fixture';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test char reversal returns whole issue rows]
AS
BEGIN
    -- Preserved behaviour 3: asking to reverse 1 of a 4-unit issue reverses
    -- all 4. The purchasing job relies on this.
    EXEC MFS.CharFixture;

    EXEC legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-1120', 4, 'CHR-A', 'chr';
    EXEC legacy.usp_ConsumeParts        'WO-CHR-B', N'HV-1120', 4, 'CHR-B', 'chr';

    EXEC legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-1120', 1, 'CHR-A', 'chr', 1;
    EXEC legacy.usp_ConsumeParts        'WO-CHR-B', N'HV-1120', 1, 'CHR-B', 'chr', 1;

    DECLARE @stockA INT = (SELECT QtyOnHand FROM legacy.StockOnHand
                           WHERE PartNumber = 'HV-1120' AND LocationCode = 'CHR-A');
    DECLARE @stockB INT = (SELECT QtyOnHand FROM legacy.StockOnHand
                           WHERE PartNumber = 'HV-1120' AND LocationCode = 'CHR-B');
    DECLARE @full   INT = 10;

    EXEC tSQLt.AssertEquals @stockA, @stockB, 'Reversal differs between the two';
    EXEC tSQLt.AssertEquals @full, @stockA
       , 'Reversing 1 of a 4-unit issue did not return all 4';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test char issue at a new location creates a negative balance]
AS
BEGIN
    -- Preserved behaviour 4 and 2 together: a missing stock row is created at
    -- zero and then driven negative rather than the issue failing.
    --
    -- Note this is the LEGACY interface. The new module refuses to do this -
    -- decision C1 applies to the new tables. Two different answers to the same
    -- question, deliberately, because the legacy contract cannot change.
    EXEC MFS.CharFixture;

    EXEC legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-0034', 5, 'CHR-A', 'chr';
    EXEC legacy.usp_ConsumeParts        'WO-CHR-B', N'HV-0034', 5, 'CHR-B', 'chr';

    DECLARE @stockA INT = (SELECT QtyOnHand FROM legacy.StockOnHand
                           WHERE PartNumber = 'HV-0034' AND LocationCode = 'CHR-A');
    DECLARE @stockB INT = (SELECT QtyOnHand FROM legacy.StockOnHand
                           WHERE PartNumber = 'HV-0034' AND LocationCode = 'CHR-B');
    DECLARE @minus5 INT = -5;

    EXEC tSQLt.AssertEquals @stockA, @stockB;
    EXEC tSQLt.AssertEquals @minus5, @stockA
       , 'The legacy negative-balance behaviour was not reproduced';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test char unknown part returns the same code]
AS
BEGIN
    EXEC MFS.CharFixture;

    DECLARE @rcA INT = 0, @rcB INT = 0;

    BEGIN TRY
        EXEC @rcA = legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'NO-SUCH-PART', 1, 'CHR-A', 'chr';
    END TRY
    BEGIN CATCH SET @rcA = -1; END CATCH

    BEGIN TRY
        EXEC @rcB = legacy.usp_ConsumeParts 'WO-CHR-B', N'NO-SUCH-PART', 1, 'CHR-B', 'chr';
    END TRY
    BEGIN CATCH SET @rcB = -1; END CATCH

    -- Both raise 'Part not found' before returning, so a caller with TRY/CATCH
    -- sees the error rather than the code. What matters is that they agree.
    EXEC tSQLt.AssertEquals @rcA, @rcB
       , 'Legacy and refactored disagree on the unknown-part path';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test char invalid quantity returns the same code]
AS
BEGIN
    EXEC MFS.CharFixture;

    DECLARE @rcA INT = 0, @rcB INT = 0;

    BEGIN TRY
        EXEC @rcA = legacy.usp_ConsumeParts_Legacy 'WO-CHR-A', N'HV-1120', 0, 'CHR-A', 'chr';
    END TRY
    BEGIN CATCH SET @rcA = -1; END CATCH

    BEGIN TRY
        EXEC @rcB = legacy.usp_ConsumeParts 'WO-CHR-B', N'HV-1120', 0, 'CHR-B', 'chr';
    END TRY
    BEGIN CATCH SET @rcB = -1; END CATCH

    EXEC tSQLt.AssertEquals @rcA, @rcB
       , 'Legacy and refactored disagree on the invalid-quantity path';

    -- and neither wrote anything
    DECLARE @rows INT = (SELECT COUNT(*) FROM legacy.PartsIssue
                         WHERE WorkOrderNo IN ('WO-CHR-A','WO-CHR-B'));
    EXEC tSQLt.AssertEquals 0, @rows, 'An issue row was written for a zero quantity';
END
GO
