/*==============================================================================
  200-test-class.sql

  Creates the MFS test class (required by challenges/CONTRACT.md).

  Guarded rather than an unconditional tSQLt.NewTestClass: NewTestClass DROPs
  the schema and everything in it, so calling it from every test file would
  leave only whichever file deployed last.

  tSQLt wraps each test in a transaction and rolls it back, so these tests run
  against the real schema and the real seed data. That means the real
  constraints are exercised - tSQLt.FakeTable would disable them, and several
  of the rules being tested here are CHECK constraints.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

IF SCHEMA_ID(N'MFS') IS NULL
    EXEC tSQLt.NewTestClass 'MFS';
GO

/*------------------------------------------------------------------------------
  MFS.SetUp runs before every test in the class.
  Deliberately empty: the seed is deterministic and tSQLt rolls back, so each
  test starts from the same state without extra work.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE MFS.SetUp
AS
BEGIN
    SET NOCOUNT ON;
END
GO

/*------------------------------------------------------------------------------
  Helpers. Not tests - tSQLt only runs procedures whose name starts 'test'.
------------------------------------------------------------------------------*/
CREATE OR ALTER FUNCTION MFS.LocationId (@Code VARCHAR(10))
RETURNS INT
AS
BEGIN
    RETURN (SELECT LocationId FROM stock.StockLocation WHERE LocationCode = @Code);
END
GO

CREATE OR ALTER FUNCTION MFS.PartId (@PartNumber VARCHAR(20))
RETURNS INT
AS
BEGIN
    RETURN (SELECT PartId FROM stock.Part WHERE PartNumber = @PartNumber);
END
GO

/*------------------------------------------------------------------------------
  MFS.NewWorkOrder - creates a work order with a technician assigned, and
  returns its id. Most tests need one and none of them care how it was made.
------------------------------------------------------------------------------*/
CREATE OR ALTER PROCEDURE MFS.NewWorkOrder
      @SiteId       INT = 1
    , @TechnicianId INT = 1
    , @WorkOrderId  INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @num VARCHAR(20);
    EXEC ops.usp_WorkOrder_Create
          @SiteId = @SiteId
        , @CreatedBy = N'tsqlt'
        , @WorkOrderId = @WorkOrderId OUTPUT
        , @WorkOrderNumber = @num OUTPUT;
    EXEC ops.usp_WorkOrder_AssignTechnician
          @WorkOrderId = @WorkOrderId, @TechnicianId = @TechnicianId, @IsPrimary = 1;
END
GO
