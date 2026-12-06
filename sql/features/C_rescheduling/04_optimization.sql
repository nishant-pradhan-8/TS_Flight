/*
================================================================================
  Member C — 04_optimization.sql
  Object (dbo — recommendation from measured perf scale):
    IX_TICKET_reporting_row — covering nonclustered rowstore on analytic columns
    (NCCI_TICKET_reporting was measured and REJECTED at ~2M rows: slower overall
     on wide cold aggregates than BASE and than this rowstore cover)

  Purpose:
    Speed wide TICKET analytics (revenue by airline/class/age, Q1.5-style
    monthly revenue/load, Q3.4-style UM rollup) with a covering rowstore index.
    Not for narrow lookups (Member A's IX_TICKET_flight_class_status_cov).

  Columns (NCCI / rowstore INCLUDE set):
    booking_id, passenger_id, scheduled_flight_id, class_code,
    age_category_code, status_code, um_service_booked, fare_paid,
    um_fee_charged, extra_baggage_charge, original_departure_dt
    (+ occupies_seat / infant_seating for Q1.5 load factor on rowstore)

  occupies_seat:
    Persisted computed — NOT allowed in columnstore (error 35307). Excluded
    from NCCI. Allowed as rowstore INCLUDE (Member A pattern).

  Scale protocol (schema perf only — dbo data untouched during measure):
    1. Build perf.TICKET as a clustered mirror of dbo.TICKET with baseline
       NCIs + Member A's IX_TICKET_flight_class_status_cov.
    2. Load ~2M rows deterministically (copies of dbo rows; business FKs kept
       so joins to dbo dims still work). Unique business indexes omitted on
       purpose (duplicate keys across copies).
    3. Measure BASE → NCCI → ROWSTORE covering on the SAME table.
       Wide: custom airline/class/age revenue; Q1.5-style; Q3.4-style.
       Narrow: one (scheduled_flight_id, class, status) seat count.
       Cold (dropcleanbuffers) and warm; median of 5; STATISTICS IO;
       plan note batch vs row.
       Write: 5,000 fare_paid no-op UPDATEs + rollback (1 discard + median of 5)
       per phase — reporting indexes include fare_paid so each update maintains them.
    4. Recommend and apply one dbo strategy; drop schema perf.
       Also re-measure write overhead on dbo.TICKET BASE vs applied index.

  Evidence: sql/evidence/C_rescheduling/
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

/*------------------------------------------------------------------------------
  Timing table
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#timing_c') IS NOT NULL DROP TABLE #timing_c;
CREATE TABLE #timing_c
(
    phase       VARCHAR(16)  NOT NULL,  /* BASE|NCCI|ROW */
    cache       VARCHAR(8)   NOT NULL,  /* COLD|WARM */
    metric      VARCHAR(40)  NOT NULL,
    run_no      INT          NOT NULL,
    elapsed_ms  INT          NOT NULL
);
GO

/*==============================================================================
  Rebuild schema perf — clustered TICKET mirror + baseline indexes + A's cov
==============================================================================*/
PRINT N'=== Build schema perf (clustered TICKET mirror) ===';

IF EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'perf')
BEGIN
    DECLARE @drop NVARCHAR(MAX) = N'';
    SELECT @drop = @drop + N'DROP TABLE IF EXISTS perf.' + QUOTENAME(t.name) + N';'
    FROM sys.tables AS t
    INNER JOIN sys.schemas AS s ON s.schema_id = t.schema_id
    WHERE s.name = N'perf';
    IF LEN(@drop) > 0 EXEC sys.sp_executesql @drop;
    DROP SCHEMA perf;
END;
GO

CREATE SCHEMA perf;
GO

