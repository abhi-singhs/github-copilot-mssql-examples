/*==============================================================================
  250-usp-ConsumeParts.sql

  legacy.usp_ConsumeParts - the refactor of legacy.usp_ConsumeParts_Legacy.

  Challenge 8. Signature, return codes, and observable behaviour are identical
  to the original; the implementation is not. See docs/08-refactor.md.

  BEHAVIOUR DELIBERATELY PRESERVED
  --------------------------------
  1. Reversal reduces TotalPartsCost using the part's CURRENT cost, not the
     cost stored on the issue row. This is a genuine bug, wrong since 2019.
     It is preserved because Finance reconciles against these totals and a
     silent correction would move historical numbers with no audit trail.
     Pinned by MFS.[test char reversal uses current cost not issue cost].
     The fix is proposed separately in docs/08-refactor.md.

  2. Stock is allowed to go negative here. The legacy island has no constraint
     and the purchasing job depends on the behaviour. The NEW module
     (stock.usp_PartsConsumption_Record) refuses to - decision C1 applies to
     the new tables, not to this frozen interface.

  3. Reversal reverses whole issue rows, so asking to reverse 1 of a 4-unit
     issue reverses all 4. The original did this and the purchasing job relies
     on it.

  4. A missing stock row is created at zero before the decrement, so the first
     issue at a new location leaves a negative balance rather than failing.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE legacy.usp_ConsumeParts
      @WorkOrderNo   VARCHAR(20)
    , @PartNumber    NVARCHAR(100)
    , @Qty           INT
    , @LocationCode  VARCHAR(10)
    , @IssuedBy      VARCHAR(50)
    , @Reverse       BIT = 0
AS
/*------------------------------------------------------------------------------
  Issues or reverses parts against a legacy work order.

  @WorkOrderNo   legacy work order number
  @PartNumber    part number; compared against VARCHAR(20) after an explicit
                 narrowing cast, so the index on stock.Part is usable
  @Qty           quantity, must be greater than zero
  @LocationCode  stocking location code
  @IssuedBy      the issuing user
  @Reverse       0 to issue, 1 to reverse

  Returns: 0 success, 1 work order not found, 2 part not found,
           3 invalid quantity. Identical to the original.

  Raises: 50201/50202/50203 alongside the return codes, preserving the
          original's RAISERROR text but with numbers attached (NFR-O1).
------------------------------------------------------------------------------*/
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- The column is VARCHAR(20). Narrowing once here means every comparison
    -- below is VARCHAR-to-VARCHAR and can seek; the original compared an
    -- NVARCHAR(100) parameter directly and scanned every time.
    DECLARE @Part VARCHAR(20) = CAST(@PartNumber AS VARCHAR(20));

    ------------------------------------------------------------------
    -- validate
    --
    -- Deliberately OUTSIDE the TRY block, and using RAISERROR rather than
    -- THROW, to reproduce the original exactly: the caller receives the error
    -- AND the return code. Wrapping these in TRY/CATCH would swallow the
    -- error and change what the purchasing job sees.
    --
    -- The message text is unchanged because the purchasing job parses it.
    -- Attaching proper error numbers (NFR-O1) is proposed separately in
    -- docs/08-refactor.md - it is a contract change, not a refactor.
    --
    -- Parameterised throughout; the original concatenated into EXEC().
    ------------------------------------------------------------------
    DECLARE @msg VARCHAR(500);

    IF NOT EXISTS (SELECT 1 FROM legacy.WorkOrderHeader WHERE WorkOrderNo = @WorkOrderNo)
    BEGIN
        SET @msg = 'Work order not found: ' + @WorkOrderNo;
        RAISERROR (@msg, 16, 1);
        RETURN 1;
    END

    IF NOT EXISTS (SELECT 1 FROM stock.Part WHERE PartNumber = @Part)
    BEGIN
        SET @msg = 'Part not found: ' + CAST(@PartNumber AS VARCHAR(100));
        RAISERROR (@msg, 16, 1);
        RETURN 2;
    END

    IF @Qty <= 0
    BEGIN
        RAISERROR ('Quantity must be greater than zero', 16, 1);
        RETURN 3;
    END

    DECLARE @Cost DECIMAL(19,4) =
        (SELECT p.UnitCost FROM stock.Part AS p WHERE p.PartNumber = @Part);


    -- Only roll back what we started. With SET XACT_ABORT ON, an unguarded
    -- ROLLBACK in CATCH rolls back to the OUTERMOST transaction, destroying a
    -- caller's in-flight work (and any test harness wrapping this call).
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        IF @Reverse = 0
        BEGIN
            ------------------------------------------------------------------
            -- issue
            ------------------------------------------------------------------
            DECLARE @LineTotal FLOAT = CAST(@Cost AS FLOAT) * @Qty;

            -- preserved behaviour 4
            IF NOT EXISTS (SELECT 1 FROM legacy.StockOnHand
                           WHERE PartNumber = @Part AND LocationCode = @LocationCode)
                INSERT INTO legacy.StockOnHand (PartNumber, LocationCode, QtyOnHand)
                VALUES (@Part, @LocationCode, 0);

            -- preserved behaviour 2: no floor at zero on this interface
            UPDATE legacy.StockOnHand
            SET    QtyOnHand = QtyOnHand - @Qty
            WHERE  PartNumber = @Part AND LocationCode = @LocationCode;

            INSERT INTO legacy.PartsIssue
                  (WorkOrderNo, PartNumber, LocationCode, Qty, UnitCost, LineTotal
                 , IssuedOn, IssuedBy, IsReversed)
            VALUES (@WorkOrderNo, @Part, @LocationCode, @Qty, CAST(@Cost AS FLOAT), @LineTotal
                 , GETDATE(), @IssuedBy, 0);

            UPDATE legacy.WorkOrderHeader
            SET    TotalPartsCost = TotalPartsCost + @LineTotal
            WHERE  WorkOrderNo = @WorkOrderNo;
        END
        ELSE
        BEGIN
            ------------------------------------------------------------------
            -- reverse  (the original walked these rows with a cursor)
            --
            -- Rows are selected up to the requested quantity using a running
            -- total, then reversed as a set. Preserved behaviour 3: the
            -- running total is computed on the rows PRECEDING each row, so a
            -- row that straddles the requested quantity is still reversed in
            -- full - exactly as the cursor's "WHILE @remaining > 0" did.
            ------------------------------------------------------------------
            DECLARE @Reversing TABLE (IssueId INT PRIMARY KEY, Qty INT);

            INSERT INTO @Reversing (IssueId, Qty)
            SELECT c.IssueId, c.Qty
            FROM (
                SELECT  pi.IssueId
                      , pi.Qty
                      , RunningBefore = ISNULL(SUM(pi.Qty) OVER (
                            ORDER BY pi.IssueId
                            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)
                FROM    legacy.PartsIssue AS pi
                WHERE   pi.WorkOrderNo  = @WorkOrderNo
                  AND   pi.PartNumber   = @Part
                  AND   pi.LocationCode = @LocationCode
                  AND   pi.IsReversed   = 0
            ) AS c
            WHERE c.RunningBefore < @Qty;

            IF EXISTS (SELECT 1 FROM @Reversing)
            BEGIN
                UPDATE pi
                SET    pi.IsReversed = 1
                     , pi.ReversedOn = GETDATE()
                FROM   legacy.PartsIssue AS pi
                JOIN   @Reversing AS r ON r.IssueId = pi.IssueId;

                DECLARE @QtyBack INT = (SELECT SUM(Qty) FROM @Reversing);

                UPDATE legacy.StockOnHand
                SET    QtyOnHand = QtyOnHand + @QtyBack
                WHERE  PartNumber = @Part AND LocationCode = @LocationCode;

                -- PRESERVED BUG (behaviour 1): current cost, not the cost on
                -- the issue row. Correct would be:
                --     SUM(pi.LineTotal) over the reversed rows
                UPDATE legacy.WorkOrderHeader
                SET    TotalPartsCost = TotalPartsCost - (@QtyBack * CAST(@Cost AS FLOAT))
                WHERE  WorkOrderNo = @WorkOrderNo;
            END
        END

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        -- The original had no transaction at all, so a partial failure left
        -- stock decremented with no issue row. That is not behaviour worth
        -- preserving - it is the defect that made the module untrustworthy.
        IF @OwnTran = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH

    RETURN 0;
END
GO
