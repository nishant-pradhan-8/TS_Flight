/*
================================================================================
  TSI_DB — 05_master_data.sql
  Geography, airlines, aircraft, flights, flight meals, customers, passengers.
  Deterministic. Uses real IATA city/airport codes; airlines are FICTIONAL.
  Time zone convention: all DATETIMEOFFSET values use +08:00 (Singapore) unless
  a city-specific offset is required for arrival after departure consistency.
  See README for timezone notes.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

/* Clear master+downstream (keep reference lookups from 04) */
DELETE FROM dbo.CREDIT_USAGE;
DELETE FROM dbo.CREDIT_ENTRY;
DELETE FROM dbo.CANCELLATION;
DELETE FROM dbo.RESCHEDULE_LOG;
DELETE FROM dbo.PAYMENT;
DELETE FROM dbo.TICKET;
DELETE FROM dbo.BOOKING;
DELETE FROM dbo.SCHEDULED_FLIGHT_FARE;
DELETE FROM dbo.FLIGHT_MEAL;
DELETE FROM dbo.SCHEDULED_FLIGHT;
DELETE FROM dbo.FLIGHT;
DELETE FROM dbo.AIRCRAFT_CLASS_CAPACITY;
DELETE FROM dbo.AIRPORT;
DELETE FROM dbo.CREDIT_ACCOUNT;
DELETE FROM dbo.AIRCRAFT;
DELETE FROM dbo.AIRLINE_CLASS_POLICY;
DELETE FROM dbo.CITY;
DELETE FROM dbo.PASSENGER;
DELETE FROM dbo.CUSTOMER;
DELETE FROM dbo.AIRLINE;
DELETE FROM dbo.COUNTRY;

/*
  Fresh tables (run_all from 02): RESEED 1 ⇒ first insert gets identity 1.
  (RESEED 0 on a never-used table would insert 0 and break flight/aircraft joins.)
  Downstream scripts assume 1-based airline/flight/customer/passenger ids.
*/
DBCC CHECKIDENT ('dbo.COUNTRY', RESEED, 1);
DBCC CHECKIDENT ('dbo.AIRLINE', RESEED, 1);
DBCC CHECKIDENT ('dbo.CUSTOMER', RESEED, 1);
DBCC CHECKIDENT ('dbo.PASSENGER', RESEED, 1);
DBCC CHECKIDENT ('dbo.FLIGHT', RESEED, 1);
GO

/*============================================================================
  COUNTRY + CITY + AIRPORT
  10 countries, 14 cities. Some countries have >1 city so country vs flight
  counts diverge. Tokyo uses metropolitan city code TYO with NRT and HND.
  London uses LON with LHR. Jakarta uses JKT with CGK.
  Country FKs resolved by name (not hardcoded identity values).
============================================================================*/
INSERT INTO dbo.COUNTRY (country_name) VALUES
    ('Singapore'),
    ('Malaysia'),
    ('Thailand'),
    ('Indonesia'),
    ('Japan'),
    ('Australia'),
    ('United Kingdom'),
    ('United Arab Emirates'),
    ('India'),
    ('Hong Kong');
GO

INSERT INTO dbo.CITY (city_code, city_name, country_id)
SELECT v.city_code, v.city_name, c.country_id
FROM (VALUES
    ('SIN', 'Singapore',            'Singapore'),
    ('KUL', 'Kuala Lumpur',         'Malaysia'),
    ('PEN', 'Penang',               'Malaysia'),
    ('BKK', 'Bangkok',              'Thailand'),
    ('JKT', 'Jakarta',              'Indonesia'),
    ('DPS', 'Denpasar',             'Indonesia'),
    ('TYO', 'Tokyo',                'Japan'),
    ('SYD', 'Sydney',               'Australia'),
    ('MEL', 'Melbourne',            'Australia'),
    ('LON', 'London',               'United Kingdom'),
    ('DXB', 'Dubai',                'United Arab Emirates'),
    ('DEL', 'Delhi',                'India'),
    ('BOM', 'Mumbai',               'India'),
    ('HKG', 'Hong Kong',            'Hong Kong')
) v(city_code, city_name, country_name)
INNER JOIN dbo.COUNTRY c ON c.country_name = v.country_name;
GO

