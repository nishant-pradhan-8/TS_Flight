/*
================================================================================
  Member B — 04_optimization.sql
  Objects:
    - dbo.vw_CreditEntryUsage (indexed view, SCHEMABINDING)
    - unique clustered index on vw_CreditEntryUsage(credit_entry_id)
    - IX_CREDIT_ENTRY_account_expiry on CREDIT_ENTRY
        (credit_account_id, expiry_date) INCLUDE (amount_issued, issue_date)
    - Rewrite of remaining-credit lookups in dbo.usp_CreateBooking to use
      vw_CreditEntryUsage WITH (NOEXPAND)

  Purpose:
    Pre-aggregate CREDIT_USAGE so remaining-credit lookups (booking FIFO and
    Student 3 Q3.5 liability) avoid scanning/grouping the usage table per entry.

  SET options required for DML on tables with indexed views:
    QUOTED_IDENTIFIER ON, ANSI_NULLS ON, ARITHABORT ON, ANSI_WARNINGS ON,
    ANSI_PADDING ON, CONCAT_NULL_YIELDS_NULL ON, NUMERIC_ROUNDABORT OFF.
    sqlcmd needs -I. Existing feature/test scripts already set these (Member A
    procedure/tests; B procedure/tests). Baseline load scripts (07a/07b) that
    insert CREDIT_USAGE without these session options would break — they are
    historical loaders, not re-run under normal ops. Verify with sqlcmd -I.

  Evidence: sql/evidence/B_cancellation_credit/
  Synthetic scale: schema perf (CREDIT_USAGE small ~143 rows → expected needed)

  How to explain in a presentation:
    1. Indexed view materialises SUM(amount_applied) per credit_entry_id.
    2. NOEXPAND forces the optimizer to use the materialised aggregate.
    3. Covering index on CREDIT_ENTRY supports account+expiry FIFO seeks.
    4. Write path pays for maintaining the indexed view on every CREDIT_USAGE DML.
    5. At ~143 usage rows, gains need a synthetic perf scale test to show clearly.
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO
SET NOCOUNT ON;
SET ARITHABORT ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

/* Ensure optimization objects absent for BEFORE measurements */
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_CREDIT_ENTRY_account_expiry'
      AND object_id = OBJECT_ID(N'dbo.CREDIT_ENTRY')
)
    DROP INDEX IX_CREDIT_ENTRY_account_expiry ON dbo.CREDIT_ENTRY;
GO

IF OBJECT_ID(N'dbo.vw_CreditEntryUsage', N'V') IS NOT NULL
BEGIN
    IF EXISTS (
        SELECT 1 FROM sys.indexes
        WHERE name = N'IX_vw_CreditEntryUsage'
          AND object_id = OBJECT_ID(N'dbo.vw_CreditEntryUsage')
    )
        DROP INDEX IX_vw_CreditEntryUsage ON dbo.vw_CreditEntryUsage;
    DROP VIEW dbo.vw_CreditEntryUsage;
END;
GO

IF OBJECT_ID(N'tempdb..#timing_b') IS NOT NULL DROP TABLE #timing_b;
CREATE TABLE #timing_b
(
    phase       VARCHAR(12)  NOT NULL,
    metric      VARCHAR(40)  NOT NULL,
    run_no      INT          NOT NULL,
    elapsed_ms  INT          NOT NULL
);
GO

DECLARE @cust_fifo INT =
(
    SELECT TOP 1 ca.customer_id
    FROM dbo.CREDIT_ACCOUNT AS ca
    INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_account_id = ca.credit_account_id
    GROUP BY ca.customer_id
    ORDER BY COUNT(*) DESC
);
DECLARE @as_of DATE = '2026-11-24';
DECLARE @req_date DATE = '2026-11-24';
DECLARE @i INT;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);
DECLARE @phase VARCHAR(12) = 'BEFORE';
DECLARE @credit_account_id INT =
(
    SELECT credit_account_id FROM dbo.CREDIT_ACCOUNT WHERE customer_id = @cust_fifo
);

