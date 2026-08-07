/*==============================================================================
  00-database.sql
  Creates the MeridianFS database and the schemas the starter objects live in.

  Idempotent: safe to re-run (NFR-M7).
==============================================================================*/
SET NOCOUNT ON;
GO

IF DB_ID(N'MeridianFS') IS NULL
BEGIN
    PRINT 'Creating database MeridianFS...';
    CREATE DATABASE MeridianFS;
END
GO

ALTER DATABASE MeridianFS SET RECOVERY SIMPLE;
GO

USE MeridianFS;
GO

/*------------------------------------------------------------------------------
  Schemas

  ref    - slow-changing reference / lookup data
  ops    - operational entities (technicians, work orders)
  stock  - parts and stock

  You will almost certainly need at least one more. Add it in db/schema/.
------------------------------------------------------------------------------*/
IF SCHEMA_ID(N'ref') IS NULL EXEC (N'CREATE SCHEMA ref AUTHORIZATION dbo;');
GO
IF SCHEMA_ID(N'ops') IS NULL EXEC (N'CREATE SCHEMA ops AUTHORIZATION dbo;');
GO
IF SCHEMA_ID(N'stock') IS NULL EXEC (N'CREATE SCHEMA stock AUTHORIZATION dbo;');
GO

PRINT 'Database and schemas ready.';
GO