INSERT INTO dbo.AIRPORT (airport_code, airport_name, city_code) VALUES
    ('SIN', 'Singapore Changi Airport',              'SIN'),
    ('KUL', 'Kuala Lumpur International Airport',    'KUL'),
    ('PEN', 'Penang International Airport',          'PEN'),
    ('BKK', 'Suvarnabhumi Airport',                  'BKK'),
    ('CGK', 'Soekarno-Hatta International Airport',  'JKT'),
    ('DPS', 'Ngurah Rai International Airport',      'DPS'),
    ('NRT', 'Narita International Airport',          'TYO'),
    ('HND', 'Tokyo Haneda Airport',                  'TYO'),
    ('SYD', 'Sydney Kingsford Smith Airport',        'SYD'),
    ('MEL', 'Melbourne Airport',                     'MEL'),
    ('LHR', 'London Heathrow Airport',               'LON'),
    ('DXB', 'Dubai International Airport',           'DXB'),
    ('DEL', 'Indira Gandhi International Airport',   'DEL'),
    ('BOM', 'Chhatrapati Shivaji Maharaj Airport',   'BOM'),
    ('HKG', 'Hong Kong International Airport',       'HKG');
GO

/*============================================================================
  AIRLINES (FICTIONAL — illustrative policies only)
  - Meridian Air (MDA): cap 10, UM yes, wheelchair yes
  - Coral Skies (CSK): cap 8, UM yes, wheelchair no
  - Pacific Nest (PNE): no cap, UM yes, wheelchair yes
  - Equator Wings (EQW): cap 15, UM no, wheelchair yes
  - Harbour Jet (HBJ): cap 12, UM no, wheelchair no
============================================================================*/
INSERT INTO dbo.AIRLINE (
    airline_code, airline_name, max_pax_per_booking,
    child_fare_pct, senior_fare_pct, infant_lap_fare_pct,
    offers_um_service, um_fee, offers_wheelchair, extra_baggage_price_per_kg
) VALUES
    ('MDA', 'Meridian Air (Fictional)',   10,   75.00, 80.00, 10.00, 1, 85.00,  1, 12.00),
    ('CSK', 'Coral Skies (Fictional)',     8,   70.00, 85.00, 12.00, 1, 95.00,  0, 10.50),
    ('PNE', 'Pacific Nest (Fictional)', NULL,  80.00, 75.00, 11.00, 1, 75.00,  1, 14.00),
    ('EQW', 'Equator Wings (Fictional)',  15,   65.00, 90.00, 15.00, 0, NULL,   1, 11.00),
    ('HBJ', 'Harbour Jet (Fictional)',    12,   72.00, 78.00, 13.50, 0, NULL,   0, 13.00);
GO

/* AIRLINE_CLASS_POLICY — every airline x class; First > Business > Economy */
INSERT INTO dbo.AIRLINE_CLASS_POLICY (airline_id, class_code, free_baggage_kg, reschedule_fee)
SELECT a.airline_id, c.class_code,
       CASE c.class_code WHEN 'F' THEN 40.0 WHEN 'B' THEN 30.0 ELSE 20.0 END
         + (a.airline_id * 0.5),
       CASE c.class_code WHEN 'F' THEN 50.00 WHEN 'B' THEN 80.00 ELSE 120.00 END
         + (a.airline_id * 5.00)
FROM dbo.AIRLINE a
CROSS JOIN dbo.TRAVEL_CLASS c;
GO