PRINT CONCAT(N'=== BEFORE: available credit FIFO customer_id=', @cust_fifo, N' ===');
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT
        ce.credit_entry_id,
        ce.expiry_date,
        ce.amount_issued - ISNULL((
            SELECT SUM(cu.amount_applied)
            FROM dbo.CREDIT_USAGE AS cu
            WHERE cu.credit_entry_id = ce.credit_entry_id
        ), 0) AS remaining
    FROM dbo.CREDIT_ENTRY AS ce
    WHERE ce.credit_account_id = @credit_account_id
      AND ce.issue_date <= @req_date
      AND ce.expiry_date >= @req_date
    ORDER BY ce.expiry_date, ce.credit_entry_id;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_b VALUES (@phase, 'avail_credit_fifo', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== BEFORE: Q3.5 liability/expiry (entry_remaining shape) ===';
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    ;WITH entry_remaining AS (
        SELECT
            ce.credit_entry_id,
            ce.credit_account_id,
            ce.amount_issued,
            ce.expiry_date,
            ce.amount_issued - ISNULL(SUM(cu.amount_applied), 0) AS remaining
        FROM dbo.CREDIT_ENTRY AS ce
        LEFT JOIN dbo.CREDIT_USAGE AS cu
            ON cu.credit_entry_id = ce.credit_entry_id
        GROUP BY
            ce.credit_entry_id,
            ce.credit_account_id,
            ce.amount_issued,
            ce.expiry_date
    )
    SELECT
        CASE
            WHEN er.expiry_date < @as_of THEN N'Expired unused'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 30 THEN N'Expires within 30 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 90 THEN N'Expires in 31-90 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 180 THEN N'Expires in 91-180 days'
            ELSE N'Expires in over 180 days'
        END AS expiry_bucket,
        COUNT(*) AS entry_count,
        CAST(SUM(er.remaining) AS DECIMAL(14, 2)) AS remaining_amount
    FROM entry_remaining AS er
    WHERE er.remaining > 0
    GROUP BY
        CASE
            WHEN er.expiry_date < @as_of THEN N'Expired unused'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 30 THEN N'Expires within 30 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 90 THEN N'Expires in 31-90 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 180 THEN N'Expires in 91-180 days'
            ELSE N'Expires in over 180 days'
        END;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_b VALUES (@phase, 'q35_liability', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== BEFORE: STATISTICS IO avail_credit_fifo ===';
DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
DBCC FREEPROCCACHE WITH NO_INFOMSGS;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT
    ce.credit_entry_id,
    ce.expiry_date,
    ce.amount_issued - ISNULL((
        SELECT SUM(cu.amount_applied)
        FROM dbo.CREDIT_USAGE AS cu
        WHERE cu.credit_entry_id = ce.credit_entry_id
    ), 0) AS remaining
FROM dbo.CREDIT_ENTRY AS ce
WHERE ce.credit_account_id = @credit_account_id
  AND ce.issue_date <= @req_date
  AND ce.expiry_date >= @req_date
ORDER BY ce.expiry_date, ce.credit_entry_id;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

/* Write overhead BEFORE: 5000 CREDIT_USAGE insert + rollback */
PRINT N'=== BEFORE: write overhead 5000 CREDIT_USAGE insert/rollback ===';
BEGIN TRANSACTION;
DECLARE @pay_base INT;
DECLARE @ce_base INT = (SELECT TOP 1 credit_entry_id FROM dbo.CREDIT_ENTRY ORDER BY credit_entry_id);
DECLARE @bid_w INT = (SELECT TOP 1 booking_id FROM dbo.BOOKING ORDER BY booking_id);
;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT @bid_w, 'CARD', 1.00, '2026-11-24 12:00:00 +08:00', 'BOOKING'
FROM n;
/* Cannot insert CREDIT_USAGE for CARD once trigger exists — measure raw table
   maintenance without going through CREDIT_ACCOUNT method: use a temp approach.
   BEFORE view: insert into a scratch copy pattern is used in AFTER/PERF.
   Here measure INSERT into CREDIT_USAGE against a dedicated payment set with
   CREDIT_ACCOUNT, using tiny amounts on a high-headroom entry — rolled back. */
ROLLBACK TRANSACTION;

/* Simpler write probe: time 5000 inserts into #scratch mimicking aggregation cost,
   plus real CREDIT_USAGE DML when possible. Real path: */
BEGIN TRANSACTION;
DECLARE @ca_w INT;
DECLARE @ce_w INT;
DECLARE @cust_w INT;
INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
VALUES ('B Perf Write Before', 'b.perf.before@test.example', '2026-11-24 12:00:00 +08:00');
SET @cust_w = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date) VALUES (@cust_w, '2026-11-24');
SET @ca_w = SCOPE_IDENTITY();
/* Need a cancellation+entry — use a cancelled ticket clone path via dummy cancel row:
   Create booking/ticket/cancel/entry for write test. */
DECLARE @mda_w INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
DECLARE @sf_w INT = (
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.airline_id = @mda_w AND sf.departure_dt >= '2027-01-01 00:00:00 +08:00'
    ORDER BY sf.departure_dt
);
DECLARE @dep_w DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf_w);
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('BPFBEF001', @cust_w, @mda_w, 'OW', '2026-11-24 12:00:00 +08:00');
DECLARE @b_w INT = SCOPE_IDENTITY();
INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
VALUES ('Perf', 'Before01', '1990-01-01', 'BPFBEF001A');
DECLARE @p_w INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET
    (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
     status_code, original_departure_dt, fare_paid)