CREATE TABLE perf.TICKET
(
    ticket_id              INT               NOT NULL,
    booking_id             INT               NOT NULL,
    passenger_id           INT               NOT NULL,
    segment_no             TINYINT           NOT NULL,
    scheduled_flight_id    INT               NOT NULL,
    class_code             CHAR(1)           NOT NULL,
    age_category_code      CHAR(3)           NOT NULL,
    infant_seating         VARCHAR(4)        NULL,
    lap_adult_ticket_id    INT               NULL,
    status_code            VARCHAR(12)       NOT NULL,
    original_departure_dt  DATETIMEOFFSET(0) NOT NULL,
    fare_paid              DECIMAL(10,2)     NOT NULL,
    meal_id                INT               NULL,
    wheelchair_requested   BIT               NOT NULL,
    um_service_booked      BIT               NOT NULL,
    um_fee_charged         DECIMAL(8,2)      NOT NULL,
    extra_baggage_kg       DECIMAL(5,1)      NOT NULL,
    extra_baggage_charge   DECIMAL(8,2)      NOT NULL,
    occupies_seat AS (CASE WHEN infant_seating = 'LAP' THEN CAST(0 AS BIT) ELSE CAST(1 AS BIT) END) PERSISTED,
    CONSTRAINT PK_perf_TICKET PRIMARY KEY CLUSTERED (ticket_id)
);
GO

/* Deterministic load ~2M rows (copies of dbo; FKs preserved for dbo joins) */
DECLARE @base_cnt INT = (SELECT COUNT(*) FROM dbo.TICKET);
DECLARE @target INT = 2000000;
DECLARE @copies INT = CAST(CEILING(1.0 * @target / NULLIF(@base_cnt, 0)) AS INT);
IF @copies < 2 SET @copies = 2;
IF @copies > 60 SET @copies = 60;

DECLARE @perf_rows INT;
;WITH n AS (
    SELECT TOP (@copies) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects AS a
    CROSS JOIN sys.all_objects AS b
)
INSERT INTO perf.TICKET
(
    ticket_id, booking_id, passenger_id, segment_no, scheduled_flight_id,
    class_code, age_category_code, infant_seating, lap_adult_ticket_id,
    status_code, original_departure_dt, fare_paid, meal_id,
    wheelchair_requested, um_service_booked, um_fee_charged,
    extra_baggage_kg, extra_baggage_charge
)
SELECT
    t.ticket_id + n.n * 10000000,
    t.booking_id,
    t.passenger_id,
    t.segment_no,
    t.scheduled_flight_id,
    t.class_code,
    t.age_category_code,
    t.infant_seating,
    /* remap lap link into this copy's id space when present */
    CASE
        WHEN t.lap_adult_ticket_id IS NULL THEN NULL
        ELSE t.lap_adult_ticket_id + n.n * 10000000
    END,
    t.status_code,
    t.original_departure_dt,
    t.fare_paid,
    t.meal_id,
    t.wheelchair_requested,
    t.um_service_booked,
    t.um_fee_charged,
    t.extra_baggage_kg,
    t.extra_baggage_charge
FROM dbo.TICKET AS t
CROSS JOIN n;

SET @perf_rows = (SELECT COUNT(*) FROM perf.TICKET);
PRINT CONCAT(
    N'SYNTHETIC perf.TICKET rows=', @perf_rows,
    N' (base=', @base_cnt, N', copies=', @copies, N')');
GO

/* Baseline nonclustered indexes (same shapes as dbo 03_indexes + A) */
CREATE NONCLUSTERED INDEX IX_perf_TICKET_booking_id
    ON perf.TICKET (booking_id);
CREATE NONCLUSTERED INDEX IX_perf_TICKET_passenger_id
    ON perf.TICKET (passenger_id);
CREATE NONCLUSTERED INDEX IX_perf_TICKET_scheduled_flight_id
    ON perf.TICKET (scheduled_flight_id);

/* Member A's covering index shape */
BEGIN TRY
    EXEC sys.sp_executesql N'
    CREATE NONCLUSTERED INDEX IX_perf_TICKET_flight_class_status_cov
        ON perf.TICKET (scheduled_flight_id, class_code, status_code)
        INCLUDE (occupies_seat);';
    PRINT N'perf: IX_perf_TICKET_flight_class_status_cov INCLUDE (occupies_seat) OK';
END TRY
BEGIN CATCH
    EXEC sys.sp_executesql N'
    CREATE NONCLUSTERED INDEX IX_perf_TICKET_flight_class_status_cov
        ON perf.TICKET (scheduled_flight_id, class_code, status_code)
        INCLUDE (infant_seating);';
    PRINT N'perf: IX_perf_TICKET_flight_class_status_cov INCLUDE (infant_seating) fallback';
END CATCH;
GO

PRINT N'Note: unique business indexes (booking/pax/segment, lap-adult, passenger-flight-active) omitted on perf — copies reuse business keys by design.';
GO