/*============================================================================
  AIRCRAFT — 3–4 per airline; mixed class configurations
============================================================================*/
INSERT INTO dbo.AIRCRAFT (aircraft_code, airline_id, model_name)
SELECT v.aircraft_code, a.airline_id, v.model_name
FROM (VALUES
    ('MDA-A320', 'MDA', 'Meridian Narrowbody A'),
    ('MDA-B738', 'MDA', 'Meridian Narrowbody B'),
    ('MDA-A330', 'MDA', 'Meridian Widebody A'),
    ('MDA-B787', 'MDA', 'Meridian Widebody B'),
    ('CSK-E190', 'CSK', 'Coral Regional Jet'),
    ('CSK-A321', 'CSK', 'Coral Narrowbody'),
    ('CSK-B77W', 'CSK', 'Coral Widebody'),
    ('PNE-A319', 'PNE', 'Nest Compact'),
    ('PNE-A320', 'PNE', 'Nest Standard'),
    ('PNE-B788', 'PNE', 'Nest Longhaul'),
    ('PNE-A359', 'PNE', 'Nest Flagship'),
    ('EQW-B737', 'EQW', 'Equator Classic'),
    ('EQW-A321', 'EQW', 'Equator Stretch'),
    ('EQW-B789', 'EQW', 'Equator Longhaul'),
    ('HBJ-E175', 'HBJ', 'Harbour Regional'),
    ('HBJ-A320', 'HBJ', 'Harbour Mainline'),
    ('HBJ-B738', 'HBJ', 'Harbour Workhorse'),
    ('HBJ-A330', 'HBJ', 'Harbour Widebody')
) v(aircraft_code, airline_code, model_name)
INNER JOIN dbo.AIRLINE a ON a.airline_code = v.airline_code;
GO

INSERT INTO dbo.AIRCRAFT_CLASS_CAPACITY (aircraft_code, class_code, seat_capacity) VALUES
    /* Full 3-class */
    ('MDA-A330', 'F', 10), ('MDA-A330', 'B', 28), ('MDA-A330', 'E', 120),
    ('MDA-B787', 'F', 8),  ('MDA-B787', 'B', 32), ('MDA-B787', 'E', 140),
    ('CSK-B77W', 'F', 12), ('CSK-B77W', 'B', 40), ('CSK-B77W', 'E', 160),
    ('PNE-B788', 'F', 8),  ('PNE-B788', 'B', 30), ('PNE-B788', 'E', 130),
    ('PNE-A359', 'F', 12), ('PNE-A359', 'B', 36), ('PNE-A359', 'E', 150),
    ('EQW-B789', 'F', 10), ('EQW-B789', 'B', 34), ('EQW-B789', 'E', 145),
    ('HBJ-A330', 'F', 8),  ('HBJ-A330', 'B', 26), ('HBJ-A330', 'E', 125),
    /* Business + Economy */
    ('MDA-A320', 'B', 20), ('MDA-A320', 'E', 140),
    ('MDA-B738', 'B', 24), ('MDA-B738', 'E', 150),
    ('CSK-A321', 'B', 22), ('CSK-A321', 'E', 160),
    ('PNE-A320', 'B', 20), ('PNE-A320', 'E', 145),
    ('EQW-A321', 'B', 24), ('EQW-A321', 'E', 155),
    ('HBJ-A320', 'B', 18), ('HBJ-A320', 'E', 140),
    ('HBJ-B738', 'B', 22), ('HBJ-B738', 'E', 148),
    /* Economy only / regional */
    ('CSK-E190', 'E', 96),
    ('PNE-A319', 'E', 110),
    ('EQW-B737', 'E', 160),
    ('HBJ-E175', 'E', 80);
GO

/*============================================================================
  FLIGHTS — ~50 recurring routes across 5 airlines.
  Duration bands encoded in a helper table variable via minutes for meal matching.
  Several routes served by 2+ airlines; short (<2h), medium (2–5h), long (>5h).
============================================================================*/
DECLARE @Flights TABLE (
    airline_code VARCHAR(3),
    flight_number VARCHAR(8),
    origin CHAR(3),
    dest CHAR(3),
    duration_min INT
);

