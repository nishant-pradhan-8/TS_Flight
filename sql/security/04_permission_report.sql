/*
================================================================================
  TSI_DB — security/04_permission_report.sql
  Catalog report: one readable row per principal / object / permission / state.
  Intended as a screenshot source for the assignment report.
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
GO

SELECT
    dp.name AS principal_name,
    dp.type_desc AS principal_type,
    ISNULL(rol.name, N'(n/a)') AS member_of_role,
    ISNULL(OBJECT_SCHEMA_NAME(p.major_id), N'') AS schema_name,
    CASE
        WHEN p.class_desc = N'TYPE' THEN TYPE_NAME(p.major_id)
        WHEN p.class = 0 THEN N'DATABASE'
        ELSE ISNULL(OBJECT_NAME(p.major_id), N'')
    END AS object_name,
    ISNULL(COL_NAME(p.major_id, p.minor_id), N'') AS column_name,
    p.permission_name,
    p.state_desc AS permission_state
FROM sys.database_permissions AS p
INNER JOIN sys.database_principals AS dp
    ON dp.principal_id = p.grantee_principal_id
LEFT JOIN sys.database_role_members AS rm
    ON rm.member_principal_id = dp.principal_id
LEFT JOIN sys.database_principals AS rol
    ON rol.principal_id = rm.role_principal_id
WHERE dp.name IN (
        N'tsi_reservation_agent',
        N'tsi_ops_manager',
        N'tsi_analyst',
        N'rl_reservation_agent',
        N'rl_ops_manager',
        N'rl_analyst'
      )
  AND p.permission_name <> N'CONNECT'  /* omit default CONNECT noise */
ORDER BY
    CASE dp.name
        WHEN N'rl_reservation_agent' THEN 1
        WHEN N'tsi_reservation_agent' THEN 2
        WHEN N'rl_ops_manager' THEN 3
        WHEN N'tsi_ops_manager' THEN 4
        WHEN N'rl_analyst' THEN 5
        WHEN N'tsi_analyst' THEN 6
        ELSE 9
    END,
    object_name,
    column_name,
    permission_name,
    permission_state;
GO

/* Role membership snapshot */
SELECT
    r.name AS role_name,
    m.name AS member_name,
    m.type_desc AS member_type
FROM sys.database_role_members AS rm
INNER JOIN sys.database_principals AS r
    ON r.principal_id = rm.role_principal_id
INNER JOIN sys.database_principals AS m
    ON m.principal_id = rm.member_principal_id
WHERE r.name IN (N'rl_reservation_agent', N'rl_ops_manager', N'rl_analyst')
ORDER BY r.name, m.name;
GO
