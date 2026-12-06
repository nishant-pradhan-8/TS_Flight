/*
  Focused write-overhead measure for Member C reporting indexes on dbo.TICKET.

  Why the old probe was invalid:
    SET fare_paid = fare_paid is a no-op. Rowstore NCI maintenance is skipped when
    key/INCLUDE values do not change, so ROW looked like ~0% vs BASE while NCCI
    still paid columnstore delete-buffer cost. That understated ROW write cost.

  Protocol (this script):
    UPDATE: one statement changes scheduled_flight_id, status_code, meal_id for
            5,000 tickets to values that DIFFER from current (assert verified=5000).
            trg_TICKET_guard is DISABLED only around the timed UPDATE (bulk SF
            moves would fail seat-capacity); re-ENABLED every run. ROLLBACK each run.
    INSERT: 5,000 CANCELLED tickets (Member A write-probe shape) + ROLLBACK.
    Per phase / probe: 1 discard + median of 5. Same warm cache (no DROPCLEANBUFFERS).
    Report: elapsed_ms, cpu_ms, logical_reads; plus leaf_* deltas on the reporting
            index from sys.dm_db_index_operational_stats when present.

  Phases: BASE → NCCI → ROW (leaves IX_TICKET_reporting_row on dbo).
  dbo row data is not permanently changed (ROLLBACK only).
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
SET XACT_ABORT ON;
GO

IF OBJECT_ID(N'tempdb..#w') IS NOT NULL DROP TABLE #w;
CREATE TABLE #w
(
    phase          VARCHAR(16)  NOT NULL,
    probe          VARCHAR(16)  NOT NULL, /* UPDATE | INSERT */
    run_no         INT          NOT NULL, /* 0 = discard */
    elapsed_ms     INT          NOT NULL,
    cpu_ms         INT          NOT NULL,
    logical_reads  BIGINT       NOT NULL,
    rows_changed   INT          NOT NULL,
    leaf_updates   BIGINT       NULL,
    leaf_inserts   BIGINT       NULL,
    leaf_deletes   BIGINT       NULL
);

IF OBJECT_ID(N'tempdb..#map') IS NOT NULL DROP TABLE #map;
IF OBJECT_ID(N'tempdb..#cand') IS NOT NULL DROP TABLE #cand;
IF OBJECT_ID(N'tempdb..#alt') IS NOT NULL DROP TABLE #alt;
IF OBJECT_ID(N'tempdb..#map0') IS NOT NULL DROP TABLE #map0;
IF OBJECT_ID(N'tempdb..#map1') IS NOT NULL DROP TABLE #map1;
IF OBJECT_ID(N'tempdb..#sf_meal') IS NOT NULL DROP TABLE #sf_meal;
IF OBJECT_ID(N'tempdb..#sf_meal_raw') IS NOT NULL DROP TABLE #sf_meal_raw;

PRINT N'=== Build 5,000-ticket reschedule-shaped UPDATE map ===';

SELECT TOP (12000)
    t.ticket_id,
    t.passenger_id,
    t.scheduled_flight_id AS old_sf,
    t.status_code AS old_status,
    t.meal_id AS old_meal,
    f.airline_id
INTO #cand
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
WHERE t.status_code IN ('CONFIRMED', 'RESCHEDULED')
ORDER BY t.ticket_id;

SELECT f.airline_id,
       MIN(sf.scheduled_flight_id) AS sf_a,
       MAX(sf.scheduled_flight_id) AS sf_b
INTO #alt
FROM dbo.SCHEDULED_FLIGHT AS sf
INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
GROUP BY f.airline_id;

SELECT
    c.ticket_id,
    c.passenger_id,
    c.old_sf,
    c.old_status,
    c.old_meal,
    CASE WHEN c.old_sf <> a.sf_a THEN a.sf_a ELSE a.sf_b END AS new_sf,
    CASE
        WHEN c.old_status = 'CONFIRMED' THEN CAST('RESCHEDULED' AS VARCHAR(12))
        ELSE CAST('CONFIRMED' AS VARCHAR(12))
    END AS new_status
INTO #map0
FROM #cand AS c
INNER JOIN #alt AS a ON a.airline_id = c.airline_id
WHERE a.sf_a <> a.sf_b OR c.old_sf <> a.sf_a;