/*==============================================================================
  Helper: pick a busy flight for narrow lookup
==============================================================================*/
DECLARE @busy_sf INT =
(
    SELECT TOP (1) t.scheduled_flight_id
    FROM perf.TICKET AS t
    WHERE t.status_code IN ('CONFIRMED', 'RESCHEDULED')
      AND t.occupies_seat = 1
    GROUP BY t.scheduled_flight_id
    ORDER BY COUNT(*) DESC
);
PRINT CONCAT(N'Narrow lookup scheduled_flight_id=', @busy_sf);
/* stash in temp for later batches */
IF OBJECT_ID(N'tempdb..#params') IS NOT NULL DROP TABLE #params;
SELECT @busy_sf AS busy_sf INTO #params;
GO

/*==============================================================================
  Measurement procedure (inline batches per phase)
  Metrics:
    custom_rev   — revenue by airline/class/age (TICKET×BOOKING×AIRLINE)
    q15_revenue  — Q1.5-style 2025 monthly revenue/load (expected∪realised)
    q34_um       — Q3.4-style UM rollup 2025
    narrow_seats — seat-occupying count for one busy flight/class
==============================================================================*/

/*---- shared runner as dynamic SQL snippets ----*/
IF OBJECT_ID(N'tempdb..#run_metric') IS NOT NULL DROP PROCEDURE #run_metric;
GO

CREATE PROCEDURE #run_metric
    @phase   VARCHAR(16),
    @cache   VARCHAR(8),
    @metric  VARCHAR(40),
    @run_no  INT,
    @busy_sf INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @t0 DATETIME2(3);
    DECLARE @t1 DATETIME2(3);

    IF @cache = 'COLD'
    BEGIN
        DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
        DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    END;

    SET @t0 = SYSUTCDATETIME();

    IF @metric = 'custom_rev'
    BEGIN
        SELECT al.airline_code, t.class_code, t.age_category_code,
               SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS revenue
        FROM perf.TICKET AS t
        INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
        INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
        WHERE t.status_code <> N'CANCELLED'
        GROUP BY al.airline_code, t.class_code, t.age_category_code;
    END
    ELSE IF @metric = 'q15_revenue'
    BEGIN
        ;WITH expected AS (
            SELECT f.airline_id,
                   CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT) AS year_month,
                   SUM(CAST(acc.seat_capacity AS DECIMAL(14, 2)) * sff.base_adult_fare) AS expected_revenue,
                   SUM(CAST(acc.seat_capacity AS INT)) AS total_seat_capacity
            FROM dbo.SCHEDULED_FLIGHT AS sf
            INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
            INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc ON acc.aircraft_code = sf.aircraft_code
            INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS sff
                ON sff.scheduled_flight_id = sf.scheduled_flight_id
               AND sff.class_code = acc.class_code
            WHERE YEAR(sf.departure_dt) = 2025
            GROUP BY f.airline_id,
                     CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT)
        ),
        realised AS (
            SELECT f.airline_id,
                   CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT) AS year_month,
                   SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS realised_revenue,
                   SUM(CASE WHEN t.occupies_seat = 1 THEN 1 ELSE 0 END) AS seats_occupied
            FROM perf.TICKET AS t
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
            INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
            WHERE t.status_code <> N'CANCELLED'
              AND YEAR(sf.departure_dt) = 2025
            GROUP BY f.airline_id,
                     CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT)
        )
        SELECT COUNT(*) AS row_cnt
        FROM expected AS e
        FULL OUTER JOIN realised AS r
            ON r.airline_id = e.airline_id AND r.year_month = e.year_month;
    END
    ELSE IF @metric = 'q34_um'
    BEGIN
        ;WITH um_2025 AS (
            SELECT al.airline_id, t.ticket_id,
                   CASE
                       WHEN age_years.age_at_dep BETWEEN 7 AND 12 THEN N'7-12'
                       WHEN age_years.age_at_dep BETWEEN 13 AND 16 THEN N'13-16'
                       ELSE N'Other'
                   END AS age_band
            FROM perf.TICKET AS t
            INNER JOIN dbo.PASSENGER AS p ON p.passenger_id = t.passenger_id
            INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
            INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
            CROSS APPLY (
                SELECT
                    DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
                    - CASE
                          WHEN DATEADD(
                                   YEAR,
                                   DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)),
                                   p.date_of_birth
                               ) > CAST(t.original_departure_dt AS DATE)
                          THEN 1 ELSE 0
                      END AS age_at_dep
            ) AS age_years
            WHERE t.um_service_booked = 1
              AND t.status_code <> N'CANCELLED'
              AND YEAR(CAST(sf.departure_dt AS DATE)) = 2025
        )
        SELECT COUNT(*) AS row_cnt
        FROM dbo.AIRLINE AS al
        LEFT JOIN um_2025 AS um ON um.airline_id = al.airline_id
        GROUP BY ROLLUP (al.airline_name, um.age_band);
    END
    ELSE IF @metric = 'narrow_seats'
    BEGIN
        SELECT t.class_code, COUNT(*) AS seat_occ_active
        FROM perf.TICKET AS t
        WHERE t.scheduled_flight_id = @busy_sf
          AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
          AND t.occupies_seat = 1
        GROUP BY t.class_code;
    END;

    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #timing_c (phase, cache, metric, run_no, elapsed_ms)
    VALUES (@phase, @cache, @metric, @run_no, DATEDIFF(MILLISECOND, @t0, @t1));
