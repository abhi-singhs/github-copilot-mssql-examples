/*==============================================================================
  230-tests-security.sql

  Security tests. Permissions drift; a test is the only thing that notices.
==============================================================================*/
USE MeridianFS;
GO
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE MFS.[test injection payload is treated as data not code]
AS
BEGIN
    -- The payload that succeeds against legacy.usp_ConsumeParts_Legacy.
    -- Against the refactored procedure the parameter is bound, never
    -- concatenated, so the part lookup simply misses and it returns 2.
    DECLARE @rc INT;
    DECLARE @costBefore DECIMAL(19,4) =
        (SELECT UnitCost FROM stock.Part WHERE PartNumber = 'HV-1120');

    BEGIN TRY
        EXEC @rc = legacy.usp_ConsumeParts
              @WorkOrderNo  = 'WO-NW-004182'
            , @PartNumber   = N'X''; UPDATE stock.Part SET UnitCost = 0.01; SELECT 1 --'
            , @Qty          = 1
            , @LocationCode = 'VAN-0417'
            , @IssuedBy     = 'attacker';
    END TRY
    BEGIN CATCH
        SET @rc = 2;   -- 'Part not found' surfaces as an error as well as a code
    END CATCH

    DECLARE @costAfter DECIMAL(19,4) =
        (SELECT UnitCost FROM stock.Part WHERE PartNumber = 'HV-1120');
    DECLARE @nuked INT = (SELECT COUNT(*) FROM stock.Part WHERE UnitCost = 0.01);

    EXEC tSQLt.AssertEquals @costBefore, @costAfter, 'The injected UPDATE executed.';
    EXEC tSQLt.AssertEquals 0, @nuked, 'The injected UPDATE affected rows.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test injection payload in the location code does not execute]