;WITH blocked AS (
    SELECT m.ticket_id
    FROM #map0 AS m
    INNER JOIN dbo.TICKET AS x
        ON x.passenger_id = m.passenger_id
       AND x.scheduled_flight_id = m.new_sf
       AND x.status_code <> 'CANCELLED'
       AND x.ticket_id <> m.ticket_id
    WHERE NOT EXISTS (
        SELECT 1
        FROM #map0 AS m2
        WHERE m2.ticket_id = x.ticket_id
          AND m2.old_sf = m.new_sf
          AND m2.new_sf <> m.new_sf
    )
),
dup_target AS (
    SELECT ticket_id
    FROM (
        SELECT ticket_id,
               ROW_NUMBER() OVER (PARTITION BY passenger_id, new_sf ORDER BY ticket_id) AS rn
        FROM #map0
    ) AS d
    WHERE rn > 1
)
SELECT m.*
INTO #map1
FROM #map0 AS m
WHERE NOT EXISTS (SELECT 1 FROM blocked AS b WHERE b.ticket_id = m.ticket_id)
  AND NOT EXISTS (SELECT 1 FROM dup_target AS d WHERE d.ticket_id = m.ticket_id);

/* First differing meal offered on each scheduled flight */
SELECT sf.scheduled_flight_id, fm.meal_id,
       ROW_NUMBER() OVER (PARTITION BY sf.scheduled_flight_id ORDER BY fm.meal_id) AS rn
INTO #sf_meal_raw
FROM dbo.SCHEDULED_FLIGHT AS sf
INNER JOIN dbo.FLIGHT_MEAL AS fm ON fm.flight_id = sf.flight_id;

SELECT scheduled_flight_id, meal_id
INTO #sf_meal
FROM #sf_meal_raw
WHERE rn = 1;

SELECT TOP (5000)
    m.ticket_id,
    m.passenger_id,
    m.old_sf,
    m.new_sf,
    m.old_status,
    m.new_status,
    m.old_meal,
    CAST(NULL AS INT) AS new_meal
INTO #map
FROM #map1 AS m
ORDER BY m.ticket_id;

UPDATE m
SET new_meal = COALESCE(
    (SELECT TOP (1) sm.meal_id
     FROM #sf_meal_raw AS sm
     WHERE sm.scheduled_flight_id = m.new_sf
       AND (m.old_meal IS NULL OR sm.meal_id <> m.old_meal)
     ORDER BY sm.rn),
    CASE WHEN m.old_meal IS NOT NULL THEN NULL ELSE m.old_meal END
)
FROM #map AS m;

DELETE FROM #map WHERE ISNULL(new_meal, -1) = ISNULL(old_meal, -1);