END;
GO

/*---- write overhead: 5k fare_paid updates (touches INCLUDE / NCCI cols) ----*/
IF OBJECT_ID(N'tempdb..#write_5k_probe') IS NOT NULL DROP PROCEDURE #write_5k_probe;
GO

CREATE PROCEDURE #write_5k_probe
    @phase      VARCHAR(16),
    @table_name SYSNAME      /* 'perf.TICKET' or 'dbo.TICKET' */
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @r INT = 0; /* 0 = discard warm-up; 1..5 timed */
    DECLARE @t0 DATETIME2(3);
    DECLARE @t1 DATETIME2(3);
    DECLARE @sql NVARCHAR(MAX);

    IF OBJECT_ID(N'tempdb..#upd_ids') IS NOT NULL DROP TABLE #upd_ids;
    CREATE TABLE #upd_ids (ticket_id INT PRIMARY KEY);

    SET @sql = N'
        INSERT INTO #upd_ids (ticket_id)
        SELECT TOP (5000) t.ticket_id
        FROM ' + @table_name + N' AS t
        WHERE t.status_code IN (''CONFIRMED'', ''RESCHEDULED'')
        ORDER BY t.ticket_id;';
    EXEC sys.sp_executesql @sql;

    WHILE @r <= 5
    BEGIN
        BEGIN TRANSACTION;
        SET @t0 = SYSUTCDATETIME();
        SET @sql = N'
            UPDATE t
            SET fare_paid = t.fare_paid
            FROM ' + @table_name + N' AS t
            INNER JOIN #upd_ids AS u ON u.ticket_id = t.ticket_id;';
        EXEC sys.sp_executesql @sql;
        SET @t1 = SYSUTCDATETIME();
        ROLLBACK TRANSACTION;

        INSERT INTO #timing_c (phase, cache, metric, run_no, elapsed_ms)
        VALUES (@phase, 'WRITE', 'write_5k_update', @r, DATEDIFF(MILLISECOND, @t0, @t1));
        SET @r += 1;
    END;

    DECLARE @med INT =
    (
        SELECT AVG(1.0 * elapsed_ms)
        FROM (
            SELECT elapsed_ms,
                   ROW_NUMBER() OVER (ORDER BY elapsed_ms) AS rn,
                   COUNT(*) OVER () AS n
            FROM #timing_c
            WHERE phase = @phase AND cache = 'WRITE' AND metric = 'write_5k_update'
              AND run_no BETWEEN 1 AND 5
        ) AS x
        WHERE rn IN ((n + 1) / 2, (n + 2) / 2)
    );

    PRINT CONCAT(
        N'WRITE ', @phase, N' ', @table_name,
        N' 5k fare_paid updates median_ms=', @med);
END;
GO