INSERT INTO @Flights VALUES
    ('MDA','MDA101','SIN','KUL',75),('MDA','MDA102','KUL','SIN',75),
    ('CSK','CSK201','SIN','KUL',80),('CSK','CSK202','KUL','SIN',80),
    ('EQW','EQW401','SIN','PEN',90),('EQW','EQW402','PEN','SIN',90),
    ('HBJ','HBJ501','SIN','KUL',70),('HBJ','HBJ502','KUL','SIN',70),
    ('PNE','PNE301','BKK','KUL',100),('PNE','PNE302','KUL','BKK',100),
    ('MDA','MDA111','SIN','BKK',150),('MDA','MDA112','BKK','SIN',150),
    ('MDA','MDA113','SIN','CGK',110),('MDA','MDA114','CGK','SIN',110),
    ('CSK','CSK211','SIN','BKK',155),('CSK','CSK212','BKK','SIN',155),
    ('CSK','CSK213','SIN','DPS',210),('CSK','CSK214','DPS','SIN',210),
    ('PNE','PNE311','SIN','HKG',240),('PNE','PNE312','HKG','SIN',240),
    ('PNE','PNE313','SIN','DEL',330),('PNE','PNE314','DEL','SIN',330),
    ('EQW','EQW411','SIN','BKK',160),('EQW','EQW412','BKK','SIN',160),
    ('EQW','EQW413','SIN','CGK',105),('EQW','EQW414','CGK','SIN',105),
    ('HBJ','HBJ511','SIN','BKK',145),('HBJ','HBJ512','BKK','SIN',145),
    ('HBJ','HBJ513','SIN','HKG',235),('HBJ','HBJ514','HKG','SIN',235),
    ('MDA','MDA121','SIN','HKG',230),('MDA','MDA122','HKG','SIN',230),
    ('CSK','CSK221','KUL','BKK',120),('CSK','CSK222','BKK','KUL',120),
    ('EQW','EQW421','SIN','DPS',200),('EQW','EQW422','DPS','SIN',200),
    ('MDA','MDA131','SIN','NRT',420),('MDA','MDA132','NRT','SIN',420),
    ('MDA','MDA133','SIN','SYD',480),('MDA','MDA134','SYD','SIN',480),
    ('CSK','CSK231','SIN','HND',400),('CSK','CSK232','HND','SIN',400),
    ('CSK','CSK233','SIN','MEL',450),('CSK','CSK234','MEL','SIN',450),
    ('PNE','PNE321','SIN','LHR',780),('PNE','PNE322','LHR','SIN',780),
    ('PNE','PNE323','SIN','DXB',420),('PNE','PNE324','DXB','SIN',420),
    ('PNE','PNE325','SIN','SYD',470),('PNE','PNE326','SYD','SIN',470),
    ('EQW','EQW431','SIN','BOM',300),('EQW','EQW432','BOM','SIN',300),
    ('EQW','EQW433','SIN','DXB',410),('EQW','EQW434','DXB','SIN',410),
    ('HBJ','HBJ521','SIN','NRT',430),('HBJ','HBJ522','NRT','SIN',430),
    ('HBJ','HBJ523','SIN','MEL',460),('HBJ','HBJ524','MEL','SIN',460),
    ('MDA','MDA141','SIN','MEL',455),('MDA','MDA142','MEL','SIN',455),
    ('HBJ','HBJ531','KUL','HKG',250),('HBJ','HBJ532','HKG','KUL',250);

INSERT INTO dbo.FLIGHT (airline_id, flight_number, origin_airport_code, destination_airport_code)
SELECT a.airline_id, src.flight_number, src.origin, src.dest
FROM @Flights src
INNER JOIN dbo.AIRLINE a ON a.airline_code = src.airline_code;