DECLARE @map_n INT = (SELECT COUNT(*) FROM #map);
IF @map_n < 5000
BEGIN
    DECLARE @msg NVARCHAR(200) = CONCAT(N'UPDATE map too small: ', @map_n, N' (need 5000)');
    THROW 50001, @msg, 1;
END;

;WITH r AS (
    SELECT ticket_id, ROW_NUMBER() OVER (ORDER BY ticket_id) AS rn FROM #map
)
DELETE FROM #map WHERE ticket_id IN (SELECT ticket_id FROM r WHERE rn > 5000);

DECLARE @map_final INT = (SELECT COUNT(*) FROM #map);
DECLARE @all_differ INT = (
    SELECT COUNT(*)
    FROM #map
    WHERE new_sf <> old_sf
      AND new_status <> old_status
      AND ISNULL(new_meal, -1) <> ISNULL(old_meal, -1)
);
PRINT CONCAT(N'update map rows=', @map_final, N' all_three_cols_differ=', @all_differ);
IF @all_differ <> 5000
    THROW 50002, N'UPDATE map must have 5000 rows with all three columns differing', 1;

DROP TABLE #cand;
DROP TABLE #alt;
DROP TABLE #map0;
DROP TABLE #map1;
DROP TABLE #sf_meal;
DROP TABLE #sf_meal_raw;
GO

/*--------------------------------------------------------------------------
  Helpers: reporting-index leaf counters + session CPU/reads
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#reporting_index_id') IS NOT NULL DROP TABLE #reporting_index_id;
CREATE TABLE #reporting_index_id (index_id INT NULL, index_name SYSNAME NULL);

IF OBJECT_ID(N'tempdb..#refresh_reporting_idx') IS NOT NULL DROP PROCEDURE #refresh_reporting_idx;
GO
CREATE PROCEDURE #refresh_reporting_idx
AS
BEGIN
    SET NOCOUNT ON;
    DELETE FROM #reporting_index_id;
    INSERT INTO #reporting_index_id (index_id, index_name)
    SELECT TOP (1) i.index_id, i.name
    FROM sys.indexes AS i
    WHERE i.object_id = OBJECT_ID(N'dbo.TICKET')
      AND i.name IN (N'IX_TICKET_reporting_row', N'NCCI_TICKET_reporting')
    ORDER BY CASE i.name WHEN N'IX_TICKET_reporting_row' THEN 1 ELSE 2 END;
END;
GO

IF OBJECT_ID(N'tempdb..#read_leaf') IS NOT NULL DROP PROCEDURE #read_leaf;
GO
CREATE PROCEDURE #read_leaf
    @leaf_updates BIGINT OUTPUT,
    @leaf_inserts BIGINT OUTPUT,
    @leaf_deletes BIGINT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @idx INT = (SELECT index_id FROM #reporting_index_id);
    IF @idx IS NULL
    BEGIN
        SET @leaf_updates = NULL;
        SET @leaf_inserts = NULL;
        SET @leaf_deletes = NULL;
        RETURN;
    END;
    SELECT
        @leaf_updates = ios.leaf_update_count,
        @leaf_inserts = ios.leaf_insert_count,
        @leaf_deletes = ios.leaf_delete_count
    FROM sys.dm_db_index_operational_stats(DB_ID(), OBJECT_ID(N'dbo.TICKET'), @idx, NULL) AS ios;
END;
GO

/* Nested cores so dm_exec_sessions cpu_time / logical_reads update on return */
IF OBJECT_ID(N'tempdb..#update_core') IS NOT NULL DROP PROCEDURE #update_core;
GO
CREATE PROCEDURE #update_core
    @elapsed_ms INT OUTPUT,
    @verified   INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @t0 DATETIME2(3);
    DECLARE @t1 DATETIME2(3);

    DISABLE TRIGGER dbo.trg_TICKET_guard ON dbo.TICKET;
    BEGIN TRANSACTION;
    SET @t0 = SYSUTCDATETIME();

    UPDATE t
    SET scheduled_flight_id = m.new_sf,
        status_code = m.new_status,
        meal_id = m.new_meal
    FROM dbo.TICKET AS t
    INNER JOIN #map AS m ON m.ticket_id = t.ticket_id;

    SET @t1 = SYSUTCDATETIME();
    SET @elapsed_ms = DATEDIFF(MILLISECOND, @t0, @t1);

    SELECT @verified = COUNT(*)
    FROM dbo.TICKET AS t
    INNER JOIN #map AS m ON m.ticket_id = t.ticket_id
    WHERE t.scheduled_flight_id = m.new_sf
      AND t.status_code = m.new_status
      AND ISNULL(t.meal_id, -1) = ISNULL(m.new_meal, -1);

    IF @verified <> 5000
    BEGIN
        ROLLBACK TRANSACTION;
        ENABLE TRIGGER dbo.trg_TICKET_guard ON dbo.TICKET;
        DECLARE @em NVARCHAR(200) = CONCAT(N'UPDATE verified rows=', @verified, N' expected 5000');
        THROW 50003, @em, 1;
    END;

    ROLLBACK TRANSACTION;
    ENABLE TRIGGER dbo.trg_TICKET_guard ON dbo.TICKET;
END;
GO

IF OBJECT_ID(N'tempdb..#insert_core') IS NOT NULL DROP PROCEDURE #insert_core;
GO
CREATE PROCEDURE #insert_core
    @bid        INT,
    @sf         INT,
    @pass_prefix VARCHAR(4),
    @elapsed_ms INT OUTPUT,
    @n          INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @t0 DATETIME2(3);
    DECLARE @t1 DATETIME2(3);

    SET @t0 = SYSUTCDATETIME();
    INSERT INTO dbo.TICKET
    (
        booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
        age_category_code, infant_seating, lap_adult_ticket_id, status_code,
        original_departure_dt, fare_paid, meal_id, wheelchair_requested,
        um_service_booked, um_fee_charged, extra_baggage_kg, extra_baggage_charge
    )
    SELECT
        @bid,
        p.passenger_id,
        1,
        @sf,
        'E',
        'ADT',
        NULL,
        NULL,
        'CANCELLED',
        '2027-06-01 10:00:00 +08:00',
        100.00,
        NULL,
        0,
        0,
        0,
        0,
        0
    FROM dbo.PASSENGER AS p
    WHERE p.passport_number LIKE CONCAT(@pass_prefix, '%')
      AND LEN(p.passport_number) = 10
      AND p.first_name = 'WP';
    SET @n = @@ROWCOUNT;
    SET @t1 = SYSUTCDATETIME();
    SET @elapsed_ms = DATEDIFF(MILLISECOND, @t0, @t1);
END;
GO

IF OBJECT_ID(N'tempdb..#run_update_probe') IS NOT NULL DROP PROCEDURE #run_update_probe;
GO
CREATE PROCEDURE #run_update_probe
    @phase  VARCHAR(16),
    @run_no INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @cpu0 BIGINT, @reads0 BIGINT, @cpu1 BIGINT, @reads1 BIGINT;
    DECLARE @lu0 BIGINT, @li0 BIGINT, @ld0 BIGINT;
    DECLARE @lu1 BIGINT, @li1 BIGINT, @ld1 BIGINT;
    DECLARE @verified INT;
    DECLARE @elapsed INT;

    EXEC #refresh_reporting_idx;
    EXEC #read_leaf @lu0 OUTPUT, @li0 OUTPUT, @ld0 OUTPUT;

    /* dm_exec_requests updates within the batch; sessions often stays 0 until batch end */
    SELECT @cpu0 = cpu_time, @reads0 = logical_reads
    FROM sys.dm_exec_requests
    WHERE session_id = @@SPID;

    EXEC #update_core @elapsed OUTPUT, @verified OUTPUT;

    SELECT @cpu1 = cpu_time, @reads1 = logical_reads
    FROM sys.dm_exec_requests
    WHERE session_id = @@SPID;

    EXEC #read_leaf @lu1 OUTPUT, @li1 OUTPUT, @ld1 OUTPUT;

    INSERT INTO #w
    (
        phase, probe, run_no, elapsed_ms, cpu_ms, logical_reads, rows_changed,
        leaf_updates, leaf_inserts, leaf_deletes
    )
    VALUES
    (
        @phase, 'UPDATE', @run_no,
        @elapsed,
        CAST(@cpu1 - @cpu0 AS INT),
        @reads1 - @reads0,
        @verified,
        CASE WHEN @lu0 IS NULL THEN NULL ELSE @lu1 - @lu0 END,
        CASE WHEN @li0 IS NULL THEN NULL ELSE @li1 - @li0 END,
        CASE WHEN @ld0 IS NULL THEN NULL ELSE @ld1 - @ld0 END
    );
END;
GO

IF OBJECT_ID(N'tempdb..#run_insert_probe') IS NOT NULL DROP PROCEDURE #run_insert_probe;
GO
CREATE PROCEDURE #run_insert_probe
    @phase  VARCHAR(16),
    @run_no INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @cpu0 BIGINT, @reads0 BIGINT, @cpu1 BIGINT, @reads1 BIGINT;
    DECLARE @lu0 BIGINT, @li0 BIGINT, @ld0 BIGINT;
    DECLARE @lu1 BIGINT, @li1 BIGINT, @ld1 BIGINT;
    DECLARE @n INT;
    DECLARE @elapsed INT;
    DECLARE @pne INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'PNE');
    DECLARE @sf INT =
    (
        SELECT TOP (1) sf.scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT AS sf
        INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
        WHERE f.airline_id = @pne
          AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
        ORDER BY sf.departure_dt
    );
    DECLARE @cust INT;
    DECLARE @bid INT;
    /* 4-char prefix + 6 digits = 10 chars, CK_PASSENGER_passport_format 9-13 / [A-Z0-9-] */
    DECLARE @pass_prefix VARCHAR(4) =
        CONCAT('W', UPPER(RIGHT(REPLACE(CONVERT(VARCHAR(36), NEWID()), '-', ''), 3)));

    BEGIN TRY
        EXEC #refresh_reporting_idx;
        EXEC #read_leaf @lu0 OUTPUT, @li0 OUTPUT, @ld0 OUTPUT;

        BEGIN TRANSACTION;

        INSERT INTO dbo.CUSTOMER (full_name, email, phone, registered_at)
        VALUES (
            CONCAT('WriteProbe ', @phase, ' ', @run_no),
            CONCAT('wp.', @pass_prefix, @run_no, '.', REPLACE(CONVERT(VARCHAR(36), NEWID()), '-', ''), '@example.test'),
            NULL,
            '2026-11-24 00:00:00 +08:00'
        );
        SET @cust = SCOPE_IDENTITY();

        INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
        VALUES (
            LEFT(CONCAT(@pass_prefix, RIGHT(CONCAT('000000', @run_no), 6)), 10),
            @cust,
            @pne,
            'OW',
            '2026-11-24 00:00:00 +08:00'
        );
        SET @bid = SCOPE_IDENTITY();

        ;WITH n AS (
            SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
            FROM sys.all_objects AS a
            CROSS JOIN sys.all_objects AS b
        )
        INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
        SELECT 'WP', CONCAT(@pass_prefix, rn), '1990-01-01',
               CONCAT(@pass_prefix, RIGHT(CONCAT('000000', rn), 6))
        FROM n;

        SELECT @cpu0 = cpu_time, @reads0 = logical_reads
        FROM sys.dm_exec_requests
        WHERE session_id = @@SPID;

        EXEC #insert_core @bid, @sf, @pass_prefix, @elapsed OUTPUT, @n OUTPUT;

        SELECT @cpu1 = cpu_time, @reads1 = logical_reads
        FROM sys.dm_exec_requests
        WHERE session_id = @@SPID;

        EXEC #read_leaf @lu1 OUTPUT, @li1 OUTPUT, @ld1 OUTPUT;

        IF @n <> 5000
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            DECLARE @em NVARCHAR(200) = CONCAT(N'INSERT rows=', @n, N' expected 5000');
            THROW 50004, @em, 1;
        END;

        /* Must ROLLBACK before writing #w — temp-table DML inside the tran is undone by ROLLBACK */
        ROLLBACK TRANSACTION;

        INSERT INTO #w
        (
            phase, probe, run_no, elapsed_ms, cpu_ms, logical_reads, rows_changed,
            leaf_updates, leaf_inserts, leaf_deletes
        )
        VALUES
        (
            @phase, 'INSERT', @run_no,
            @elapsed,
            CAST(@cpu1 - @cpu0 AS INT),
            @reads1 - @reads0,
            @n,
            CASE WHEN @lu0 IS NULL THEN NULL ELSE @lu1 - @lu0 END,
            CASE WHEN @li0 IS NULL THEN NULL ELSE @li1 - @li0 END,
            CASE WHEN @ld0 IS NULL THEN NULL ELSE @ld1 - @ld0 END
        );
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        DECLARE @err NVARCHAR(4000) = CONCAT(
            N'INSERT probe failed phase=', @phase, N' run=', @run_no, N': ', ERROR_MESSAGE());
        PRINT @err;
        THROW;
    END CATCH;
END;
GO

IF OBJECT_ID(N'tempdb..#run_phase') IS NOT NULL DROP PROCEDURE #run_phase;
GO
CREATE PROCEDURE #run_phase
    @phase VARCHAR(16)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @r INT;

    PRINT CONCAT(N'=== WRITE ', @phase, N' UPDATE (reschedule-shaped 5k) ===');
    SET @r = 0;
    WHILE @r <= 5
    BEGIN
        EXEC #run_update_probe @phase, @r;
        SET @r += 1;
    END;

    PRINT CONCAT(N'=== WRITE ', @phase, N' INSERT (5k CANCELLED tickets) ===');
    SET @r = 0;
    WHILE @r <= 5
    BEGIN
        EXEC #run_insert_probe @phase, @r;
        SET @r += 1;
    END;
END;
GO

/*---- ensure clean reporting-index start ----*/
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_TICKET_reporting_row' AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX IX_TICKET_reporting_row ON dbo.TICKET;
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'NCCI_TICKET_reporting' AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX NCCI_TICKET_reporting ON dbo.TICKET;

/*---- BASE ----*/
PRINT N'=== PHASE BASE (no reporting index) ===';
EXEC #run_phase 'BASE';
GO

/*---- NCCI ----*/
PRINT N'=== CREATE NCCI_TICKET_reporting ===';
CREATE NONCLUSTERED COLUMNSTORE INDEX NCCI_TICKET_reporting
ON dbo.TICKET
(
    booking_id,
    passenger_id,
    scheduled_flight_id,
    class_code,
    age_category_code,
    status_code,
    um_service_booked,
    fare_paid,
    um_fee_charged,
    extra_baggage_charge,
    original_departure_dt
);
EXEC #run_phase 'NCCI';
GO

DROP INDEX NCCI_TICKET_reporting ON dbo.TICKET;

/*---- ROW ----*/
PRINT N'=== CREATE IX_TICKET_reporting_row ===';
BEGIN TRY
    EXEC sys.sp_executesql N'
    CREATE NONCLUSTERED INDEX IX_TICKET_reporting_row
        ON dbo.TICKET (status_code, scheduled_flight_id, class_code, age_category_code)
        INCLUDE (
            booking_id, passenger_id, um_service_booked, fare_paid,
            um_fee_charged, extra_baggage_charge, original_departure_dt, occupies_seat
        );';
END TRY
BEGIN CATCH
    EXEC sys.sp_executesql N'
    CREATE NONCLUSTERED INDEX IX_TICKET_reporting_row
        ON dbo.TICKET (status_code, scheduled_flight_id, class_code, age_category_code)
        INCLUDE (
            booking_id, passenger_id, um_service_booked, fare_paid,
            um_fee_charged, extra_baggage_charge, original_departure_dt, infant_seating
        );';
END CATCH;

EXEC #run_phase 'ROW';
GO

/*---- results ----*/
PRINT N'=== Timed runs (run_no 1..5; 0=discard) ===';
SELECT phase, probe, run_no, elapsed_ms, cpu_ms, logical_reads, rows_changed,
       leaf_updates, leaf_inserts, leaf_deletes
FROM #w
WHERE run_no BETWEEN 1 AND 5
ORDER BY
    CASE phase WHEN 'BASE' THEN 1 WHEN 'NCCI' THEN 2 ELSE 3 END,
    CASE probe WHEN 'UPDATE' THEN 1 ELSE 2 END,
    run_no;

;WITH ranked AS (
    SELECT phase, probe, elapsed_ms, cpu_ms, logical_reads,
           leaf_updates, leaf_inserts, leaf_deletes,
           ROW_NUMBER() OVER (PARTITION BY phase, probe ORDER BY elapsed_ms) AS rn,
           COUNT(*) OVER (PARTITION BY phase, probe) AS c
    FROM #w
    WHERE run_no BETWEEN 1 AND 5
),
med AS (
    SELECT phase, probe,
           CAST(AVG(1.0 * elapsed_ms) AS DECIMAL(12, 1)) AS median_elapsed_ms,
           CAST(AVG(1.0 * cpu_ms) AS DECIMAL(12, 1)) AS median_cpu_ms,
           CAST(AVG(1.0 * logical_reads) AS DECIMAL(14, 1)) AS median_logical_reads,
           CAST(AVG(1.0 * leaf_updates) AS DECIMAL(14, 1)) AS median_leaf_updates,
           CAST(AVG(1.0 * leaf_inserts) AS DECIMAL(14, 1)) AS median_leaf_inserts,
           CAST(AVG(1.0 * leaf_deletes) AS DECIMAL(14, 1)) AS median_leaf_deletes
    FROM ranked
    WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
    GROUP BY phase, probe
)
SELECT
    m.phase,
    m.probe,
    m.median_elapsed_ms,
    m.median_cpu_ms,
    m.median_logical_reads,
    m.median_leaf_updates,
    m.median_leaf_inserts,
    m.median_leaf_deletes,
    CAST(ROUND(100.0 * (m.median_elapsed_ms - b.median_elapsed_ms)
         / NULLIF(b.median_elapsed_ms, 0), 0) AS INT) AS pct_elapsed_vs_base,
    CAST(ROUND(100.0 * (m.median_cpu_ms - b.median_cpu_ms)
         / NULLIF(b.median_cpu_ms, 0), 0) AS INT) AS pct_cpu_vs_base,
    CAST(ROUND(100.0 * (m.median_logical_reads - b.median_logical_reads)
         / NULLIF(b.median_logical_reads, 0), 0) AS INT) AS pct_reads_vs_base
FROM med AS m
INNER JOIN med AS b
    ON b.phase = 'BASE' AND b.probe = m.probe
ORDER BY
    CASE m.probe WHEN 'UPDATE' THEN 1 ELSE 2 END,
    CASE m.phase WHEN 'BASE' THEN 1 WHEN 'NCCI' THEN 2 ELSE 3 END;

DECLARE @bu_e DECIMAL(12, 1), @nu_e DECIMAL(12, 1), @ru_e DECIMAL(12, 1);
DECLARE @bu_c DECIMAL(12, 1), @nu_c DECIMAL(12, 1), @ru_c DECIMAL(12, 1);
DECLARE @bu_r DECIMAL(14, 1), @nu_r DECIMAL(14, 1), @ru_r DECIMAL(14, 1);
DECLARE @bi_e DECIMAL(12, 1), @ni_e DECIMAL(12, 1), @ri_e DECIMAL(12, 1);
DECLARE @ru_lu DECIMAL(14, 1), @ru_li DECIMAL(14, 1), @ru_ld DECIMAL(14, 1);
DECLARE @nu_lu DECIMAL(14, 1), @nu_li DECIMAL(14, 1), @nu_ld DECIMAL(14, 1);

;WITH ranked AS (
    SELECT phase, probe, elapsed_ms, cpu_ms, logical_reads,
           leaf_updates, leaf_inserts, leaf_deletes,
           ROW_NUMBER() OVER (PARTITION BY phase, probe ORDER BY elapsed_ms) AS rn,
           COUNT(*) OVER (PARTITION BY phase, probe) AS c
    FROM #w
    WHERE run_no BETWEEN 1 AND 5
),
med AS (
    SELECT phase, probe,
           CAST(AVG(1.0 * elapsed_ms) AS DECIMAL(12, 1)) AS median_elapsed_ms,
           CAST(AVG(1.0 * cpu_ms) AS DECIMAL(12, 1)) AS median_cpu_ms,
           CAST(AVG(1.0 * logical_reads) AS DECIMAL(14, 1)) AS median_logical_reads,
           CAST(AVG(1.0 * leaf_updates) AS DECIMAL(14, 1)) AS median_leaf_updates,
           CAST(AVG(1.0 * leaf_inserts) AS DECIMAL(14, 1)) AS median_leaf_inserts,
           CAST(AVG(1.0 * leaf_deletes) AS DECIMAL(14, 1)) AS median_leaf_deletes
    FROM ranked
    WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
    GROUP BY phase, probe
)
SELECT
    @bu_e = MAX(CASE WHEN phase = 'BASE' AND probe = 'UPDATE' THEN median_elapsed_ms END),
    @nu_e = MAX(CASE WHEN phase = 'NCCI' AND probe = 'UPDATE' THEN median_elapsed_ms END),
    @ru_e = MAX(CASE WHEN phase = 'ROW'  AND probe = 'UPDATE' THEN median_elapsed_ms END),
    @bu_c = MAX(CASE WHEN phase = 'BASE' AND probe = 'UPDATE' THEN median_cpu_ms END),
    @nu_c = MAX(CASE WHEN phase = 'NCCI' AND probe = 'UPDATE' THEN median_cpu_ms END),
    @ru_c = MAX(CASE WHEN phase = 'ROW'  AND probe = 'UPDATE' THEN median_cpu_ms END),
    @bu_r = MAX(CASE WHEN phase = 'BASE' AND probe = 'UPDATE' THEN median_logical_reads END),
    @nu_r = MAX(CASE WHEN phase = 'NCCI' AND probe = 'UPDATE' THEN median_logical_reads END),
    @ru_r = MAX(CASE WHEN phase = 'ROW'  AND probe = 'UPDATE' THEN median_logical_reads END),
    @bi_e = MAX(CASE WHEN phase = 'BASE' AND probe = 'INSERT' THEN median_elapsed_ms END),
    @ni_e = MAX(CASE WHEN phase = 'NCCI' AND probe = 'INSERT' THEN median_elapsed_ms END),
    @ri_e = MAX(CASE WHEN phase = 'ROW'  AND probe = 'INSERT' THEN median_elapsed_ms END),
    @nu_lu = MAX(CASE WHEN phase = 'NCCI' AND probe = 'UPDATE' THEN median_leaf_updates END),
    @nu_li = MAX(CASE WHEN phase = 'NCCI' AND probe = 'UPDATE' THEN median_leaf_inserts END),
    @nu_ld = MAX(CASE WHEN phase = 'NCCI' AND probe = 'UPDATE' THEN median_leaf_deletes END),
    @ru_lu = MAX(CASE WHEN phase = 'ROW' AND probe = 'UPDATE' THEN median_leaf_updates END),
    @ru_li = MAX(CASE WHEN phase = 'ROW' AND probe = 'UPDATE' THEN median_leaf_inserts END),
    @ru_ld = MAX(CASE WHEN phase = 'ROW' AND probe = 'UPDATE' THEN median_leaf_deletes END)
FROM med;

PRINT CONCAT(
    N'UPDATE 5k median elapsed_ms: BASE=', @bu_e, N' NCCI=', @nu_e, N' ROW=', @ru_e,
    N' | vs BASE elapsed: NCCI ',
    CASE WHEN @nu_e >= @bu_e THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@nu_e - @bu_e) / NULLIF(@bu_e, 0), 0) AS INT) AS VARCHAR(12)), N'%',
    N' ROW ',
    CASE WHEN @ru_e >= @bu_e THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@ru_e - @bu_e) / NULLIF(@bu_e, 0), 0) AS INT) AS VARCHAR(12)), N'%');