/*==============================================================================
  BASE phase (clustered + baseline NCIs only — no reporting NCCI/rowstore)
==============================================================================*/
PRINT N'=== BASE (no reporting index): cold + warm ===';
DECLARE @busy INT = (SELECT busy_sf FROM #params);
DECLARE @i INT;
DECLARE @m VARCHAR(40);
DECLARE @metrics TABLE (metric VARCHAR(40) PRIMARY KEY);
INSERT INTO @metrics VALUES ('custom_rev'),('q15_revenue'),('q34_um'),('narrow_seats');

DECLARE mcur CURSOR LOCAL FAST_FORWARD FOR SELECT metric FROM @metrics;
OPEN mcur;
FETCH NEXT FROM mcur INTO @m;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        EXEC #run_metric 'BASE', 'COLD', @m, @i, @busy;
        SET @i += 1;
    END;
    /* warm: one discard then 5 timed */
    EXEC #run_metric 'BASE', 'WARM', @m, 0, @busy;
    DELETE FROM #timing_c WHERE phase = 'BASE' AND cache = 'WARM' AND metric = @m AND run_no = 0;
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        EXEC #run_metric 'BASE', 'WARM', @m, @i, @busy;
        SET @i += 1;
    END;
    FETCH NEXT FROM mcur INTO @m;
END;
CLOSE mcur; DEALLOCATE mcur;
GO

PRINT N'=== BASE write overhead (perf.TICKET) ===';
EXEC #write_5k_probe 'BASE', N'perf.TICKET';
GO

PRINT N'=== BASE STATISTICS IO sample: custom_rev ===';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT al.airline_code, t.class_code, t.age_category_code,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS revenue
FROM perf.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.status_code <> N'CANCELLED'
GROUP BY al.airline_code, t.class_code, t.age_category_code;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

PRINT N'=== BASE plan XML (custom_rev) — expect row mode / clustered or NCI scan ===';
SET STATISTICS XML ON;
SELECT al.airline_code, t.class_code, t.age_category_code,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS revenue
FROM perf.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.status_code <> N'CANCELLED'
GROUP BY al.airline_code, t.class_code, t.age_category_code;
SET STATISTICS XML OFF;
GO

/*==============================================================================
  NCCI phase
==============================================================================*/
PRINT N'=== Create NCCI_perf_TICKET_reporting ===';
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'NCCI_perf_TICKET_reporting' AND object_id = OBJECT_ID(N'perf.TICKET')
)
    DROP INDEX NCCI_perf_TICKET_reporting ON perf.TICKET;
GO

CREATE NONCLUSTERED COLUMNSTORE INDEX NCCI_perf_TICKET_reporting
ON perf.TICKET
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
GO

SELECT i.name, SUM(ps.used_page_count) * 8 AS used_kb, SUM(ps.row_count) AS row_count
FROM sys.dm_db_partition_stats AS ps
INNER JOIN sys.indexes AS i ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE i.name = N'NCCI_perf_TICKET_reporting'
GROUP BY i.name;
GO

PRINT N'=== NCCI: cold + warm ===';
DECLARE @busy INT = (SELECT busy_sf FROM #params);
DECLARE @i INT;
DECLARE @m VARCHAR(40);
DECLARE @metrics TABLE (metric VARCHAR(40) PRIMARY KEY);
INSERT INTO @metrics VALUES ('custom_rev'),('q15_revenue'),('q34_um'),('narrow_seats');

DECLARE mcur CURSOR LOCAL FAST_FORWARD FOR SELECT metric FROM @metrics;
OPEN mcur;
FETCH NEXT FROM mcur INTO @m;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        EXEC #run_metric 'NCCI', 'COLD', @m, @i, @busy;
        SET @i += 1;
    END;
    EXEC #run_metric 'NCCI', 'WARM', @m, 0, @busy;
    DELETE FROM #timing_c WHERE phase = 'NCCI' AND cache = 'WARM' AND metric = @m AND run_no = 0;
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        EXEC #run_metric 'NCCI', 'WARM', @m, @i, @busy;
        SET @i += 1;
    END;
    FETCH NEXT FROM mcur INTO @m;
END;
CLOSE mcur; DEALLOCATE mcur;
GO

PRINT N'=== NCCI write overhead (perf.TICKET) ===';
EXEC #write_5k_probe 'NCCI', N'perf.TICKET';
GO

PRINT N'=== NCCI STATISTICS IO sample: custom_rev (expect Segment reads / batch) ===';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT al.airline_code, t.class_code, t.age_category_code,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS revenue
FROM perf.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.status_code <> N'CANCELLED'
GROUP BY al.airline_code, t.class_code, t.age_category_code;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

PRINT N'=== NCCI plan XML (custom_rev) ===';
SET STATISTICS XML ON;
SELECT al.airline_code, t.class_code, t.age_category_code,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS revenue
FROM perf.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.status_code <> N'CANCELLED'
GROUP BY al.airline_code, t.class_code, t.age_category_code;
SET STATISTICS XML OFF;
GO

/*==============================================================================
  ROWSTORE covering alternative (drop NCCI first — same table)
==============================================================================*/
PRINT N'=== Drop NCCI; create IX_perf_TICKET_reporting_row ===';
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'NCCI_perf_TICKET_reporting' AND object_id = OBJECT_ID(N'perf.TICKET')
)
    DROP INDEX NCCI_perf_TICKET_reporting ON perf.TICKET;