/*
  FLIGHT_MEAL — meals by planned block time from @Flights (script-local only).
  Duration is NOT stored on FLIGHT (A6): SCHEDULED_FLIGHT arrival−departure is the
  source of truth after 06 runs. Drop leftover helper from earlier builds if present.
*/
IF OBJECT_ID(N'dbo._FLIGHT_DURATION', N'U') IS NOT NULL DROP TABLE dbo._FLIGHT_DURATION;

DECLARE @UnusedVeg INT = (SELECT meal_id FROM dbo.MEAL WHERE meal_name = 'Unused Veg Sampler');
DECLARE @UnusedSea INT = (SELECT meal_id FROM dbo.MEAL WHERE meal_name = 'Unused Seafood Sampler');

/* Refreshment flights (<120): light options only */
INSERT INTO dbo.FLIGHT_MEAL (flight_id, meal_id)
SELECT f.flight_id, m.meal_id
FROM dbo.FLIGHT f
INNER JOIN @Flights src ON src.flight_number = f.flight_number
CROSS JOIN dbo.MEAL m
WHERE src.duration_min < 120
  AND m.meal_name IN ('Spinach and Cheese Wrap', 'Garden Vegetable Pasta');

/* Single meal (120–299) */
INSERT INTO dbo.FLIGHT_MEAL (flight_id, meal_id)
SELECT f.flight_id, m.meal_id
FROM dbo.FLIGHT f
INNER JOIN @Flights src ON src.flight_number = f.flight_number
CROSS JOIN dbo.MEAL m
WHERE src.duration_min >= 120 AND src.duration_min < 300
  AND m.meal_name IN (
      'Garden Vegetable Pasta','Tofu Stir Fry','Grilled Chicken Breast',
      'Seared Salmon Fillet','Kids Mac and Cheese'
  );

/* Multi meal (>=300); never offer the two unused sampler meals */
INSERT INTO dbo.FLIGHT_MEAL (flight_id, meal_id)
SELECT f.flight_id, m.meal_id
FROM dbo.FLIGHT f
INNER JOIN @Flights src ON src.flight_number = f.flight_number
CROSS JOIN dbo.MEAL m
WHERE src.duration_min >= 300
  AND m.meal_id NOT IN (@UnusedVeg, @UnusedSea);

DELETE FROM dbo.FLIGHT_MEAL
WHERE meal_id IN (@UnusedVeg, @UnusedSea);
GO