PRINT CONCAT(
    N'UPDATE 5k median cpu_ms: BASE=', @bu_c, N' NCCI=', @nu_c, N' ROW=', @ru_c,
    N' | vs BASE cpu: NCCI ',
    CASE WHEN @nu_c >= @bu_c THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@nu_c - @bu_c) / NULLIF(@bu_c, 0), 0) AS INT) AS VARCHAR(12)), N'%',
    N' ROW ',
    CASE WHEN @ru_c >= @bu_c THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@ru_c - @bu_c) / NULLIF(@bu_c, 0), 0) AS INT) AS VARCHAR(12)), N'%');

PRINT CONCAT(
    N'UPDATE 5k median logical_reads: BASE=', @bu_r, N' NCCI=', @nu_r, N' ROW=', @ru_r,
    N' | vs BASE reads: NCCI ',
    CASE WHEN @nu_r >= @bu_r THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@nu_r - @bu_r) / NULLIF(@bu_r, 0), 0) AS INT) AS VARCHAR(12)), N'%',
    N' ROW ',
    CASE WHEN @ru_r >= @bu_r THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@ru_r - @bu_r) / NULLIF(@bu_r, 0), 0) AS INT) AS VARCHAR(12)), N'%');

PRINT CONCAT(
    N'INSERT 5k median elapsed_ms: BASE=', @bi_e, N' NCCI=', @ni_e, N' ROW=', @ri_e,
    N' | vs BASE: NCCI ',
    CASE WHEN @ni_e >= @bi_e THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@ni_e - @bi_e) / NULLIF(@bi_e, 0), 0) AS INT) AS VARCHAR(12)), N'%',
    N' ROW ',
    CASE WHEN @ri_e >= @bi_e THEN N'+' ELSE N'' END,
    CAST(CAST(ROUND(100.0 * (@ri_e - @bi_e) / NULLIF(@bi_e, 0), 0) AS INT) AS VARCHAR(12)), N'%');