GO

IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_perf_TICKET_reporting_row' AND object_id = OBJECT_ID(N'perf.TICKET')
)
    DROP INDEX IX_perf_TICKET_reporting_row ON perf.TICKET;
GO

BEGIN TRY
    EXEC sys.sp_executesql N'
    CREATE NONCLUSTERED INDEX IX_perf_TICKET_reporting_row
        ON perf.TICKET (status_code, scheduled_flight_id, class_code, age_category_code)
        INCLUDE (
            booking_id, passenger_id, um_service_booked, fare_paid,
            um_fee_charged, extra_baggage_charge, original_departure_dt, occupies_seat
        );';
    PRINT N'ROW: covering index INCLUDE (occupies_seat) OK';
END TRY
BEGIN CATCH
    EXEC sys.sp_executesql N'
    CREATE NONCLUSTERED INDEX IX_perf_TICKET_reporting_row
        ON perf.TICKET (status_code, scheduled_flight_id, class_code, age_category_code)
        INCLUDE (
            booking_id, passenger_id, um_service_booked, fare_paid,
            um_fee_charged, extra_baggage_charge, original_departure_dt, infant_seating
        );';
    PRINT N'ROW: covering index INCLUDE (infant_seating) fallback';
END CATCH;
GO

SELECT i.name, SUM(ps.used_page_count) * 8 AS used_kb, SUM(ps.row_count) AS row_count
FROM sys.dm_db_partition_stats AS ps
INNER JOIN sys.indexes AS i ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE i.name = N'IX_perf_TICKET_reporting_row'
GROUP BY i.name;
GO

