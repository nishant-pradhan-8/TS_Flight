/*
================================================================================
  TSI_DB — 06_scheduled_flights_and_fares.sql
  Generate SCHEDULED_FLIGHT + SCHEDULED_FLIGHT_FARE for:
    (a) all of calendar year 2025
    (b) 2026-01-01 .. 2026-11-24 (past relative to as-of)
    (c) 2026-12-01 .. 2027-12-31 (future demos)
  Algorithm:
    - Each flight flies on a fixed weekday pattern derived from flight_id.
    - Frequency is unequal by airline (airline_id 1 most frequent … 5 least).
    - Aircraft chosen from the same airline via modular assignment + hour offset
      so the same aircraft is never double-booked at overlapping times.
    - Fares: one row per class the aircraft has; First > Business > Economy;
      base rises with route duration.
  All timestamps use +08:00.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

DELETE FROM dbo.CREDIT_USAGE;
DELETE FROM dbo.CREDIT_ENTRY;
DELETE FROM dbo.CANCELLATION;
DELETE FROM dbo.RESCHEDULE_LOG;
DELETE FROM dbo.PAYMENT;
DELETE FROM dbo.TICKET;
DELETE FROM dbo.BOOKING;
DELETE FROM dbo.SCHEDULED_FLIGHT_FARE;
DELETE FROM dbo.SCHEDULED_FLIGHT;

DBCC CHECKIDENT ('dbo.SCHEDULED_FLIGHT', RESEED, 1);
GO

/* Aircraft roster numbered per airline */
IF OBJECT_ID(N'tempdb..#Ac') IS NOT NULL DROP TABLE #Ac;
SELECT
    a.aircraft_code,
    a.airline_id,
    ROW_NUMBER() OVER (PARTITION BY a.airline_id ORDER BY a.aircraft_code) AS ac_rn,
    COUNT(*) OVER (PARTITION BY a.airline_id) AS ac_cnt
INTO #Ac
FROM dbo.AIRCRAFT a;