VALUES (@b_w, @p_w, 1, @sf_w, 'E', 'ADT', 'CANCELLED', @dep_w, 500000.00);
DECLARE @t_w INT = SCOPE_IDENTITY();
INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
VALUES (@t_w, '2026-11-01 12:00:00 +08:00', 500000.00, 0);
DECLARE @can_w INT = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ENTRY (credit_account_id, cancellation_id, amount_issued, issue_date)
VALUES (@ca_w, @can_w, 500000.00, '2026-11-01');
SET @ce_w = SCOPE_IDENTITY();

;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT @b_w, 'CREDIT_ACCOUNT', 0.01, '2026-11-24 12:00:00 +08:00', 'BOOKING'
FROM n;

DECLARE @pay_min INT = (SELECT MIN(payment_id) FROM dbo.PAYMENT WHERE booking_id = @b_w AND payment_method_code = 'CREDIT_ACCOUNT');

SET @t0 = SYSUTCDATETIME();
;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.CREDIT_USAGE (credit_entry_id, payment_id, amount_applied)
SELECT @ce_w, @pay_min + rn - 1, 0.01
FROM n;
SET @t1 = SYSUTCDATETIME();
DECLARE @write_ms_before INT = DATEDIFF(MILLISECOND, @t0, @t1);
ROLLBACK TRANSACTION;
INSERT INTO #timing_b VALUES (@phase, 'write_5k_usage', 1, @write_ms_before);

SELECT phase, metric,
       MIN(elapsed_ms) AS min_ms,
       MAX(elapsed_ms) AS max_ms,
       (
           SELECT AVG(1.0 * elapsed_ms)
           FROM (
               SELECT elapsed_ms,
                      ROW_NUMBER() OVER (ORDER BY elapsed_ms) AS rn,
                      COUNT(*) OVER () AS c
               FROM #timing_b AS t2
               WHERE t2.phase = t.phase AND t2.metric = t.metric
           ) AS x
           WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
       ) AS median_ms
FROM #timing_b AS t
WHERE phase = 'BEFORE'
GROUP BY phase, metric
ORDER BY metric;
GO

/*==============================================================================
  Create indexed view + covering index
==============================================================================*/
CREATE VIEW dbo.vw_CreditEntryUsage
WITH SCHEMABINDING
AS
SELECT
    cu.credit_entry_id,
    SUM(cu.amount_applied) AS total_applied,
    COUNT_BIG(*) AS usage_rows
FROM dbo.CREDIT_USAGE AS cu
GROUP BY cu.credit_entry_id;
GO

CREATE UNIQUE CLUSTERED INDEX IX_vw_CreditEntryUsage
    ON dbo.vw_CreditEntryUsage (credit_entry_id);
GO

PRINT N'04_optimization.sql: created dbo.vw_CreditEntryUsage + IX_vw_CreditEntryUsage.';
GO

CREATE NONCLUSTERED INDEX IX_CREDIT_ENTRY_account_expiry
    ON dbo.CREDIT_ENTRY (credit_account_id, expiry_date)
    INCLUDE (amount_issued, issue_date);
GO

PRINT N'04_optimization.sql: created IX_CREDIT_ENTRY_account_expiry.';
GO

/* Object sizes */
SELECT
    OBJECT_NAME(s.object_id) AS object_name,
    i.name AS index_name,
    SUM(s.used_page_count) * 8 AS used_kb,
    SUM(s.row_count) AS row_count
FROM sys.dm_db_partition_stats AS s
INNER JOIN sys.indexes AS i
    ON i.object_id = s.object_id AND i.index_id = s.index_id
WHERE i.name IN (N'IX_vw_CreditEntryUsage', N'IX_CREDIT_ENTRY_account_expiry')
GROUP BY s.object_id, i.name;
GO

