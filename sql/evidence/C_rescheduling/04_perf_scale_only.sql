/*
  SYNTHETIC scale test for Member C NCCI (schema perf, ~1M rows).
  Run separately if needed; also embedded in 04_optimization.sql.
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
GO

IF EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'perf')
BEGIN
    DROP TABLE IF EXISTS perf.TICKET;
    DROP SCHEMA perf;
END;
GO

CREATE SCHEMA perf;
GO

CREATE TABLE perf.TICKET (
    ticket_id              INT            NOT NULL,
    booking_id             INT            NOT NULL,
    passenger_id           INT            NOT NULL,
    scheduled_flight_id    INT            NOT NULL,
    class_code             CHAR(1)        NOT NULL,
    age_category_code      VARCHAR(3)     NOT NULL,
    status_code            VARCHAR(12)    NOT NULL,
    um_service_booked      BIT            NOT NULL,
    fare_paid              DECIMAL(10,2)  NOT NULL,
    um_fee_charged         DECIMAL(8,2)   NOT NULL,
    extra_baggage_charge   DECIMAL(8,2)   NOT NULL,
    original_departure_dt  DATETIMEOFFSET(0) NOT NULL
);
GO

DECLARE @base_cnt INT = (SELECT COUNT(*) FROM dbo.TICKET);
DECLARE @copies INT = CAST(CEILING(1000000.0 / NULLIF(@base_cnt, 0)) AS INT);
DECLARE @perf_rows INT;
;WITH n AS (
    SELECT TOP (@copies) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO perf.TICKET
SELECT
    t.ticket_id + n.n * 10000000,
    t.booking_id, t.passenger_id, t.scheduled_flight_id, t.class_code,
    t.age_category_code, t.status_code, t.um_service_booked, t.fare_paid,
    t.um_fee_charged, t.extra_baggage_charge, t.original_departure_dt
FROM dbo.TICKET AS t
CROSS JOIN n;
SET @perf_rows = (SELECT COUNT(*) FROM perf.TICKET);
PRINT CONCAT(N'SYNTHETIC perf.TICKET rows=', @perf_rows);
GO

IF OBJECT_ID(N'tempdb..#syn') IS NOT NULL DROP TABLE #syn;
CREATE TABLE #syn (phase VARCHAR(12), run_no INT, elapsed_ms INT);
GO

DECLARE @i INT = 1;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT class_code, age_category_code, status_code,
           SUM(fare_paid + um_fee_charged + extra_baggage_charge) AS revenue
    FROM perf.TICKET
    WHERE status_code <> N'CANCELLED'
    GROUP BY class_code, age_category_code, status_code;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #syn VALUES ('BEFORE', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;
GO

CREATE NONCLUSTERED COLUMNSTORE INDEX NCCI_perf_TICKET
ON perf.TICKET (
    booking_id, passenger_id, scheduled_flight_id, class_code, age_category_code,
    status_code, um_service_booked, fare_paid, um_fee_charged, extra_baggage_charge,
    original_departure_dt
);
GO

DECLARE @i INT = 1;
DECLARE @t0 DATETIME2(3);
DECLARE @t1 DATETIME2(3);
WHILE @i <= 5
BEGIN
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    SET @t0 = SYSUTCDATETIME();
    SELECT class_code, age_category_code, status_code,
           SUM(fare_paid + um_fee_charged + extra_baggage_charge) AS revenue
    FROM perf.TICKET
    WHERE status_code <> N'CANCELLED'
    GROUP BY class_code, age_category_code, status_code;
    SET @t1 = SYSUTCDATETIME();
    INSERT INTO #syn VALUES ('AFTER', @i, DATEDIFF(MILLISECOND, @t0, @t1));
    SET @i += 1;
END;

SELECT phase,
       MIN(elapsed_ms) AS min_ms,
       MAX(elapsed_ms) AS max_ms,
       (SELECT AVG(1.0 * elapsed_ms) FROM (
            SELECT elapsed_ms, ROW_NUMBER() OVER (ORDER BY elapsed_ms) rn, COUNT(*) OVER () c
            FROM #syn s2 WHERE s2.phase = s.phase
        ) x WHERE rn IN ((c + 1) / 2, (c + 2) / 2)) AS median_ms
FROM #syn s
GROUP BY phase
ORDER BY phase;
PRINT N'SYNTHETIC: labelled scale test (~1M rows in schema perf; dropped after).';
GO

DROP TABLE IF EXISTS perf.TICKET;
DROP SCHEMA perf;
GO
