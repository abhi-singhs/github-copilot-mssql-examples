/*==============================================================================
  150-audit.sql

  Append-only audit trail (NFR-A1 to NFR-A5).

  DESIGN DECISIONS
  ----------------
  Retained 7 years, independent of the 18-month work order purge (C5). There is
  deliberately NO foreign key from audit back to ops.WorkOrder: an FK would
  either block the purge or cascade into the audit trail, and both break
  retention. The work order key is stored as a value, not a reference.

  One row per changed column rather than a JSON blob per row. It costs more
  space and makes "who changed the cost on this line, and when" a single seek
  instead of a scan plus JSON parse - which is the question that actually gets
  asked at 02:00.

  NFR-A5: audit rows are written inside the business transaction, so a rolled
  back business change leaves no audit trace. That is correct - the audit trail
  must not report writes that never happened. Failed-attempt logging is a
  separate concern and would need its own out-of-transaction mechanism.
==============================================================================*/
USE MeridianFS;
GO

IF OBJECT_ID(N'audit.ChangeLog', N'U') IS NULL
BEGIN
    CREATE TABLE audit.ChangeLog
    (
        ChangeLogId     BIGINT         NOT NULL IDENTITY(1,1),
        TableSchema     SYSNAME        NOT NULL,
        TableName       SYSNAME        NOT NULL,
        PrimaryKeyValue VARCHAR(100)   NOT NULL,
        ColumnName      SYSNAME        NULL,
        Operation       CHAR(1)        NOT NULL,      -- I / U / D
        OldValue        NVARCHAR(500)  NULL,
        NewValue        NVARCHAR(500)  NULL,
        ChangedAtUtc    datetime2(3)   NOT NULL CONSTRAINT DF_ChangeLog_ChangedAt DEFAULT (SYSUTCDATETIME()),
        -- NFR-A2: the database principal is MFS_AppRole for every row, which
        -- tells you nothing. The application user is the one that matters.
        DatabasePrincipal NVARCHAR(128) NOT NULL CONSTRAINT DF_ChangeLog_DbPrincipal DEFAULT (SUSER_SNAME()),
        ApplicationUser   NVARCHAR(128) NULL,
        HostName          NVARCHAR(128) NULL CONSTRAINT DF_ChangeLog_HostName DEFAULT (HOST_NAME()),

        CONSTRAINT PK_ChangeLog           PRIMARY KEY CLUSTERED (ChangeLogId),
        CONSTRAINT CK_ChangeLog_Operation CHECK (Operation IN ('I','U','D'))
    );

    CREATE INDEX IX_ChangeLog_Table    ON audit.ChangeLog (TableSchema, TableName, PrimaryKeyValue);
    CREATE INDEX IX_ChangeLog_ChangedAt ON audit.ChangeLog (ChangedAtUtc);
END
GO

/*------------------------------------------------------------------------------
  audit.SessionContext

  CONTEXT_INFO / SESSION_CONTEXT carries the application user from the caller
  into the triggers, since the connection is pooled and every row would
  otherwise be attributed to the service account.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'audit.usp_SetApplicationUser', N'P') IS NOT NULL
    DROP PROCEDURE audit.usp_SetApplicationUser;
GO

CREATE PROCEDURE audit.usp_SetApplicationUser
      @ApplicationUser NVARCHAR(128)
AS
/*------------------------------------------------------------------------------
  Records the application-level user for the current session so audit triggers
  can attribute changes to a person rather than to the pooled service account.

  @ApplicationUser  the end user's identifier, as known to the application

  Raises: nothing.
------------------------------------------------------------------------------*/
BEGIN
    SET NOCOUNT ON;
    EXEC sys.sp_set_session_context @key = N'ApplicationUser',
                                    @value = @ApplicationUser,
                                    @read_only = 0;
END
GO

/*------------------------------------------------------------------------------
  NFR-A3: append-only. DENY blocks the roles; the trigger also blocks db_owner,
  which DENY on a role does not.
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'audit.trg_ChangeLog_AppendOnly', N'TR') IS NOT NULL
    DROP TRIGGER audit.trg_ChangeLog_AppendOnly;
GO

CREATE TRIGGER audit.trg_ChangeLog_AppendOnly
ON audit.ChangeLog
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    ROLLBACK TRANSACTION;
    THROW 50090, 'audit.ChangeLog is append-only. Rows cannot be updated or deleted.', 1;
END
GO