/*==============================================================================
  Rewrite remaining-credit lookups inside usp_CreateBooking (NOEXPAND)
==============================================================================*/
DECLARE @def NVARCHAR(MAX) = OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_CreateBooking'));
IF @def IS NULL
BEGIN
    PRINT N'04_optimization.sql: usp_CreateBooking not present — SKIP rewrite (Member A not deployed).';
END
ELSE IF @def LIKE N'%vw_CreditEntryUsage%'
BEGIN
    PRINT N'04_optimization.sql: usp_CreateBooking already uses vw_CreditEntryUsage.';
END
ELSE
BEGIN
    SET @def = REPLACE(@def, N'CREATE PROCEDURE', N'CREATE OR ALTER PROCEDURE');
    SET @def = REPLACE(@def, N'CREATE  PROCEDURE', N'CREATE OR ALTER PROCEDURE');
    SET @def = REPLACE(@def, N'CREATE   PROCEDURE', N'CREATE OR ALTER PROCEDURE');

    DECLARE @old1 NVARCHAR(MAX) = N'ce.amount_issued - ISNULL((
                        SELECT SUM(cu.amount_applied)
                        FROM dbo.CREDIT_USAGE AS cu
                        WHERE cu.credit_entry_id = ce.credit_entry_id
                    ), 0) AS remaining
                FROM dbo.CREDIT_ENTRY AS ce WITH (UPDLOCK, HOLDLOCK)
                WHERE ce.credit_account_id = @credit_account_id';

    DECLARE @new1 NVARCHAR(MAX) = N'ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
                FROM dbo.CREDIT_ENTRY AS ce WITH (UPDLOCK, HOLDLOCK)
                LEFT JOIN dbo.vw_CreditEntryUsage AS vu WITH (NOEXPAND)
                    ON vu.credit_entry_id = ce.credit_entry_id
                WHERE ce.credit_account_id = @credit_account_id';

    IF CHARINDEX(@old1, @def) = 0
    BEGIN
        /* Fallback: compact whitespace-insensitive-ish single-line variant */
        SET @old1 = N'ce.amount_issued - ISNULL((
                        SELECT SUM(cu.amount_applied)
                        FROM dbo.CREDIT_USAGE AS cu
                        WHERE cu.credit_entry_id = ce.credit_entry_id
                    ), 0) AS remaining
                FROM dbo.CREDIT_ENTRY AS ce WITH (UPDLOCK, HOLDLOCK)';
        SET @new1 = N'ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
                FROM dbo.CREDIT_ENTRY AS ce WITH (UPDLOCK, HOLDLOCK)
                LEFT JOIN dbo.vw_CreditEntryUsage AS vu WITH (NOEXPAND)
                    ON vu.credit_entry_id = ce.credit_entry_id';
    END;

    IF CHARINDEX(@old1, @def) > 0
        SET @def = REPLACE(@def, @old1, @new1);

    DECLARE @old2 NVARCHAR(MAX) = N'AND ce.amount_issued > ISNULL((
                      SELECT SUM(cu.amount_applied)
                      FROM dbo.CREDIT_USAGE AS cu
                      WHERE cu.credit_entry_id = ce.credit_entry_id
                  ), 0)';

    DECLARE @new2 NVARCHAR(MAX) = N'AND ce.amount_issued > ISNULL((
                      SELECT vu2.total_applied
                      FROM dbo.vw_CreditEntryUsage AS vu2 WITH (NOEXPAND)
                      WHERE vu2.credit_entry_id = ce.credit_entry_id
                  ), 0)';

    IF CHARINDEX(@old2, @def) > 0
        SET @def = REPLACE(@def, @old2, @new2);

    IF @def LIKE N'%vw_CreditEntryUsage%'
    BEGIN
        EXEC sys.sp_executesql @def;
        PRINT N'04_optimization.sql: rewrote usp_CreateBooking remaining-credit lookups to use vw_CreditEntryUsage WITH (NOEXPAND).';
    END
    ELSE
        PRINT N'04_optimization.sql: WARNING — could not locate credit SUM patterns to rewrite; apply manually.';
END;
GO

