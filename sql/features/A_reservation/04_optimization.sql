/*
================================================================================
  Member A — 04_optimization.sql
  Object: IX_TICKET_flight_class_status_cov

  Purpose:
    Covering index for availability counts and capacity checks used by
    usp_CreateBooking and trg_TICKET_guard:
      (scheduled_flight_id, class_code, status_code) INCLUDE (occupies_seat)

  Business rules enforced: n/a (performance only)

  How to explain in a presentation:
    1. Availability/capacity repeatedly filter TICKET by flight+class+status and
       need occupies_seat — without a covering index SQL Server does key lookups.
    2. We measure BEFORE, create the index, measure AFTER (median of 5 timed runs).
    3. Also measure write overhead (5,000 insert/rollback) and index size.
    4. If baseline gain is noise, repeat on a synthetic perf schema copy.
    5. Persisted computed INCLUDE is attempted first; fallback documented below.

  Evidence: sql/evidence/A_reservation/
  Tests: timed inside this script (not unit PASS/FAIL tests)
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

/* Ensure optimization index is absent for BEFORE measurements */
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_TICKET_flight_class_status_cov'
      AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX IX_TICKET_flight_class_status_cov ON dbo.TICKET;
GO

/* Pick busiest and typical flights (seat-occupying active tickets) */
IF OBJECT_ID(N'tempdb..#flight_picks') IS NOT NULL DROP TABLE #flight_picks;
SELECT TOP 1
    t.scheduled_flight_id,
    COUNT(*) AS active_seats,
    CAST('BUSY' AS VARCHAR(10)) AS pick_role
INTO #flight_picks
FROM dbo.TICKET AS t
WHERE t.status_code IN ('CONFIRMED', 'RESCHEDULED') AND t.occupies_seat = 1
GROUP BY t.scheduled_flight_id
ORDER BY COUNT(*) DESC;

INSERT INTO #flight_picks (scheduled_flight_id, active_seats, pick_role)
SELECT TOP 1 t.scheduled_flight_id, COUNT(*), 'TYPICAL'
FROM dbo.TICKET AS t
WHERE t.status_code IN ('CONFIRMED', 'RESCHEDULED') AND t.occupies_seat = 1
GROUP BY t.scheduled_flight_id
HAVING COUNT(*) BETWEEN 20 AND 80
ORDER BY ABS(COUNT(*) - 40);

SELECT * FROM #flight_picks;
GO

/*==============================================================================
  Helper: time availability query 5 times; print median-ish stats
==============================================================================*/
IF OBJECT_ID(N'tempdb..#timing') IS NOT NULL DROP TABLE #timing;
CREATE TABLE #timing
(
    phase       VARCHAR(10)  NOT NULL,
    metric      VARCHAR(40)  NOT NULL,
    run_no      INT          NOT NULL,
    elapsed_ms  INT          NOT NULL
);
GO

