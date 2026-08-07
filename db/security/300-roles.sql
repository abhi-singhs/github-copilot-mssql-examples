/*==============================================================================
  300-roles.sql

  Least privilege (NFR-S3, NFR-S4, NFR-S5).

    MFS_AppRole        the application. EXECUTE on procedures. No table DML.
    MFS_ReportingRole  Finance. SELECT on rpt views only. No base tables.

  Neither role is a member of db_datareader, db_datawriter, or db_owner, and
  no procedure uses EXECUTE AS OWNER to route around a missing grant.

  Ownership chaining does the work: the procedures and the base tables share
  an owner (dbo), so EXECUTE on the procedure is sufficient for it to touch
  the tables, while the caller still cannot touch them directly.

  Idempotent (NFR-M7).
==============================================================================*/
USE MeridianFS;
GO
SET NOCOUNT ON;
GO

IF DATABASE_PRINCIPAL_ID(N'MFS_AppRole') IS NULL
    CREATE ROLE MFS_AppRole AUTHORIZATION dbo;
GO

IF DATABASE_PRINCIPAL_ID(N'MFS_ReportingRole') IS NULL
    CREATE ROLE MFS_ReportingRole AUTHORIZATION dbo;
GO

/*------------------------------------------------------------------------------
  Application: EXECUTE on every procedure and inline TVF, and nothing else.

  Granted per object rather than GRANT EXECUTE ON SCHEMA::stock, so that a new
  object is not automatically exposed. sp_executesql with QUOTENAME() for the
  identifiers - there is no way to parameterise an object name (NFR-S1).
------------------------------------------------------------------------------*/
DECLARE @sql NVARCHAR(MAX) = N'';

-- EXECUTE applies to procedures and SCALAR functions. Inline and multi-statement
-- table-valued functions are queried, not executed, so they take SELECT.
SELECT @sql = @sql + N'GRANT '
                   + CASE WHEN o.type IN ('P', 'FN') THEN N'EXECUTE' ELSE N'SELECT' END
                   + N' ON ' + QUOTENAME(s.name) + N'.' + QUOTENAME(o.name)
                   + N' TO MFS_AppRole;' + CHAR(10)
FROM   sys.objects  AS o
JOIN   sys.schemas  AS s ON s.schema_id = o.schema_id
WHERE  o.is_ms_shipped = 0
  AND  o.type IN ('P', 'FN', 'IF', 'TF')
  AND  s.name IN ('ops', 'stock', 'audit', 'legacy');

IF @sql <> N'' EXEC sys.sp_executesql @sql;
GO

/*------------------------------------------------------------------------------
  Finance: SELECT on reporting views only.
------------------------------------------------------------------------------*/
DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql = @sql + N'GRANT SELECT ON '
                   + QUOTENAME(s.name) + N'.' + QUOTENAME(v.name)
                   + N' TO MFS_ReportingRole;' + CHAR(10)
FROM   sys.views   AS v
JOIN   sys.schemas AS s ON s.schema_id = v.schema_id
WHERE  s.name = 'rpt';

IF @sql <> N'' EXEC sys.sp_executesql @sql;
GO

/*------------------------------------------------------------------------------
  Belt and braces. Ownership chaining means a table grant was never needed,
  but an explicit DENY survives someone later adding one by accident.

  NFR-A3: nothing may amend the audit trail. The trigger on audit.ChangeLog
  catches db_owner, which a role-level DENY does not.
------------------------------------------------------------------------------*/
DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql = @sql + N'DENY INSERT, UPDATE, DELETE ON '
                   + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name)
                   + N' TO MFS_ReportingRole;' + CHAR(10)
FROM   sys.tables  AS t
JOIN   sys.schemas AS s ON s.schema_id = t.schema_id
WHERE  s.name IN ('ref', 'ops', 'stock', 'audit');

SELECT @sql = @sql + N'DENY UPDATE, DELETE ON audit.ChangeLog TO MFS_AppRole;' + CHAR(10);

IF @sql <> N'' EXEC sys.sp_executesql @sql;
GO

PRINT 'Roles and grants applied.';
GO
