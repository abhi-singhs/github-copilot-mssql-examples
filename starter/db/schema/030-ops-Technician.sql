/*==============================================================================
  ops.Technician

  Field technicians. Every technician belongs to a region and drives exactly one
  van (FR-10) - though the van itself is a stocking location you have not been
  given yet.
==============================================================================*/
USE MeridianFS;
GO

IF OBJECT_ID(N'ops.Technician', N'U') IS NULL
BEGIN
CREATE TABLE ops.Technician
(
    TechnicianId    INT             NOT NULL IDENTITY(1, 1),
    EmployeeCode    VARCHAR(10)     NOT NULL,
    FirstName       NVARCHAR(50)    NOT NULL,
    LastName        NVARCHAR(50)    NOT NULL,
    Email           NVARCHAR(50)    NULL,
    RegionId        INT             NULL,
    HireDate        DATE            NOT NULL,
    IsActive        BIT             NOT NULL CONSTRAINT DF_Technician_IsActive DEFAULT (1),
    CreatedAt       datetime        NOT NULL CONSTRAINT DF_Technician_CreatedAt DEFAULT (GETDATE()),

    CONSTRAINT PK_Technician            PRIMARY KEY CLUSTERED (TechnicianId),
    CONSTRAINT UQ_Technician_EmpCode    UNIQUE (EmployeeCode),
    CONSTRAINT FK_Technician_Region     FOREIGN KEY (RegionId) REFERENCES ref.Region (RegionId)
);
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.extended_properties
               WHERE major_id = OBJECT_ID(N'ops.Technician') AND minor_id = 0 AND name = N'MS_Description')
EXEC sys.sp_addextendedproperty
      @name = N'MS_Description'
    , @value = N'Field technicians who execute work orders and consume parts.'
    , @level0type = N'SCHEMA', @level0name = N'ops'
    , @level1type = N'TABLE',  @level1name = N'Technician';
GO
