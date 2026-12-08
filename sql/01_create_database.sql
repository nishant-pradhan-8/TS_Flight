/*
================================================================================
  TSI_DB — 01_create_database.sql
  Creates the TSI_DB database if it does not exist.
  Re-runnable. Open and execute in SSMS (or any SQL Server client).
================================================================================
*/
SET NOCOUNT ON;
GO

IF DB_ID(N'TSI_DB') IS NULL
BEGIN
    CREATE DATABASE TSI_DB;
    PRINT N'Created database TSI_DB.';
END
ELSE
BEGIN
    PRINT N'Database TSI_DB already exists.';
END
GO

USE TSI_DB;
GO

ALTER DATABASE TSI_DB SET RECOVERY SIMPLE;
GO
