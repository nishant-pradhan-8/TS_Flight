/*
================================================================================
  Member A — A_run_all.sql
  Snapshot checksums → run A_constraint / A_procedure / A_trigger → compare.

  HOW TO RUN IN SSMS (Windows)
    1. Query menu -> SQLCMD Mode (must be ON).
    2. Edit the ScriptRoot line below to the full path of this project's "sql"
       folder, with NO trailing backslash and NO spaces anywhere in the path
       (e.g. C:\TSI_FlightReservation\sql, not C:\My Files\...).
    3. Execute the whole file (nothing highlighted).
================================================================================
*/
:setvar ScriptRoot "C:\TSI_FlightReservation\sql"

USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
SET ARITHABORT ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

IF OBJECT_ID(N'tempdb..#snap') IS NOT NULL DROP TABLE #snap;
CREATE TABLE #snap
(
    phase VARCHAR(10) NOT NULL,
    tbl   SYSNAME     NOT NULL,
    cnt   INT         NOT NULL,
    chk   INT         NULL
);

INSERT INTO #snap(phase, tbl, cnt, chk)
SELECT 'BEFORE', v.tbl, v.cnt, v.chk
FROM (
    SELECT 'TICKET' AS tbl, COUNT(*) AS cnt, CHECKSUM_AGG(BINARY_CHECKSUM(*)) AS chk FROM dbo.TICKET
    UNION ALL SELECT 'BOOKING', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.BOOKING
    UNION ALL SELECT 'PAYMENT', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.PAYMENT
    UNION ALL SELECT 'CANCELLATION', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.CANCELLATION
    UNION ALL SELECT 'CREDIT_ENTRY', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.CREDIT_ENTRY
    UNION ALL SELECT 'CREDIT_USAGE', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.CREDIT_USAGE
    UNION ALL SELECT 'RESCHEDULE_LOG', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.RESCHEDULE_LOG
    UNION ALL SELECT 'PASSENGER', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.PASSENGER
) AS v;

PRINT N'=== BEFORE snapshot ===';
SELECT * FROM #snap WHERE phase='BEFORE' ORDER BY tbl;
GO

:r $(ScriptRoot)\tests\A_constraint.sql
:r $(ScriptRoot)\tests\A_procedure.sql
:r $(ScriptRoot)\tests\A_trigger.sql
:r $(ScriptRoot)\tests\A_concurrency.sql
GO

INSERT INTO #snap(phase, tbl, cnt, chk)
SELECT 'AFTER', v.tbl, v.cnt, v.chk
FROM (
    SELECT 'TICKET' AS tbl, COUNT(*) AS cnt, CHECKSUM_AGG(BINARY_CHECKSUM(*)) AS chk FROM dbo.TICKET
    UNION ALL SELECT 'BOOKING', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.BOOKING
    UNION ALL SELECT 'PAYMENT', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.PAYMENT
    UNION ALL SELECT 'CANCELLATION', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.CANCELLATION
    UNION ALL SELECT 'CREDIT_ENTRY', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.CREDIT_ENTRY
    UNION ALL SELECT 'CREDIT_USAGE', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.CREDIT_USAGE
    UNION ALL SELECT 'RESCHEDULE_LOG', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.RESCHEDULE_LOG
    UNION ALL SELECT 'PASSENGER', COUNT(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.PASSENGER
) AS v;

PRINT N'=== AFTER snapshot / diff ===';
SELECT
    b.tbl,
    b.cnt AS before_cnt,
    a.cnt AS after_cnt,
    b.chk AS before_chk,
    a.chk AS after_chk,
    CASE WHEN b.cnt = a.cnt AND ISNULL(b.chk,0) = ISNULL(a.chk,0) THEN 'PASS' ELSE 'FAIL' END AS snap_status
FROM #snap AS b
INNER JOIN #snap AS a ON a.tbl = b.tbl AND a.phase = 'AFTER'
WHERE b.phase = 'BEFORE'
ORDER BY b.tbl;
GO