DECLARE @busy INT = (SELECT scheduled_flight_id FROM #flight_picks WHERE pick_role = 'BUSY');
DECLARE @typ  INT = (SELECT scheduled_flight_id FROM #flight_picks WHERE pick_role = 'TYPICAL');
DECLARE @i INT;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);
DECLARE @phase VARCHAR(10) = 'BEFORE';

PRINT N'=== BEFORE: availability queries ===';
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT t.class_code, COUNT(*) AS seat_occ_active
    FROM dbo.TICKET AS t
    WHERE t.scheduled_flight_id = @busy
      AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
      AND t.occupies_seat = 1
    GROUP BY t.class_code;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing VALUES (@phase, 'avail_busy', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT t.class_code, COUNT(*) AS seat_occ_active
    FROM dbo.TICKET AS t
    WHERE t.scheduled_flight_id = @typ
      AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
      AND t.occupies_seat = 1
    GROUP BY t.class_code;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing VALUES (@phase, 'avail_typical', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== BEFORE: STATISTICS IO for availability (busy) ===';
DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
DBCC FREEPROCCACHE WITH NO_INFOMSGS;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT t.class_code, COUNT(*) AS seat_occ_active
FROM dbo.TICKET AS t
WHERE t.scheduled_flight_id = @busy
  AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
  AND t.occupies_seat = 1
GROUP BY t.class_code;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

/* Capacity-shaped check (same predicate as procedure/trigger) */
PRINT N'=== BEFORE: capacity-shaped aggregate (busy) ===';
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT COUNT(*)
    FROM dbo.TICKET AS t
    WHERE t.scheduled_flight_id = @busy
      AND t.class_code = 'E'
      AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
      AND t.occupies_seat = 1;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing VALUES (@phase, 'capacity_count', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

/* Write overhead: insert 5000 then rollback (BEFORE index) */
PRINT N'=== BEFORE: write overhead 5000 inserts/rollback ===';
BEGIN TRANSACTION;
DECLARE @pne INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'PNE');
DECLARE @sf_write INT =
(
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    WHERE f.airline_id = @pne AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
    ORDER BY sf.departure_dt
);
DECLARE @cust_w INT, @bid_w INT;
INSERT INTO dbo.CUSTOMER (full_name, email, phone, registered_at)
VALUES ('Perf Write A', 'perf.write.before@example.test', NULL, '2026-11-24 00:00:00 +08:00');
SET @cust_w = SCOPE_IDENTITY();
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('PFBEFW01', @cust_w, @pne, 'OW', '2026-11-24 00:00:00 +08:00');
SET @bid_w = SCOPE_IDENTITY();
;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
SELECT 'Perf', 'Before' + CAST(rn AS VARCHAR(12)), '1990-01-01', 'PFB-' + RIGHT('000000' + CAST(rn AS VARCHAR(12)), 6)
FROM n;
SET @t0 = SYSUTCDATETIME();
INSERT INTO dbo.TICKET
(
    booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
    age_category_code, infant_seating, lap_adult_ticket_id, status_code,
    original_departure_dt, fare_paid, meal_id, wheelchair_requested,
    um_service_booked, um_fee_charged, extra_baggage_kg, extra_baggage_charge
)
SELECT
    @bid_w,
    p.passenger_id,
    1,
    @sf_write,
    'E',
    'ADT',
    NULL,
    NULL,
    'CANCELLED', /* cancelled: skip capacity / filtered active unique */
    '2027-06-01 10:00:00 +08:00',
    100.00,
    NULL,
    0,
    0,
    0,
    0,
    0
FROM dbo.PASSENGER AS p
WHERE p.passport_number LIKE 'PFB-%';
SET @t1 = SYSUTCDATETIME();
DECLARE @write_ms_before INT = DATEDIFF(MILLISECOND, @t0, @t1);
ROLLBACK TRANSACTION;
INSERT INTO #timing VALUES (@phase, 'write_5k_insert', 1, @write_ms_before);

SELECT phase, metric,
       MIN(elapsed_ms) AS min_ms,
       MAX(elapsed_ms) AS max_ms,
       (
           SELECT AVG(elapsed_ms)
           FROM (
               SELECT elapsed_ms,
                      ROW_NUMBER() OVER (ORDER BY elapsed_ms) AS rn,
                      COUNT(*) OVER () AS c
               FROM #timing AS t2
               WHERE t2.phase = t.phase AND t2.metric = t.metric
           ) AS x
           WHERE rn IN ((c+1)/2, (c+2)/2)
       ) AS median_ms
FROM #timing AS t
WHERE phase = 'BEFORE'
GROUP BY phase, metric
ORDER BY metric;
GO

/*==============================================================================
  Create covering index — try INCLUDE (occupies_seat); fallback to infant_seating
==============================================================================*/
DECLARE @include_col SYSNAME = N'occupies_seat';
DECLARE @sql NVARCHAR(MAX);
DECLARE @ok BIT = 0;

BEGIN TRY
    SET @sql = N'
CREATE NONCLUSTERED INDEX IX_TICKET_flight_class_status_cov
    ON dbo.TICKET (scheduled_flight_id, class_code, status_code)
    INCLUDE (occupies_seat);';
    EXEC sys.sp_executesql @sql;
    SET @ok = 1;
    PRINT N'04_optimization.sql: INCLUDE (occupies_seat) SUCCEEDED — persisted computed column is allowed as INCLUDE.';
END TRY
BEGIN CATCH
    PRINT N'04_optimization.sql: INCLUDE (occupies_seat) FAILED: ' + ERROR_MESSAGE();
    PRINT N'04_optimization.sql: falling back to INCLUDE (infant_seating).';
    SET @sql = N'
CREATE NONCLUSTERED INDEX IX_TICKET_flight_class_status_cov
    ON dbo.TICKET (scheduled_flight_id, class_code, status_code)
    INCLUDE (infant_seating);';
    EXEC sys.sp_executesql @sql;
    PRINT N'04_optimization.sql: created IX_TICKET_flight_class_status_cov INCLUDE (infant_seating).';
END CATCH;

IF @ok = 1
    PRINT N'04_optimization.sql: created IX_TICKET_flight_class_status_cov INCLUDE (occupies_seat).';
GO

/* Index size */
SELECT
    i.name AS index_name,
    SUM(s.used_page_count) * 8 AS used_kb,
    SUM(s.row_count) AS row_count
FROM sys.dm_db_partition_stats AS s
INNER JOIN sys.indexes AS i
    ON i.object_id = s.object_id AND i.index_id = s.index_id
WHERE i.object_id = OBJECT_ID(N'dbo.TICKET')
  AND i.name = N'IX_TICKET_flight_class_status_cov'
GROUP BY i.name;
GO

/*==============================================================================
  AFTER measurements
==============================================================================*/
DECLARE @busy INT = (SELECT scheduled_flight_id FROM #flight_picks WHERE pick_role = 'BUSY');
DECLARE @typ  INT = (SELECT scheduled_flight_id FROM #flight_picks WHERE pick_role = 'TYPICAL');
DECLARE @i INT;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);
DECLARE @phase VARCHAR(10) = 'AFTER';

PRINT N'=== AFTER: availability queries ===';
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT t.class_code, COUNT(*) AS seat_occ_active
    FROM dbo.TICKET AS t
    WHERE t.scheduled_flight_id = @busy
      AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
      AND t.occupies_seat = 1
    GROUP BY t.class_code;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing VALUES (@phase, 'avail_busy', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT t.class_code, COUNT(*) AS seat_occ_active
    FROM dbo.TICKET AS t
    WHERE t.scheduled_flight_id = @typ
      AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
      AND t.occupies_seat = 1
    GROUP BY t.class_code;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing VALUES (@phase, 'avail_typical', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== AFTER: STATISTICS IO for availability (busy) ===';
DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
DBCC FREEPROCCACHE WITH NO_INFOMSGS;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT t.class_code, COUNT(*) AS seat_occ_active
FROM dbo.TICKET AS t
WHERE t.scheduled_flight_id = @busy
  AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
  AND t.occupies_seat = 1
GROUP BY t.class_code;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

PRINT N'=== AFTER: capacity-shaped aggregate (busy) ===';
SET @i = 1;
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT COUNT(*)
    FROM dbo.TICKET AS t
    WHERE t.scheduled_flight_id = @busy
      AND t.class_code = 'E'
      AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
      AND t.occupies_seat = 1;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing VALUES (@phase, 'capacity_count', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

PRINT N'=== AFTER: write overhead 5000 inserts/rollback ===';
BEGIN TRANSACTION;
DECLARE @pne2 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'PNE');
DECLARE @sf_write2 INT =
(
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    WHERE f.airline_id = @pne2 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
    ORDER BY sf.departure_dt
);
DECLARE @cust_w2 INT, @bid_w2 INT;
INSERT INTO dbo.CUSTOMER (full_name, email, phone, registered_at)
VALUES ('Perf Write B', 'perf.write.after@example.test', NULL, '2026-11-24 00:00:00 +08:00');
SET @cust_w2 = SCOPE_IDENTITY();
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('PFAFTW01', @cust_w2, @pne2, 'OW', '2026-11-24 00:00:00 +08:00');
SET @bid_w2 = SCOPE_IDENTITY();
;WITH n AS (
    SELECT TOP (5000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
SELECT 'Perf', 'After' + CAST(rn AS VARCHAR(12)), '1990-01-01', 'PFA-' + RIGHT('000000' + CAST(rn AS VARCHAR(12)), 6)
FROM n;
SET @t0 = SYSUTCDATETIME();
INSERT INTO dbo.TICKET
(
    booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
    age_category_code, infant_seating, lap_adult_ticket_id, status_code,
    original_departure_dt, fare_paid, meal_id, wheelchair_requested,
    um_service_booked, um_fee_charged, extra_baggage_kg, extra_baggage_charge
)
SELECT
    @bid_w2,
    p.passenger_id,
    1,
    @sf_write2,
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
WHERE p.passport_number LIKE 'PFA-%';
SET @t1 = SYSUTCDATETIME();
DECLARE @write_ms_after INT = DATEDIFF(MILLISECOND, @t0, @t1);
ROLLBACK TRANSACTION;
INSERT INTO #timing VALUES (@phase, 'write_5k_insert', 1, @write_ms_after);

PRINT N'=== TIMING SUMMARY (BEFORE vs AFTER) ===';
SELECT phase, metric,
       MIN(elapsed_ms) AS min_ms,
       MAX(elapsed_ms) AS max_ms,
       (
           SELECT AVG(1.0 * elapsed_ms)
           FROM (
               SELECT elapsed_ms,
                      ROW_NUMBER() OVER (ORDER BY elapsed_ms) AS rn,
                      COUNT(*) OVER () AS c
               FROM #timing AS t2
               WHERE t2.phase = t.phase AND t2.metric = t.metric
           ) AS x
           WHERE rn IN ((c+1)/2, (c+2)/2)
       ) AS median_ms
FROM #timing AS t
GROUP BY phase, metric
ORDER BY metric, phase;
GO

PRINT N'=== AFTER: actual plan XML (availability busy) — save as .sqlplan ===';
DECLARE @busy_plan INT = (SELECT scheduled_flight_id FROM #flight_picks WHERE pick_role = 'BUSY');
SET STATISTICS XML ON;
SELECT t.class_code, COUNT(*) AS seat_occ_active
FROM dbo.TICKET AS t
WHERE t.scheduled_flight_id = @busy_plan
  AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
  AND t.occupies_seat = 1
GROUP BY t.class_code;
SET STATISTICS XML OFF;

PRINT N'04_optimization.sql: complete. Review STATISTICS IO messages and timing summary above.';
PRINT N'04_optimization.sql: save console output to sql/evidence/A_reservation/04_optimization_output.txt';
GO