PRINT CONCAT(
    N'NCCI UPDATE leaf deltas (median): updates=', ISNULL(CAST(@nu_lu AS VARCHAR(20)), N'n/a'),
    N' inserts=', ISNULL(CAST(@nu_li AS VARCHAR(20)), N'n/a'),
    N' deletes=', ISNULL(CAST(@nu_ld AS VARCHAR(20)), N'n/a'));
PRINT CONCAT(
    N'ROW  UPDATE leaf deltas (median): updates=', ISNULL(CAST(@ru_lu AS VARCHAR(20)), N'n/a'),
    N' inserts=', ISNULL(CAST(@ru_li AS VARCHAR(20)), N'n/a'),
    N' deletes=', ISNULL(CAST(@ru_ld AS VARCHAR(20)), N'n/a'),
    N'  (key cols status/sf changed → expect delete+insert or updates > 0)');

SELECT i.name,
       SUM(ps.used_page_count) * 8 AS used_kb,
       SUM(ps.row_count) AS row_count
FROM sys.dm_db_partition_stats AS ps
INNER JOIN sys.indexes AS i ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE i.name IN (N'IX_TICKET_reporting_row', N'NCCI_TICKET_reporting')
GROUP BY i.name;

/* safety: trigger must be enabled; reporting row index left applied */
IF EXISTS (
    SELECT 1 FROM sys.triggers
    WHERE name = N'trg_TICKET_guard' AND parent_id = OBJECT_ID(N'dbo.TICKET') AND is_disabled = 1
)
    ENABLE TRIGGER dbo.trg_TICKET_guard ON dbo.TICKET;

PRINT N'04_write_overhead.sql: DONE (IX_TICKET_reporting_row left on dbo; data unchanged via ROLLBACK).';
GO