AS
BEGIN
    DECLARE @wo INT, @cid BIGINT, @part INT = MFS.PartId('HV-0034');
    DECLARE @rowsBefore INT = (SELECT COUNT(*) FROM stock.PartStock);

    EXEC MFS.NewWorkOrder @WorkOrderId = @wo OUTPUT;

    BEGIN TRY
        -- @LocationId is an INT, so the payload cannot even be supplied; the
        -- equivalent attack against the new module is a non-existent id.
        EXEC stock.usp_PartsConsumption_Record
              @WorkOrderId = @wo, @PartId = @part, @LocationId = -999, @TechnicianId = 1
            , @Quantity = 1, @RecordedBy = N'''; DELETE FROM stock.PartStock; --'
            , @ConsumptionId = @cid OUTPUT;
    END TRY
    BEGIN CATCH
        -- expected: 50111, location not found
    END CATCH

    DECLARE @rowsAfter INT = (SELECT COUNT(*) FROM stock.PartStock);
    EXEC tSQLt.AssertEquals @rowsBefore, @rowsAfter
       , 'Stock rows were deleted - the RecordedBy payload executed.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test security app role has no table level DML permission]
AS
BEGIN
    -- NFR-S3. Ownership chaining means the role never needs a table grant;
    -- this test catches someone adding one "to make it work".
    DECLARE @granted INT =
    (
        SELECT COUNT(*)
        FROM   sys.database_permissions AS dp
        JOIN   sys.database_principals  AS pr ON pr.principal_id = dp.grantee_principal_id
        JOIN   sys.objects              AS o  ON o.object_id     = dp.major_id
        WHERE  pr.name = 'MFS_AppRole'
          AND  o.type  = 'U'
          AND  dp.permission_name IN ('SELECT','INSERT','UPDATE','DELETE')
          AND  dp.state_desc = 'GRANT'
    );

    EXEC tSQLt.AssertEquals 0, @granted
       , 'MFS_AppRole has been granted table-level DML.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test security reporting role cannot read base tables]
AS
BEGIN
    -- NFR-S4. Finance reads rpt views and nothing else.
    DECLARE @onTables INT =
    (
        SELECT COUNT(*)
        FROM   sys.database_permissions AS dp
        JOIN   sys.database_principals  AS pr ON pr.principal_id = dp.grantee_principal_id
        JOIN   sys.objects              AS o  ON o.object_id     = dp.major_id
        WHERE  pr.name = 'MFS_ReportingRole'
          AND  o.type  = 'U'
          AND  dp.state_desc = 'GRANT'
    );

    DECLARE @onViews INT =
    (
        SELECT COUNT(*)
        FROM   sys.database_permissions AS dp
        JOIN   sys.database_principals  AS pr ON pr.principal_id = dp.grantee_principal_id
        JOIN   sys.objects              AS o  ON o.object_id     = dp.major_id
        WHERE  pr.name = 'MFS_ReportingRole'
          AND  o.type  = 'V'
          AND  dp.permission_name = 'SELECT'
          AND  dp.state_desc = 'GRANT'
    );

    EXEC tSQLt.AssertEquals 0, @onTables, 'MFS_ReportingRole can read a base table.';
    IF @onViews = 0
        EXEC tSQLt.Fail 'MFS_ReportingRole has no SELECT on any reporting view.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test security roles are not in fixed database roles]
AS
BEGIN
    DECLARE @memberships INT =
    (
        SELECT COUNT(*)
        FROM   sys.database_role_members AS rm
        JOIN   sys.database_principals   AS r ON r.principal_id = rm.role_principal_id
        JOIN   sys.database_principals   AS m ON m.principal_id = rm.member_principal_id
        WHERE  m.name IN ('MFS_AppRole','MFS_ReportingRole')
          AND  r.name IN ('db_datareader','db_datawriter','db_owner')
    );

    EXEC tSQLt.AssertEquals 0, @memberships
       , 'A capstone role is a member of a fixed database role.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test security audit log rejects an update]
AS
BEGIN
    /*
      NFR-A3, append-only.

      The protection is asserted structurally rather than by attempting the
      UPDATE. audit.trg_ChangeLog_AppendOnly has to ROLLBACK to stop the write,
      and a trigger's ROLLBACK unwinds the outermost transaction - which is the
      one tSQLt is using to isolate this test. Executing the update here would
      destroy the harness rather than fail the test.

      The destructive path is verified manually; see docs/04-security.md.
      Knowing which behaviours your test harness cannot express is part of
      testing it.
    */
    DECLARE @trigger INT =
    (
        SELECT COUNT(*)
        FROM   sys.triggers AS tr
        WHERE  tr.parent_id = OBJECT_ID('audit.ChangeLog')
          AND  tr.is_disabled = 0
          AND  EXISTS (SELECT 1 FROM sys.trigger_events AS te
                       WHERE te.object_id = tr.object_id AND te.type_desc = 'UPDATE')
          AND  EXISTS (SELECT 1 FROM sys.trigger_events AS te
                       WHERE te.object_id = tr.object_id AND te.type_desc = 'DELETE')
    );

    DECLARE @denied INT =
    (
        SELECT COUNT(*)
        FROM   sys.database_permissions AS dp
        JOIN   sys.database_principals  AS pr ON pr.principal_id = dp.grantee_principal_id
        WHERE  dp.major_id = OBJECT_ID('audit.ChangeLog')
          AND  pr.name = 'MFS_AppRole'
          AND  dp.permission_name IN ('UPDATE','DELETE')
          AND  dp.state_desc = 'DENY'
    );

    IF @trigger = 0
        EXEC tSQLt.Fail 'audit.ChangeLog has no enabled UPDATE/DELETE guard trigger.';

    DECLARE @two INT = 2;
    EXEC tSQLt.AssertEquals @two, @denied
       , 'MFS_AppRole is not denied UPDATE and DELETE on the audit trail.';
END
GO

CREATE OR ALTER PROCEDURE MFS.[test security no persisted object uses dynamic SQL on a parameter]
AS
BEGIN
    -- NFR-S1 as a test rather than only a CI grep, so it also fires locally.
    -- db/security/300-roles.sql builds GRANT statements with sp_executesql and
    -- QUOTENAME, which is the sanctioned exception - it takes no parameters.
    DECLARE @offenders INT =
    (
        SELECT COUNT(*)
        FROM   sys.sql_modules AS m
        JOIN   sys.objects     AS o ON o.object_id = m.object_id
        JOIN   sys.schemas     AS s ON s.schema_id = o.schema_id
        WHERE  s.name IN ('ops','stock','audit','rpt')
          AND  o.type IN ('P','FN','IF','TF','V','TR')
          AND  (m.definition LIKE '%EXEC(%@%' OR m.definition LIKE '%EXECUTE(%@%')
    );

    EXEC tSQLt.AssertEquals 0, @offenders
       , 'A persisted object executes a constructed string.';
END
GO