/*============================================================================
  CUSTOMERS — 200 deterministic synthetic customers
============================================================================*/
;WITH N AS (
    SELECT TOP (200)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.CUSTOMER (full_name, email, phone, registered_at)
SELECT
    CONCAT(
        CASE n % 10
            WHEN 0 THEN 'Alex' WHEN 1 THEN 'Blake' WHEN 2 THEN 'Casey'
            WHEN 3 THEN 'Drew' WHEN 4 THEN 'Eden' WHEN 5 THEN 'Finley'
            WHEN 6 THEN 'Gray' WHEN 7 THEN 'Harper' WHEN 8 THEN 'Indigo'
            ELSE 'Jordan' END,
        ' ',
        CASE (n / 10) % 10
            WHEN 0 THEN 'Tan' WHEN 1 THEN 'Lim' WHEN 2 THEN 'Ng'
            WHEN 3 THEN 'Wong' WHEN 4 THEN 'Lee' WHEN 5 THEN 'Chen'
            WHEN 6 THEN 'Rahman' WHEN 7 THEN 'Singh' WHEN 8 THEN 'Patel'
            ELSE 'Nakamura' END
    ),
    CONCAT('customer', RIGHT(CONCAT('000', n), 3), '@tsi-test.example'),
    CONCAT('+65', 80000000 + n),
    DATEADD(DAY, -n, CAST('2026-01-01 10:00:00 +08:00' AS DATETIMEOFFSET(0)))
FROM N;
GO

/*============================================================================
  PASSENGERS — 2000 deterministic passengers with age-category edge DOBs
  relative to common flight dates. Edge ages vs 2026-06-15 and 2025-06-15:
  ages 1,2,7,11,12,13,16,17,18,64,65.
============================================================================*/
;WITH N AS (
    SELECT TOP (2000)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
),
Edge AS (
    /* First 22 rows are edge DOBs (11 edges x 2 reference years) */
    SELECT * FROM (VALUES
        (1,  CAST('2025-06-15' AS DATE)), /* age 1 on 2026-06-15 */
        (2,  CAST('2024-06-15' AS DATE)), /* age 2 */
        (3,  CAST('2019-06-15' AS DATE)), /* age 7 */
        (4,  CAST('2015-06-15' AS DATE)), /* age 11 */
        (5,  CAST('2014-06-15' AS DATE)), /* age 12 */
        (6,  CAST('2013-06-15' AS DATE)), /* age 13 */
        (7,  CAST('2010-06-15' AS DATE)), /* age 16 */
        (8,  CAST('2009-06-15' AS DATE)), /* age 17 */
        (9,  CAST('2008-06-15' AS DATE)), /* age 18 */
        (10, CAST('1962-06-15' AS DATE)), /* age 64 */
        (11, CAST('1961-06-15' AS DATE)), /* age 65 */
        (12, CAST('2024-06-15' AS DATE)), /* age 1 on 2025-06-15 */
        (13, CAST('2023-06-15' AS DATE)), /* age 2 on 2025 */
        (14, CAST('2018-06-15' AS DATE)), /* age 7 on 2025 */
        (15, CAST('2014-06-15' AS DATE)), /* age 11 on 2025 */
        (16, CAST('2013-06-15' AS DATE)), /* age 12 on 2025 */
        (17, CAST('2012-06-15' AS DATE)), /* age 13 on 2025 */
        (18, CAST('2009-06-15' AS DATE)), /* age 16 on 2025 */
        (19, CAST('2008-06-15' AS DATE)), /* age 17 on 2025 */
        (20, CAST('2007-06-15' AS DATE)), /* age 18 on 2025 */
        (21, CAST('1961-06-15' AS DATE)), /* age 64 on 2025 */
        (22, CAST('1960-06-15' AS DATE))  /* age 65 on 2025 */
    ) v(n, dob)
)
INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
SELECT
    CASE n % 12
        WHEN 0 THEN 'Ava' WHEN 1 THEN 'Ben' WHEN 2 THEN 'Cora'
        WHEN 3 THEN 'Dan' WHEN 4 THEN 'Ella' WHEN 5 THEN 'Finn'
        WHEN 6 THEN 'Gina' WHEN 7 THEN 'Hugo' WHEN 8 THEN 'Ivy'
        WHEN 9 THEN 'Jake' WHEN 10 THEN 'Kara' ELSE 'Leo' END,
    CASE (n / 12) % 10
        WHEN 0 THEN 'Ong' WHEN 1 THEN 'Koh' WHEN 2 THEN 'Goh'
        WHEN 3 THEN 'Yap' WHEN 4 THEN 'Teo' WHEN 5 THEN 'Chua'
        WHEN 6 THEN 'Ali' WHEN 7 THEN 'Das' WHEN 8 THEN 'Kim'
        ELSE 'Sato' END,
    COALESCE(
        (SELECT dob FROM Edge e WHERE e.n = N.n),
        DATEADD(DAY, -(ABS(CHECKSUM(n * 7919)) % 25000) - 400,
                CAST('2026-11-24' AS DATE))
    ),
    CONCAT('P', RIGHT(CONCAT('000000', n), 6), 'SG')
FROM N;
GO

/*============================================================================
  PASSENGERS (append) — grow pool to 25,000 for bulk realism (~2–4 tickets/pax).
  Existing rows/ids 1–2000 unchanged. Deterministic DOBs covering INF/CHD/ADT/SNR
  at every age band needed across 2025–2027 (infants 0–1, children 2–12).
============================================================================*/
;WITH N AS (
    SELECT TOP (23000)
           2000 + ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects a
    CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
SELECT
    CASE n % 14
        WHEN 0 THEN 'Mia' WHEN 1 THEN 'Noah' WHEN 2 THEN 'Zoe'
        WHEN 3 THEN 'Liam' WHEN 4 THEN 'Aria' WHEN 5 THEN 'Owen'
        WHEN 6 THEN 'Nora' WHEN 7 THEN 'Eli' WHEN 8 THEN 'Luna'
        WHEN 9 THEN 'Ryan' WHEN 10 THEN 'Maya' WHEN 11 THEN 'Kai'
        WHEN 12 THEN 'Ruby' ELSE 'Sam' END,
    CASE (n / 14) % 12
        WHEN 0 THEN 'Tan' WHEN 1 THEN 'Lim' WHEN 2 THEN 'Ng'
        WHEN 3 THEN 'Wong' WHEN 4 THEN 'Lee' WHEN 5 THEN 'Chen'
        WHEN 6 THEN 'Rahman' WHEN 7 THEN 'Singh' WHEN 8 THEN 'Patel'
        WHEN 9 THEN 'Nakamura' WHEN 10 THEN 'Park' ELSE 'Cruz' END,
    /* Bucket by n%100: INF 12%, CHD 18%, SNR 10%, ADT 60% — ages cover every year of age */
    CASE
        WHEN n % 100 < 6 THEN  /* INF age ~0 on mid-2025 / mid-2026 */
            DATEADD(MONTH, -((n / 100) % 11),
                    CASE WHEN (n / 7) % 2 = 0 THEN CAST('2025-06-15' AS DATE)
                         ELSE CAST('2026-06-15' AS DATE) END)
        WHEN n % 100 < 12 THEN /* INF age ~1 */
            DATEADD(MONTH, -12 - ((n / 100) % 11),
                    CASE WHEN (n / 7) % 2 = 0 THEN CAST('2025-06-15' AS DATE)
                         ELSE CAST('2026-06-15' AS DATE) END)
        WHEN n % 100 < 30 THEN /* CHD ages 2–12 (one of every age) */
            DATEADD(YEAR, - (2 + (n % 11)),
                    DATEADD(DAY, -((n / 11) % 28), CAST('2025-07-01' AS DATE)))
        WHEN n % 100 < 40 THEN /* SNR ages 65–90 */
            DATEADD(YEAR, - (65 + (n % 26)),
                    DATEADD(DAY, -((n / 3) % 200), CAST('2025-01-01' AS DATE)))
        ELSE /* ADT carers ages 18–64 */
            DATEADD(YEAR, - (18 + (n % 47)),
                    DATEADD(DAY, -((n / 5) % 300), CAST('2025-01-01' AS DATE)))
    END,
    CONCAT('P', RIGHT(CONCAT('000000', n), 6), 'SG')
FROM N
WHERE NOT EXISTS (
    SELECT 1 FROM dbo.PASSENGER p WHERE p.passport_number = CONCAT('P', RIGHT(CONCAT('000000', N.n), 6), 'SG')
);
GO

PRINT N'05_master_data.sql: master data loaded.';
SELECT
    (SELECT COUNT(*) FROM dbo.COUNTRY) AS countries,
    (SELECT COUNT(*) FROM dbo.CITY) AS cities,
    (SELECT COUNT(*) FROM dbo.AIRPORT) AS airports,
    (SELECT COUNT(*) FROM dbo.AIRLINE) AS airlines,
    (SELECT COUNT(*) FROM dbo.AIRCRAFT) AS aircraft,
    (SELECT COUNT(*) FROM dbo.FLIGHT) AS flights,
    (SELECT COUNT(*) FROM dbo.CUSTOMER) AS customers,
    (SELECT COUNT(*) FROM dbo.PASSENGER) AS passengers;
GO