/*==============================================================================
  AFTER measurements (baseline volume)
==============================================================================*/
DECLARE @cust_fifo INT =
(
    SELECT TOP 1 ca.customer_id
    FROM dbo.CREDIT_ACCOUNT AS ca
    INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_account_id = ca.credit_account_id
    GROUP BY ca.customer_id
    ORDER BY COUNT(*) DESC
);
DECLARE @as_of DATE = '2026-11-24';
DECLARE @req_date DATE = '2026-11-24';
DECLARE @credit_account_id INT =
(
    SELECT credit_account_id FROM dbo.CREDIT_ACCOUNT WHERE customer_id = @cust_fifo
);
DECLARE @i INT;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);
DECLARE @phase VARCHAR(12) = 'AFTER';

PRINT CONCAT(N'=== AFTER: available credit FIFO (NOEXPAND) customer_id=', @cust_fifo, N' ===');
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT
        ce.credit_entry_id,
        ce.expiry_date,
        ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
    FROM dbo.CREDIT_ENTRY AS ce
    LEFT JOIN dbo.vw_CreditEntryUsage AS vu WITH (NOEXPAND)
        ON vu.credit_entry_id = ce.credit_entry_id
    WHERE ce.credit_account_id = @credit_account_id
      AND ce.issue_date <= @req_date
      AND ce.expiry_date >= @req_date
    ORDER BY ce.expiry_date, ce.credit_entry_id;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_b VALUES (@phase, 'avail_credit_fifo', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== AFTER: Q3.5 liability/expiry using indexed view ===';
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    ;WITH entry_remaining AS (
        SELECT
            ce.credit_entry_id,
            ce.credit_account_id,
            ce.amount_issued,
            ce.expiry_date,
            ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
        FROM dbo.CREDIT_ENTRY AS ce
        LEFT JOIN dbo.vw_CreditEntryUsage AS vu WITH (NOEXPAND)
            ON vu.credit_entry_id = ce.credit_entry_id
    )
    SELECT
        CASE
            WHEN er.expiry_date < @as_of THEN N'Expired unused'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 30 THEN N'Expires within 30 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 90 THEN N'Expires in 31-90 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 180 THEN N'Expires in 91-180 days'
            ELSE N'Expires in over 180 days'
        END AS expiry_bucket,
        COUNT(*) AS entry_count,
        CAST(SUM(er.remaining) AS DECIMAL(14, 2)) AS remaining_amount
    FROM entry_remaining AS er
    WHERE er.remaining > 0
    GROUP BY
        CASE
            WHEN er.expiry_date < @as_of THEN N'Expired unused'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 30 THEN N'Expires within 30 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 90 THEN N'Expires in 31-90 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 180 THEN N'Expires in 91-180 days'
            ELSE N'Expires in over 180 days'
        END;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_b VALUES (@phase, 'q35_liability', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== AFTER: STATISTICS IO avail_credit_fifo ===';
DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
DBCC FREEPROCCACHE WITH NO_INFOMSGS;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT
    ce.credit_entry_id,
    ce.expiry_date,
    ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
FROM dbo.CREDIT_ENTRY AS ce
LEFT JOIN dbo.vw_CreditEntryUsage AS vu WITH (NOEXPAND)
    ON vu.credit_entry_id = ce.credit_entry_id
WHERE ce.credit_account_id = @credit_account_id
  AND ce.issue_date <= @req_date
  AND ce.expiry_date >= @req_date
ORDER BY ce.expiry_date, ce.credit_entry_id;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

PRINT N'=== AFTER: write overhead 5000 CREDIT_USAGE insert/rollback ===';
BEGIN TRANSACTION;
DECLARE @cust_w2 INT;
INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
VALUES ('B Perf Write After', 'b.perf.after@test.example', '2026-11-24 12:00:00 +08:00');
SET @cust_w2 = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date) VALUES (@cust_w2, '2026-11-24');
DECLARE @ca_w2 INT = SCOPE_IDENTITY();
DECLARE @mda_w2 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
DECLARE @sf_w2 INT = (
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.airline_id = @mda_w2 AND sf.departure_dt >= '2027-01-01 00:00:00 +08:00'
    ORDER BY sf.departure_dt
);
DECLARE @dep_w2 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf_w2);
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('BPFAFT001', @cust_w2, @mda_w2, 'OW', '2026-11-24 12:00:00 +08:00');
DECLARE @b_w2 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
VALUES ('Perf', 'After001', '1990-01-01', 'BPFAFT001A');
DECLARE @p_w2 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET
    (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
     status_code, original_departure_dt, fare_paid)
