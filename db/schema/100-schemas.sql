/*==============================================================================
  100-schemas.sql

  Additional schemas beyond the three the starter created.

    audit - append-only audit trail
    rpt   - reporting views, the only surface Finance can read
==============================================================================*/
USE MeridianFS;
GO

IF SCHEMA_ID(N'audit') IS NULL EXEC (N'CREATE SCHEMA audit AUTHORIZATION dbo;');
GO
IF SCHEMA_ID(N'rpt') IS NULL EXEC (N'CREATE SCHEMA rpt AUTHORIZATION dbo;');
GO