PRINT N'=== ROWSTORE: cold + warm ===';
DECLARE @busy INT = (SELECT busy_sf FROM #params);
DECLARE @i INT;
DECLARE @m VARCHAR(40);
DECLARE @metrics TABLE (metric VARCHAR(40) PRIMARY KEY);
INSERT INTO @metrics VALUES ('custom_rev'),('q15_revenue'),('q34_um'),('narrow_seats');

DECLARE mcur CURSOR LOCAL FAST_FORWARD FOR SELECT metric FROM @metrics;
OPEN mcur;
FETCH NEXT FROM mcur INTO @m;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        EXEC #run_metric 'ROW', 'COLD', @m, @i, @busy;
        SET @i += 1;
    END;
    EXEC #run_metric 'ROW', 'WARM', @m, 0, @busy;
    DELETE FROM #timing_c WHERE phase = 'ROW' AND cache = 'WARM' AND metric = @m AND run_no = 0;
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        EXEC #run_metric 'ROW', 'WARM', @m, @i, @busy;
        SET @i += 1;
    END;
    FETCH NEXT FROM mcur INTO @m;
END;
CLOSE mcur; DEALLOCATE mcur;
GO

PRINT N'=== ROW write overhead (perf.TICKET) ===';
EXEC #write_5k_probe 'ROW', N'perf.TICKET';
GO

PRINT N'=== ROW STATISTICS IO sample: custom_rev (expect row mode / index scan) ===';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT al.airline_code, t.class_code, t.age_category_code,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS revenue
FROM perf.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.status_code <> N'CANCELLED'
GROUP BY al.airline_code, t.class_code, t.age_category_code;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

PRINT N'=== ROW plan XML (custom_rev) ===';
SET STATISTICS XML ON;
SELECT al.airline_code, t.class_code, t.age_category_code,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS revenue
FROM perf.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.status_code <> N'CANCELLED'
GROUP BY al.airline_code, t.class_code, t.age_category_code;
SET STATISTICS XML OFF;
GO

/*==============================================================================
  Summary medians
==============================================================================*/
PRINT N'=== MEDIAN SUMMARY (perf scale) ===';
;WITH ranked AS (
    SELECT phase, cache, metric, elapsed_ms,
           ROW_NUMBER() OVER (PARTITION BY phase, cache, metric ORDER BY elapsed_ms) AS rn,
           COUNT(*) OVER (PARTITION BY phase, cache, metric) AS c
    FROM #timing_c
    WHERE run_no BETWEEN 1 AND 5
),
med AS (
    SELECT phase, cache, metric,
           AVG(1.0 * elapsed_ms) AS median_ms
    FROM ranked
    WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
    GROUP BY phase, cache, metric
)
SELECT phase, cache, metric, CAST(median_ms AS DECIMAL(12, 1)) AS median_ms
FROM med
ORDER BY metric, cache, phase;
GO

/* Score wide queries (COLD median): lower is better */
PRINT N'=== RECOMMENDATION SCORE (wide queries, COLD median; lower better) ===';
;WITH ranked AS (
    SELECT phase, metric, elapsed_ms,
           ROW_NUMBER() OVER (PARTITION BY phase, metric ORDER BY elapsed_ms) AS rn,
           COUNT(*) OVER (PARTITION BY phase, metric) AS c
    FROM #timing_c
    WHERE cache = 'COLD' AND run_no BETWEEN 1 AND 5
      AND metric IN ('custom_rev', 'q15_revenue', 'q34_um')
),
med AS (
    SELECT phase, metric, AVG(1.0 * elapsed_ms) AS median_ms
    FROM ranked
    WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
    GROUP BY phase, metric
),
tot AS (
    SELECT phase, SUM(median_ms) AS wide_sum_ms
    FROM med
    GROUP BY phase
)
SELECT phase, CAST(wide_sum_ms AS DECIMAL(12, 1)) AS wide_sum_cold_ms
FROM tot
ORDER BY wide_sum_ms;
GO

DECLARE @score_ncci FLOAT;
DECLARE @score_row FLOAT;
DECLARE @score_base FLOAT;

;WITH ranked AS (
    SELECT phase, metric, elapsed_ms,
           ROW_NUMBER() OVER (PARTITION BY phase, metric ORDER BY elapsed_ms) AS rn,
           COUNT(*) OVER (PARTITION BY phase, metric) AS c
    FROM #timing_c
    WHERE cache = 'COLD' AND run_no BETWEEN 1 AND 5
      AND metric IN ('custom_rev', 'q15_revenue', 'q34_um')
),
med AS (
    SELECT phase, metric, AVG(1.0 * elapsed_ms) AS median_ms
    FROM ranked
    WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
    GROUP BY phase, metric
)
SELECT
    @score_base = SUM(CASE WHEN phase = 'BASE' THEN median_ms ELSE 0 END),
    @score_ncci = SUM(CASE WHEN phase = 'NCCI' THEN median_ms ELSE 0 END),
    @score_row  = SUM(CASE WHEN phase = 'ROW'  THEN median_ms ELSE 0 END)
FROM med;

DECLARE @pick VARCHAR(10) =
    CASE
        WHEN @score_ncci <= @score_row AND @score_ncci < @score_base * 0.95
            THEN 'NCCI'
        WHEN @score_row < @score_ncci AND @score_row < @score_base * 0.95
            THEN 'ROW'
        WHEN @score_ncci <= @score_row THEN 'NCCI'
        ELSE 'ROW'
    END;

PRINT CONCAT(
    N'SCORES cold wide-sum ms: BASE=', @score_base,
    N' NCCI=', @score_ncci,
    N' ROW=', @score_row,
    N' → PICK=', @pick);

/* Write medians (perf.TICKET) */
;WITH ranked AS (
    SELECT phase, elapsed_ms,
           ROW_NUMBER() OVER (PARTITION BY phase ORDER BY elapsed_ms) AS rn,
           COUNT(*) OVER (PARTITION BY phase) AS c
    FROM #timing_c
    WHERE cache = 'WRITE' AND metric = 'write_5k_update'
      AND phase IN ('BASE', 'NCCI', 'ROW')
      AND run_no BETWEEN 1 AND 5
),
med AS (
    SELECT phase, CAST(AVG(1.0 * elapsed_ms) AS DECIMAL(12, 1)) AS median_ms
    FROM ranked
    WHERE rn IN ((c + 1) / 2, (c + 2) / 2)
    GROUP BY phase
)
SELECT phase, median_ms AS write_5k_median_ms
FROM med
ORDER BY CASE phase WHEN 'BASE' THEN 1 WHEN 'NCCI' THEN 2 ELSE 3 END;

DECLARE @w_base FLOAT = (SELECT AVG(1.0 * elapsed_ms) FROM (
    SELECT elapsed_ms, ROW_NUMBER() OVER (ORDER BY elapsed_ms) rn, COUNT(*) OVER () c
    FROM #timing_c WHERE phase='BASE' AND cache='WRITE' AND metric='write_5k_update' AND run_no BETWEEN 1 AND 5
) x WHERE rn IN ((c+1)/2,(c+2)/2));
DECLARE @w_ncci FLOAT = (SELECT AVG(1.0 * elapsed_ms) FROM (
    SELECT elapsed_ms, ROW_NUMBER() OVER (ORDER BY elapsed_ms) rn, COUNT(*) OVER () c
    FROM #timing_c WHERE phase='NCCI' AND cache='WRITE' AND metric='write_5k_update' AND run_no BETWEEN 1 AND 5
) x WHERE rn IN ((c+1)/2,(c+2)/2));
DECLARE @w_row FLOAT = (SELECT AVG(1.0 * elapsed_ms) FROM (
    SELECT elapsed_ms, ROW_NUMBER() OVER (ORDER BY elapsed_ms) rn, COUNT(*) OVER () c
    FROM #timing_c WHERE phase='ROW' AND cache='WRITE' AND metric='write_5k_update' AND run_no BETWEEN 1 AND 5
) x WHERE rn IN ((c+1)/2,(c+2)/2));

PRINT CONCAT(
    N'WRITE perf 5k updates median_ms: BASE=', @w_base,
    N' NCCI=', @w_ncci,
    N' ROW=', @w_row,
    N' | vs BASE: NCCI ',
    CASE WHEN @w_base > 0 THEN CONCAT(CAST(ROUND(100.0 * (@w_ncci - @w_base) / @w_base, 0) AS VARCHAR(12)), N'%') ELSE N'n/a' END,
    N' ROW ',
    CASE WHEN @w_base > 0 THEN CONCAT(CAST(ROUND(100.0 * (@w_row - @w_base) / @w_base, 0) AS VARCHAR(12)), N'%') ELSE N'n/a' END);

IF OBJECT_ID(N'tempdb..#pick') IS NOT NULL DROP TABLE #pick;
SELECT @pick AS pick INTO #pick;
GO

/*==============================================================================
  Apply recommendation on dbo (dbo data untouched; indexes only)
==============================================================================*/
PRINT N'=== Apply recommendation on dbo.TICKET ===';
DECLARE @pick VARCHAR(10) = (SELECT pick FROM #pick);

/* Remove both reporting indexes first */
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'NCCI_TICKET_reporting' AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX NCCI_TICKET_reporting ON dbo.TICKET;

IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_TICKET_reporting_row' AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX IX_TICKET_reporting_row ON dbo.TICKET;

PRINT N'=== dbo write overhead BASE (no reporting index) ===';
EXEC #write_5k_probe 'DBO_BASE', N'dbo.TICKET';

IF @pick = 'NCCI'
BEGIN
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
    PRINT N'RECOMMENDATION APPLIED: keep NCCI_TICKET_reporting on dbo (reporting / wide aggregates; not for narrow lookups).';
END
ELSE
BEGIN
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
    PRINT N'RECOMMENDATION APPLIED: IX_TICKET_reporting_row on dbo (rowstore covering; no NCCI).';
END;

PRINT N'=== dbo write overhead AFTER applied reporting index ===';
EXEC #write_5k_probe 'DBO_APPLIED', N'dbo.TICKET';
GO

/* Drop perf */
IF EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'perf')
BEGIN
    DROP TABLE IF EXISTS perf.TICKET;
    DROP SCHEMA perf;
END;
GO

PRINT N'04_optimization.sql: DONE. Schema perf dropped; dbo reporting index matches recommendation.';
PRINT N'Trade-off: NCCI = batch/columnar for wide scans, write amplification on OLTP updates; rowstore covering = predictable seeks/scans in row mode, better for mixed/narrow; neither replaces Member A lookup cov.';
GO
