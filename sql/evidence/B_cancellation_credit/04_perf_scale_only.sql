/*
  Synthetic scale test only (schema perf). dbo indexed view already deployed.
*/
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

PRINT N'=== SYNTHETIC SCALE (schema perf): build ===';
IF EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'perf')
BEGIN
    DECLARE @drop NVARCHAR(MAX) = N'';
    SELECT @drop = @drop + N'DROP VIEW perf.' + QUOTENAME(v.name) + N';'
    FROM sys.views v WHERE v.schema_id = SCHEMA_ID(N'perf');
    SELECT @drop = @drop + N'DROP TABLE perf.' + QUOTENAME(t.name) + N';'
    FROM sys.tables t WHERE t.schema_id = SCHEMA_ID(N'perf');
    IF LEN(@drop) > 0 EXEC sys.sp_executesql @drop;
    DROP SCHEMA perf;
END;
GO
CREATE SCHEMA perf;
GO

SELECT credit_entry_id, credit_account_id, amount_issued, issue_date, expiry_date
INTO perf.CREDIT_ENTRY
FROM dbo.CREDIT_ENTRY;

SELECT credit_entry_id, payment_id, amount_applied
INTO perf.CREDIT_USAGE
FROM dbo.CREDIT_USAGE;
GO

IF OBJECT_ID(N'tempdb..#perf_ce_ids') IS NOT NULL DROP TABLE #perf_ce_ids;
SELECT ROW_NUMBER() OVER (ORDER BY credit_entry_id) AS rn, credit_entry_id
INTO #perf_ce_ids
FROM perf.CREDIT_ENTRY;
DECLARE @ce_cnt INT = (SELECT COUNT(*) FROM #perf_ce_ids);
DECLARE @target INT = 1000000;
DECLARE @have INT = (SELECT COUNT(*) FROM perf.CREDIT_USAGE);
WHILE @have < @target
BEGIN
    DECLARE @batch INT = CASE WHEN @target - @have > 100000 THEN 100000 ELSE @target - @have END;
    ;WITH n AS (
        SELECT TOP (@batch) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
        FROM sys.all_objects a CROSS JOIN sys.all_objects b CROSS JOIN sys.all_objects c
    )
    INSERT INTO perf.CREDIT_USAGE (credit_entry_id, payment_id, amount_applied)
    SELECT
        ids.credit_entry_id,
        900000000 + @have + n.rn,
        0.01
    FROM n
    INNER JOIN #perf_ce_ids AS ids
        ON ids.rn = ((n.rn + @have - 1) % @ce_cnt) + 1;
    SET @have = (SELECT COUNT(*) FROM perf.CREDIT_USAGE);
END;

CREATE CLUSTERED INDEX IX_perf_CREDIT_USAGE_entry ON perf.CREDIT_USAGE (credit_entry_id);
CREATE CLUSTERED INDEX IX_perf_CREDIT_ENTRY_id ON perf.CREDIT_ENTRY (credit_entry_id);
CREATE NONCLUSTERED INDEX IX_perf_CREDIT_ENTRY_acct_exp
    ON perf.CREDIT_ENTRY (credit_account_id, expiry_date)
    INCLUDE (amount_issued, issue_date);

DECLARE @perf_usage_rows INT = (SELECT COUNT(*) FROM perf.CREDIT_USAGE);
DECLARE @perf_entry_rows INT = (SELECT COUNT(*) FROM perf.CREDIT_ENTRY);
PRINT CONCAT(N'perf.CREDIT_USAGE rows=', @perf_usage_rows);
PRINT CONCAT(N'perf.CREDIT_ENTRY rows=', @perf_entry_rows);
GO

IF OBJECT_ID(N'tempdb..#timing_perf') IS NOT NULL DROP TABLE #timing_perf;
CREATE TABLE #timing_perf (phase VARCHAR(12), metric VARCHAR(40), run_no INT, elapsed_ms INT);
GO

DECLARE @acct INT = (
    SELECT TOP 1 credit_account_id FROM perf.CREDIT_ENTRY GROUP BY credit_account_id ORDER BY COUNT(*) DESC
);
DECLARE @req_date DATE = '2026-11-24';
DECLARE @i INT = 1;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);