VALUES (@b_w2, @p_w2, 1, @sf_w2, 'E', 'ADT', 'CANCELLED', @dep_w2, 500000.00);
DECLARE @t_w2 INT = SCOPE_IDENTITY();
INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
VALUES (@t_w2, '2026-11-01 12:00:00 +08:00', 500000.00, 0);
DECLARE @can_w2 INT = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ENTRY (credit_account_id, cancellation_id, amount_issued, issue_date)
VALUES (@ca_w2, @can_w2, 500000.00, '2026-11-01');
DECLARE @ce_w2 INT = SCOPE_IDENTITY();
;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT @b_w2, 'CREDIT_ACCOUNT', 0.01, '2026-11-24 12:00:00 +08:00', 'BOOKING'
FROM n;
DECLARE @pay_min2 INT = (SELECT MIN(payment_id) FROM dbo.PAYMENT WHERE booking_id = @b_w2 AND payment_method_code = 'CREDIT_ACCOUNT');
SET @t0 = SYSUTCDATETIME();
;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.CREDIT_USAGE (credit_entry_id, payment_id, amount_applied)
SELECT @ce_w2, @pay_min2 + rn - 1, 0.01
FROM n;
SET @t1 = SYSUTCDATETIME();
DECLARE @write_ms_after INT = DATEDIFF(MILLISECOND, @t0, @t1);
ROLLBACK TRANSACTION;
INSERT INTO #timing_b VALUES (@phase, 'write_5k_usage', 1, @write_ms_after);

SELECT phase, metric,
       MIN(elapsed_ms) AS min_ms,
       MAX(elapsed_ms) AS max_ms,
       (
           SELECT AVG(1.0 * elapsed_ms)
           FROM (
               SELECT elapsed_ms,
                      ROW_NUMBER() OVER (ORDER BY elapsed_ms) AS rn,
                      COUNT(*) OVER () AS c
               FROM #timing_b AS t2
               WHERE t2.phase = t.phase AND t2.metric = t.metric
           ) AS x
           WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
       ) AS median_ms
FROM #timing_b AS t
WHERE phase = 'AFTER'
GROUP BY phase, metric
ORDER BY metric;
GO

/*==============================================================================
  SYNTHETIC SCALE TEST — schema perf (CREDIT_USAGE is small ~143 in dbo)
==============================================================================*/
PRINT N'=== SYNTHETIC SCALE (schema perf): build ===';
IF EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'perf')
BEGIN
    DECLARE @drop NVARCHAR(MAX) = N'';
    SELECT @drop = @drop + N'DROP TABLE perf.' + QUOTENAME(t.name) + N';'
    FROM sys.tables t
    WHERE t.schema_id = SCHEMA_ID(N'perf');
    IF LEN(@drop) > 0 EXEC sys.sp_executesql @drop;
    DROP SCHEMA perf;
END;
GO
CREATE SCHEMA perf;
GO

/* Heaped copies without indexed view first */
SELECT credit_entry_id, credit_account_id, amount_issued, issue_date, expiry_date
INTO perf.CREDIT_ENTRY
FROM dbo.CREDIT_ENTRY;

SELECT credit_entry_id, payment_id, amount_applied
INTO perf.CREDIT_USAGE
FROM dbo.CREDIT_USAGE;

/* Grow CREDIT_USAGE deterministically to ~1,000,000 rows using real entry ids */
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

/* BEFORE-scale: aggregate without indexed view */
IF OBJECT_ID(N'tempdb..#timing_perf') IS NOT NULL DROP TABLE #timing_perf;
CREATE TABLE #timing_perf (phase VARCHAR(12), metric VARCHAR(40), run_no INT, elapsed_ms INT);
GO

DECLARE @acct INT = (
    SELECT TOP 1 credit_account_id FROM perf.CREDIT_ENTRY GROUP BY credit_account_id ORDER BY COUNT(*) DESC
);
DECLARE @req_date DATE = '2026-11-24';
DECLARE @as_of DATE = '2026-11-24';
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
GO

/* Create indexed view over perf tables */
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

/* Drop synthetic schema */
PRINT N'=== Dropping schema perf ===';
DROP INDEX IX_perf_vw_CreditEntryUsage ON perf.vw_CreditEntryUsage;
DROP VIEW perf.vw_CreditEntryUsage;
DROP TABLE perf.CREDIT_USAGE;
DROP TABLE perf.CREDIT_ENTRY;
DROP SCHEMA perf;
PRINT N'04_optimization.sql: dropped schema perf.';
GO

PRINT N'04_optimization.sql: DONE.';
GO