/* Calendar days spanning all windows */
IF OBJECT_ID(N'tempdb..#Days') IS NOT NULL DROP TABLE #Days;
;WITH N AS (
    SELECT TOP (1100)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
SELECT CAST(DATEADD(DAY, n, '2025-01-01') AS DATE) AS d,
       DATEPART(WEEKDAY, DATEADD(DAY, n, '2025-01-01')) AS dow,
       n AS day_index
INTO #Days
FROM N
WHERE DATEADD(DAY, n, '2025-01-01') <= '2027-12-31'
  AND (
        DATEADD(DAY, n, '2025-01-01') BETWEEN '2025-01-01' AND '2025-12-31'
     OR DATEADD(DAY, n, '2025-01-01') BETWEEN '2026-01-01' AND '2026-11-24'
     OR DATEADD(DAY, n, '2025-01-01') BETWEEN '2026-12-01' AND '2027-12-31'
  );

/*
  Planned block minutes are script-local generation input only (not a table).
  After insert, duration is derived as DATEDIFF(MINUTE, departure_dt, arrival_dt) — A6.
*/
DECLARE @FlightDur TABLE (flight_number VARCHAR(8) PRIMARY KEY, duration_min INT NOT NULL);
INSERT INTO @FlightDur (flight_number, duration_min) VALUES
    ('MDA101',75),('MDA102',75),('CSK201',80),('CSK202',80),
    ('EQW401',90),('EQW402',90),('HBJ501',70),('HBJ502',70),
    ('PNE301',100),('PNE302',100),
    ('MDA111',150),('MDA112',150),('MDA113',110),('MDA114',110),
    ('CSK211',155),('CSK212',155),('CSK213',210),('CSK214',210),
    ('PNE311',240),('PNE312',240),('PNE313',330),('PNE314',330),
    ('EQW411',160),('EQW412',160),('EQW413',105),('EQW414',105),
    ('HBJ511',145),('HBJ512',145),('HBJ513',235),('HBJ514',235),
    ('MDA121',230),('MDA122',230),('CSK221',120),('CSK222',120),
    ('EQW421',200),('EQW422',200),
    ('MDA131',420),('MDA132',420),('MDA133',480),('MDA134',480),
    ('CSK231',400),('CSK232',400),('CSK233',450),('CSK234',450),
    ('PNE321',780),('PNE322',780),('PNE323',420),('PNE324',420),
    ('PNE325',470),('PNE326',470),
    ('EQW431',300),('EQW432',300),('EQW433',410),('EQW434',410),
    ('HBJ521',430),('HBJ522',430),('HBJ523',460),('HBJ524',460),
    ('MDA141',455),('MDA142',455),('HBJ531',250),('HBJ532',250);

IF OBJECT_ID(N'tempdb..#Cand') IS NOT NULL DROP TABLE #Cand;

SELECT
    f.flight_id,
    f.airline_id,
    fd.duration_min,
    ac.aircraft_code,
    ac.ac_rn,
    d.d AS dep_date,
    DATEADD(MINUTE,
            (6 + ((f.flight_id + ac.ac_rn * 3) % 14)) * 60
              + ((f.flight_id * 7) % 60),
            CAST(d.d AS DATETIME)) AS dep_local,
    fd.duration_min AS dur
INTO #Cand
FROM dbo.FLIGHT f
INNER JOIN @FlightDur fd ON fd.flight_number = f.flight_number
INNER JOIN #Ac ac ON ac.airline_id = f.airline_id
               AND ac.ac_rn = ((f.flight_id - 1) % ac.ac_cnt) + 1
INNER JOIN #Days d ON 1 = 1
WHERE
    d.dow = ((f.flight_id - 1) % 7) + 1
    AND (d.day_index + f.flight_id) % (
            CASE f.airline_id
                WHEN 1 THEN 2
                WHEN 2 THEN 3
                WHEN 3 THEN 3
                WHEN 4 THEN 4
                ELSE 5
            END
        ) = 0;


/* Build DATETIMEOFFSET and insert */
INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
SELECT
    c.flight_id,
    c.aircraft_code,
    TODATETIMEOFFSET(c.dep_local, '+08:00'),
    TODATETIMEOFFSET(DATEADD(MINUTE, c.dur, c.dep_local), '+08:00')
FROM #Cand c
WHERE NOT EXISTS (
    /* Safety: skip if this aircraft already has an overlapping candidate
       (same aircraft, overlapping [dep, arr]). Rare with our spacing. */
    SELECT 1
    FROM #Cand x
    WHERE x.aircraft_code = c.aircraft_code
      AND x.flight_id < c.flight_id
      AND x.dep_local < DATEADD(MINUTE, c.dur + 60, c.dep_local)
      AND DATEADD(MINUTE, x.dur + 60, x.dep_local) > c.dep_local
);
GO

/* Fares: duration derived from scheduled departure/arrival (A6), not a stored column */
INSERT INTO dbo.SCHEDULED_FLIGHT_FARE (scheduled_flight_id, class_code, base_adult_fare)
SELECT
    sf.scheduled_flight_id,
    acc.class_code,
    CAST(
        ROUND(
            (80.00 + DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) * 0.35)
            * CASE acc.class_code WHEN 'F' THEN 3.2 WHEN 'B' THEN 1.9 ELSE 1.0 END
            * (1.00 + (f.airline_id * 0.02)),
            2
        ) AS DECIMAL(10,2)
    )
FROM dbo.SCHEDULED_FLIGHT sf
INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code = sf.aircraft_code;
GO

PRINT N'06_scheduled_flights_and_fares.sql: schedule and fares loaded.';
SELECT
    (SELECT COUNT(*) FROM dbo.SCHEDULED_FLIGHT) AS scheduled_flights,
    (SELECT COUNT(*) FROM dbo.SCHEDULED_FLIGHT_FARE) AS fares,
    (SELECT COUNT(*) FROM dbo.SCHEDULED_FLIGHT sf
        INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        WHERE YEAR(sf.departure_dt) = 2025) AS sf_2025,
    (SELECT COUNT(DISTINCT f.airline_id) FROM dbo.SCHEDULED_FLIGHT sf
        INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        WHERE YEAR(sf.departure_dt) = 2025) AS airlines_in_2025;
GO