PRINT N'=== SYNTHETIC BEFORE: avail credit FIFO ===';
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT
        ce.credit_entry_id,
        ce.expiry_date,
        ce.amount_issued - ISNULL((
            SELECT SUM(cu.amount_applied) FROM perf.CREDIT_USAGE cu WHERE cu.credit_entry_id = ce.credit_entry_id
        ), 0) AS remaining
    FROM perf.CREDIT_ENTRY ce
    WHERE ce.credit_account_id = @acct
      AND ce.issue_date <= @req_date
      AND ce.expiry_date >= @req_date
    ORDER BY ce.expiry_date, ce.credit_entry_id;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_perf VALUES ('PERF_BEFORE', 'avail_credit_fifo', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

SET @i = 1;
PRINT N'=== SYNTHETIC BEFORE: Q3.5-shaped liability ===';
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT
        ce.credit_entry_id,
        ce.amount_issued - ISNULL(SUM(cu.amount_applied), 0) AS remaining
    FROM perf.CREDIT_ENTRY ce
    LEFT JOIN perf.CREDIT_USAGE cu ON cu.credit_entry_id = ce.credit_entry_id
    GROUP BY ce.credit_entry_id, ce.amount_issued, ce.expiry_date
    HAVING ce.amount_issued - ISNULL(SUM(cu.amount_applied), 0) > 0;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_perf VALUES ('PERF_BEFORE', 'q35_liability', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== SYNTHETIC BEFORE: STATISTICS IO Q3.5 ===';
DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
DBCC FREEPROCCACHE WITH NO_INFOMSGS;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT
    ce.credit_entry_id,
    ce.amount_issued - ISNULL(SUM(cu.amount_applied), 0) AS remaining
FROM perf.CREDIT_ENTRY ce
LEFT JOIN perf.CREDIT_USAGE cu ON cu.credit_entry_id = ce.credit_entry_id
GROUP BY ce.credit_entry_id, ce.amount_issued, ce.expiry_date
HAVING ce.amount_issued - ISNULL(SUM(cu.amount_applied), 0) > 0;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

CREATE VIEW perf.vw_CreditEntryUsage
WITH SCHEMABINDING
AS
SELECT
    cu.credit_entry_id,
    SUM(cu.amount_applied) AS total_applied,
    COUNT_BIG(*) AS usage_rows
FROM perf.CREDIT_USAGE AS cu
GROUP BY cu.credit_entry_id;
GO
CREATE UNIQUE CLUSTERED INDEX IX_perf_vw_CreditEntryUsage
    ON perf.vw_CreditEntryUsage (credit_entry_id);
GO

DECLARE @acct INT = (
    SELECT TOP 1 credit_account_id FROM perf.CREDIT_ENTRY GROUP BY credit_account_id ORDER BY COUNT(*) DESC
);
DECLARE @req_date DATE = '2026-11-24';
DECLARE @i INT = 1;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);

PRINT N'=== SYNTHETIC AFTER: avail credit FIFO NOEXPAND ===';
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT
        ce.credit_entry_id,
        ce.expiry_date,
        ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
    FROM perf.CREDIT_ENTRY ce
    LEFT JOIN perf.vw_CreditEntryUsage vu WITH (NOEXPAND)
        ON vu.credit_entry_id = ce.credit_entry_id
    WHERE ce.credit_account_id = @acct
      AND ce.issue_date <= @req_date
      AND ce.expiry_date >= @req_date
    ORDER BY ce.expiry_date, ce.credit_entry_id;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_perf VALUES ('PERF_AFTER', 'avail_credit_fifo', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

SET @i = 1;
PRINT N'=== SYNTHETIC AFTER: Q3.5-shaped liability NOEXPAND ===';
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT
        ce.credit_entry_id,
        ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
    FROM perf.CREDIT_ENTRY ce
    LEFT JOIN perf.vw_CreditEntryUsage vu WITH (NOEXPAND)
        ON vu.credit_entry_id = ce.credit_entry_id
    WHERE ce.amount_issued - ISNULL(vu.total_applied, 0) > 0;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_perf VALUES ('PERF_AFTER', 'q35_liability', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== SYNTHETIC AFTER: STATISTICS IO Q3.5 ===';
DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
DBCC FREEPROCCACHE WITH NO_INFOMSGS;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT
    ce.credit_entry_id,
    ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
FROM perf.CREDIT_ENTRY ce
LEFT JOIN perf.vw_CreditEntryUsage vu WITH (NOEXPAND)
    ON vu.credit_entry_id = ce.credit_entry_id
WHERE ce.amount_issued - ISNULL(vu.total_applied, 0) > 0;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

SELECT phase, metric,
       MIN(elapsed_ms) AS min_ms,
       MAX(elapsed_ms) AS max_ms,
       (
           SELECT AVG(1.0 * elapsed_ms)
           FROM (
               SELECT elapsed_ms,
                      ROW_NUMBER() OVER (ORDER BY elapsed_ms) AS rn,
                      COUNT(*) OVER () AS c
               FROM #timing_perf AS t2
               WHERE t2.phase = t.phase AND t2.metric = t.metric
           ) AS x
           WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
       ) AS median_ms
FROM #timing_perf AS t
GROUP BY phase, metric
ORDER BY metric, phase;
GO

PRINT N'=== Dropping schema perf ===';
DROP INDEX IX_perf_vw_CreditEntryUsage ON perf.vw_CreditEntryUsage;
DROP VIEW perf.vw_CreditEntryUsage;
DROP TABLE perf.CREDIT_USAGE;
DROP TABLE perf.CREDIT_ENTRY;
DROP SCHEMA perf;
PRINT N'04_perf_scale_only.sql: DONE.';
GO
