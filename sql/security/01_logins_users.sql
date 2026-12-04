/*
================================================================================
  TSI_DB — security/01_logins_users.sql
  Server logins, database users, custom roles, and role membership.

  Re-runnable: drop memberships → users → roles → logins (safe order), then recreate.
  Passwords are PLACEHOLDERS only — replace '<<SET_STRONG_PASSWORD>>' before production.
  CHECK_POLICY = ON. No user is placed in db_owner / db_datareader / db_datawriter / sysadmin.
================================================================================
*/
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
GO

/*------------------------------------------------------------------------------
  DROP — role members, users, roles (database), then logins (server)
------------------------------------------------------------------------------*/
USE TSI_DB;
GO

IF IS_ROLEMEMBER(N'rl_reservation_agent', N'tsi_reservation_agent') = 1
    ALTER ROLE rl_reservation_agent DROP MEMBER tsi_reservation_agent;
IF IS_ROLEMEMBER(N'rl_ops_manager', N'tsi_ops_manager') = 1
    ALTER ROLE rl_ops_manager DROP MEMBER tsi_ops_manager;
IF IS_ROLEMEMBER(N'rl_analyst', N'tsi_analyst') = 1
    ALTER ROLE rl_analyst DROP MEMBER tsi_analyst;
GO

IF USER_ID(N'tsi_reservation_agent') IS NOT NULL DROP USER tsi_reservation_agent;
IF USER_ID(N'tsi_ops_manager') IS NOT NULL DROP USER tsi_ops_manager;
IF USER_ID(N'tsi_analyst') IS NOT NULL DROP USER tsi_analyst;
GO

IF DATABASE_PRINCIPAL_ID(N'rl_reservation_agent') IS NOT NULL DROP ROLE rl_reservation_agent;
IF DATABASE_PRINCIPAL_ID(N'rl_ops_manager') IS NOT NULL DROP ROLE rl_ops_manager;
IF DATABASE_PRINCIPAL_ID(N'rl_analyst') IS NOT NULL DROP ROLE rl_analyst;
GO

USE master;
GO

IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'tsi_reservation_agent')
    DROP LOGIN tsi_reservation_agent;
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'tsi_ops_manager')
    DROP LOGIN tsi_ops_manager;
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'tsi_analyst')
    DROP LOGIN tsi_analyst;
GO

/*------------------------------------------------------------------------------
  CREATE LOGINS
  Password is a PLACEHOLDER only — replace before any real deployment.
  Form includes upper/lower/digit/symbol so CHECK_POLICY = ON succeeds in lab.
------------------------------------------------------------------------------*/
CREATE LOGIN tsi_reservation_agent
    WITH PASSWORD = N'<<SET_STRONG_PASSWORD_1a!>>',
         CHECK_POLICY = ON,
         CHECK_EXPIRATION = OFF;
CREATE LOGIN tsi_ops_manager
    WITH PASSWORD = N'<<SET_STRONG_PASSWORD_1a!>>',
         CHECK_POLICY = ON,
         CHECK_EXPIRATION = OFF;
CREATE LOGIN tsi_analyst
    WITH PASSWORD = N'<<SET_STRONG_PASSWORD_1a!>>',
         CHECK_POLICY = ON,
         CHECK_EXPIRATION = OFF;
GO

/*------------------------------------------------------------------------------
  DATABASE USERS + CUSTOM ROLES + MEMBERSHIP
------------------------------------------------------------------------------*/
USE TSI_DB;
GO

CREATE USER tsi_reservation_agent FOR LOGIN tsi_reservation_agent;
CREATE USER tsi_ops_manager FOR LOGIN tsi_ops_manager;
CREATE USER tsi_analyst FOR LOGIN tsi_analyst;
GO

CREATE ROLE rl_reservation_agent AUTHORIZATION dbo;
CREATE ROLE rl_ops_manager AUTHORIZATION dbo;
CREATE ROLE rl_analyst AUTHORIZATION dbo;
GO

ALTER ROLE rl_reservation_agent ADD MEMBER tsi_reservation_agent;
ALTER ROLE rl_ops_manager ADD MEMBER tsi_ops_manager;
ALTER ROLE rl_analyst ADD MEMBER tsi_analyst;
GO

PRINT N'01_logins_users.sql: logins, users, roles and membership created.';
GO
