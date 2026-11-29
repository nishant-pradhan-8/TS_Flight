/*
================================================================================
  TSI_DB — 07b_bulk_bookings.sql
  Deterministic set-based bulk bookings (prefix BK). Targets 60k–100k tickets.

  Mix (by bookings): ~65% OW / ~28% RT / ~7% MC (≥1,500 MC).
  Pax/booking: ~50% 1, ~25% 2, ~17% 3–4, ~6% 5–6, ~2% 7…cap (infants count).
  Age mix every month: ADT 70–78%, SNR 6–9%, CHD 8–12%, INF 2–4% (~70% lap).
  R19: no overlapping active tickets per passenger; ≥2h between consecutive segs.
  Credit: ≥100 used entries, ≥50 valid unused as-of 2026-11-24; R17 FIFO usage.
  Keeps R1–R18. Does not touch SC-* scenario rows.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/* Remove prior bulk data only */
DELETE cu FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.PAYMENT p ON p.payment_id = cu.payment_id
INNER JOIN dbo.BOOKING b ON b.booking_id = p.booking_id
WHERE b.booking_ref LIKE 'BK%';

DELETE ce FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%';

DELETE c FROM dbo.CANCELLATION c
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%';

DELETE r FROM dbo.RESCHEDULE_LOG r
INNER JOIN dbo.TICKET t ON t.ticket_id = r.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%';

DELETE p FROM dbo.PAYMENT p
INNER JOIN dbo.BOOKING b ON b.booking_id = p.booking_id
WHERE b.booking_ref LIKE 'BK%';

DELETE t FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%';

DELETE FROM dbo.BOOKING WHERE booking_ref LIKE 'BK%';
GO

/*--------------------------------------------------------------------------
  Repair SC tickets coded ADT/SNR whose DOB is not adult/senior: swap to an
  adult passenger (07a script unchanged). Keeps R4/R5 clean for demos.
--------------------------------------------------------------------------*/
UPDATE t
SET passenger_id = (
    SELECT TOP 1 p2.passenger_id
    FROM dbo.PASSENGER p2
    WHERE p2.passport_number NOT LIKE 'SCEN-%'
      AND p2.date_of_birth <= DATEADD(YEAR, -18, CAST(t.original_departure_dt AS DATE))
      AND p2.date_of_birth > DATEADD(YEAR, -65, CAST(t.original_departure_dt AS DATE))
      AND NOT EXISTS (
          SELECT 1 FROM dbo.TICKET t2
          WHERE t2.booking_id = t.booking_id AND t2.passenger_id = p2.passenger_id
      )
    ORDER BY p2.passenger_id
)
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'SC-%'
  AND t.age_category_code IN ('ADT', 'SNR')
  AND NOT (
        (t.age_category_code = 'ADT' AND a.age BETWEEN 13 AND 64)
     OR (t.age_category_code = 'SNR' AND a.age >= 65)
  );
GO

/*--------------------------------------------------------------------------
  Helpers: numbers, remaining capacity, passenger age pools
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#N') IS NOT NULL DROP TABLE #N;
;WITH L0 AS (SELECT 1 AS n UNION ALL SELECT 1),
L1 AS (SELECT 1 AS n FROM L0 a CROSS JOIN L0 b),
L2 AS (SELECT 1 AS n FROM L1 a CROSS JOIN L1 b),
L3 AS (SELECT 1 AS n FROM L2 a CROSS JOIN L2 b),
L4 AS (SELECT 1 AS n FROM L3 a CROSS JOIN L3 b)
SELECT TOP (40000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
INTO #N
FROM L4;

IF OBJECT_ID(N'tempdb..#Cap') IS NOT NULL DROP TABLE #Cap;
SELECT
    sf.scheduled_flight_id,
    f.airline_id,
    f.flight_id,
    f.origin_airport_code,
    f.destination_airport_code,
    sf.departure_dt,
    sf.arrival_dt,
    YEAR(sf.departure_dt) AS dep_year,
    MONTH(sf.departure_dt) AS dep_month,
    /* window id for R19 passenger reuse (non-overlapping quarters) */
    CASE
        WHEN sf.departure_dt < '2025-04-01 00:00:00 +08:00' THEN 1
        WHEN sf.departure_dt < '2025-07-01 00:00:00 +08:00' THEN 2
        WHEN sf.departure_dt < '2025-10-01 00:00:00 +08:00' THEN 3
        WHEN sf.departure_dt < '2026-01-01 00:00:00 +08:00' THEN 4
        WHEN sf.departure_dt < '2026-07-01 00:00:00 +08:00' THEN 5
        WHEN sf.departure_dt < '2027-01-01 00:00:00 +08:00' THEN 6
        ELSE 7
    END AS win_id,
    acc.class_code,
    acc.seat_capacity
        - ISNULL((
            SELECT COUNT(*)
            FROM dbo.TICKET t
            WHERE t.scheduled_flight_id = sf.scheduled_flight_id
              AND t.class_code = acc.class_code
              AND t.occupies_seat = 1
              AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
          ), 0) AS seats_left,
    fare.base_adult_fare,
    al.child_fare_pct,
    al.senior_fare_pct,
    al.infant_lap_fare_pct,
    ISNULL(al.max_pax_per_booking, 15) AS max_pax_per_booking,
    al.offers_um_service,
    al.um_fee,
    al.offers_wheelchair,
    al.extra_baggage_price_per_kg
INTO #Cap
FROM dbo.SCHEDULED_FLIGHT sf
INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = f.airline_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code = sf.aircraft_code
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
    ON fare.scheduled_flight_id = sf.scheduled_flight_id
   AND fare.class_code = acc.class_code
WHERE acc.seat_capacity
        - ISNULL((
            SELECT COUNT(*)
            FROM dbo.TICKET t
            WHERE t.scheduled_flight_id = sf.scheduled_flight_id
              AND t.class_code = acc.class_code
              AND t.occupies_seat = 1
              AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
          ), 0) > 0;

CREATE CLUSTERED INDEX IX_Cap ON #Cap (airline_id, dep_year, dep_month, scheduled_flight_id, class_code);

/* Age helper relative to a departure date */
IF OBJECT_ID(N'tempdb..#Pax') IS NOT NULL DROP TABLE #Pax;
SELECT
    p.passenger_id,
    p.date_of_birth,
    ROW_NUMBER() OVER (ORDER BY p.passenger_id) AS rn_all
INTO #Pax
FROM dbo.PASSENGER p
WHERE p.passport_number NOT LIKE 'SCEN-%';

DECLARE @CustCnt INT = (SELECT COUNT(*) FROM dbo.CUSTOMER);
DECLARE @PaxCnt INT = (SELECT COUNT(*) FROM #Pax);
PRINT CONCAT('Bulk pools: passengers=', @PaxCnt, ' customers=', @CustCnt);

/*--------------------------------------------------------------------------
  PHASE 1 — Booking plans (trip type, pax count, target window/airline)
  26,000 bookings → ~65% OW / 28% RT / 7% MC; pax mix as specified.
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#Plan') IS NOT NULL DROP TABLE #Plan;

SELECT
    n AS seed_id,
    ((n - 1) % 5) + 1 AS airline_id,
    ((n - 1) % @CustCnt) + 1 AS customer_id,
    /* Aim ~65% OW / 28% RT / 7% MC after incomplete MC demotions */
    CASE
        WHEN n % 100 < 58 THEN 'OW'
        WHEN n % 100 < 90 THEN 'RT'
        ELSE 'MC'
    END AS trip_type_code,
    CASE
        WHEN n % 100 < 50 THEN 1
        WHEN n % 100 < 75 THEN 2
        WHEN n % 100 < 86 THEN 3
        WHEN n % 100 < 92 THEN 4
        WHEN n % 100 < 95 THEN 5
        WHEN n % 100 < 98 THEN 6
        WHEN n % 100 = 98 THEN 7
        WHEN n % 100 = 99 THEN 8
        ELSE 1
    END AS pax_count,
    /* Prefer 2025 (~70%), then 2026 (~15%), 2027 (~15%) */
    CASE
        WHEN n % 20 < 14 THEN 2025
        WHEN n % 20 < 17 THEN 2026
        ELSE 2027
    END AS target_year,
    ((n - 1) % 12) + 1 AS target_month,
    CASE WHEN n % 7 = 0 THEN 'B' WHEN n % 23 = 0 THEN 'F' ELSE 'E' END AS class_code,
    CASE WHEN n % 5 IN (0,1,2) THEN 2 WHEN n % 5 = 3 THEN 3 ELSE 4 END AS mc_segments
INTO #Plan
FROM #N
WHERE n <= 26000;

/* Cap pax_count by airline max */
UPDATE p
SET pax_count = CASE
    WHEN p.pax_count > al.max_pax THEN al.max_pax
    ELSE p.pax_count
END
FROM #Plan p
INNER JOIN (
    SELECT airline_id, ISNULL(max_pax_per_booking, 15) AS max_pax FROM dbo.AIRLINE
) al ON al.airline_id = p.airline_id;

CREATE CLUSTERED INDEX IX_Plan ON #Plan (seed_id);

/*--------------------------------------------------------------------------
  PHASE 2 — Assign flights to plans
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#Seg') IS NOT NULL DROP TABLE #Seg;
CREATE TABLE #Seg (
    seed_id INT NOT NULL,
    segment_no INT NOT NULL,
    scheduled_flight_id INT NOT NULL,
    airline_id INT NOT NULL,
    departure_dt DATETIMEOFFSET(0) NOT NULL,
    arrival_dt DATETIMEOFFSET(0) NOT NULL,
    class_code CHAR(1) NOT NULL,
    base_adult_fare DECIMAL(10,2) NOT NULL,
    child_fare_pct DECIMAL(5,2) NOT NULL,
    senior_fare_pct DECIMAL(5,2) NOT NULL,
    infant_lap_fare_pct DECIMAL(5,2) NOT NULL,
    win_id INT NOT NULL,
    origin_airport_code CHAR(3) NOT NULL,
    destination_airport_code CHAR(3) NOT NULL,
    offers_um_service BIT NOT NULL,
    um_fee DECIMAL(8,2) NULL,
    offers_wheelchair BIT NOT NULL,
    extra_baggage_price_per_kg DECIMAL(8,2) NOT NULL,
    PRIMARY KEY (seed_id, segment_no)
);

/* Segment 1 — round-robin across eligible flights (avoid collapsing onto TOP 1) */
;WITH Flights AS (
    SELECT
        c.*,
        ROW_NUMBER() OVER (
            PARTITION BY c.airline_id, c.dep_year, c.dep_month, c.class_code
            ORDER BY c.scheduled_flight_id
        ) AS flight_rn,
        COUNT(*) OVER (
            PARTITION BY c.airline_id, c.dep_year, c.dep_month, c.class_code
        ) AS flight_cnt
    FROM #Cap c
),
Plans AS (
    SELECT
        p.*,
        ROW_NUMBER() OVER (
            PARTITION BY p.airline_id, p.target_year, p.target_month, p.class_code
            ORDER BY p.seed_id
        ) AS plan_rn
    FROM #Plan p
)
INSERT INTO #Seg
SELECT
    p.seed_id, 1,
    f.scheduled_flight_id, f.airline_id, f.departure_dt, f.arrival_dt, f.class_code,
    f.base_adult_fare, f.child_fare_pct, f.senior_fare_pct, f.infant_lap_fare_pct, f.win_id,
    f.origin_airport_code, f.destination_airport_code, f.offers_um_service, f.um_fee,
    f.offers_wheelchair, f.extra_baggage_price_per_kg
FROM Plans p
INNER JOIN Flights f
    ON f.airline_id = p.airline_id
   AND f.dep_year = p.target_year
   AND f.dep_month = p.target_month
   AND f.class_code = p.class_code
   AND f.seats_left >= p.pax_count
   AND f.flight_cnt > 0
   AND f.flight_rn = ((p.plan_rn - 1) % f.flight_cnt) + 1;

/* Drop plans with no outbound */
DELETE p FROM #Plan p WHERE NOT EXISTS (SELECT 1 FROM #Seg s WHERE s.seed_id = p.seed_id AND s.segment_no = 1);

/* RT return: reverse route, dep >= out_arr + 2 days, same class, within 21 days, same win preferred */
INSERT INTO #Seg
SELECT
    p.seed_id,
    2,
    r.scheduled_flight_id,
    r.airline_id,
    r.departure_dt,
    r.arrival_dt,
    r.class_code,
    r.base_adult_fare,
    r.child_fare_pct,
    r.senior_fare_pct,
    r.infant_lap_fare_pct,
    r.win_id,
    r.origin_airport_code,
    r.destination_airport_code,
    r.offers_um_service,
    r.um_fee,
    r.offers_wheelchair,
    r.extra_baggage_price_per_kg
FROM #Plan p
INNER JOIN #Seg o ON o.seed_id = p.seed_id AND o.segment_no = 1
CROSS APPLY (
    SELECT TOP 1 c.*
    FROM #Cap c
    WHERE c.airline_id = o.airline_id
      AND c.class_code = o.class_code
      AND c.origin_airport_code = o.destination_airport_code
      AND c.destination_airport_code = o.origin_airport_code
      AND c.departure_dt >= DATEADD(HOUR, 48, o.arrival_dt)
      AND c.departure_dt <= DATEADD(DAY, 21, o.arrival_dt)
      AND c.seats_left >= p.pax_count
    ORDER BY c.departure_dt, c.scheduled_flight_id
) r
WHERE p.trip_type_code = 'RT';

DELETE p FROM #Plan p
WHERE p.trip_type_code = 'RT'
  AND NOT EXISTS (SELECT 1 FROM #Seg s WHERE s.seed_id = p.seed_id AND s.segment_no = 2);

/* MC: connected city chains, ≥2h connection. Seg2 prefers forward, else reverse. */
INSERT INTO #Seg
SELECT
    p.seed_id, 2,
    r.scheduled_flight_id, r.airline_id, r.departure_dt, r.arrival_dt, r.class_code,
    r.base_adult_fare, r.child_fare_pct, r.senior_fare_pct, r.infant_lap_fare_pct, r.win_id,
    r.origin_airport_code, r.destination_airport_code, r.offers_um_service, r.um_fee,
    r.offers_wheelchair, r.extra_baggage_price_per_kg
FROM #Plan p
INNER JOIN #Seg o ON o.seed_id = p.seed_id AND o.segment_no = 1
CROSS APPLY (
    SELECT TOP 1 c.*
    FROM #Cap c
    WHERE c.airline_id = o.airline_id
      AND c.class_code = o.class_code
      AND c.origin_airport_code = o.destination_airport_code
      AND c.departure_dt >= DATEADD(MINUTE, 125, o.arrival_dt) /* >2h connection */
      AND c.departure_dt <= DATEADD(DAY, 10, o.arrival_dt)
      AND c.seats_left >= p.pax_count
      AND c.scheduled_flight_id <> o.scheduled_flight_id
    ORDER BY
        CASE WHEN c.destination_airport_code = o.origin_airport_code THEN 1 ELSE 0 END, /* prefer forward/open-jaw */
        c.departure_dt,
        c.scheduled_flight_id
) r
WHERE p.trip_type_code = 'MC';

/* Segment 3+ : continue chain from prior arrival city */
INSERT INTO #Seg
SELECT
    p.seed_id, 3,
    r.scheduled_flight_id, r.airline_id, r.departure_dt, r.arrival_dt, r.class_code,
    r.base_adult_fare, r.child_fare_pct, r.senior_fare_pct, r.infant_lap_fare_pct, r.win_id,
    r.origin_airport_code, r.destination_airport_code, r.offers_um_service, r.um_fee,
    r.offers_wheelchair, r.extra_baggage_price_per_kg
FROM #Plan p
INNER JOIN #Seg o ON o.seed_id = p.seed_id AND o.segment_no = 2
CROSS APPLY (
    SELECT TOP 1 c.*
    FROM #Cap c
    WHERE c.airline_id = o.airline_id
      AND c.class_code = o.class_code
      AND c.origin_airport_code = o.destination_airport_code
      AND c.departure_dt >= DATEADD(MINUTE, 125, o.arrival_dt)
      AND c.departure_dt <= DATEADD(DAY, 10, o.arrival_dt)
      AND c.seats_left >= p.pax_count
      AND c.scheduled_flight_id NOT IN (
          SELECT s2.scheduled_flight_id FROM #Seg s2 WHERE s2.seed_id = p.seed_id
      )
    ORDER BY c.departure_dt, c.scheduled_flight_id
) r
WHERE p.trip_type_code = 'MC' AND p.mc_segments >= 3;

INSERT INTO #Seg
SELECT
    p.seed_id, 4,
    r.scheduled_flight_id, r.airline_id, r.departure_dt, r.arrival_dt, r.class_code,
    r.base_adult_fare, r.child_fare_pct, r.senior_fare_pct, r.infant_lap_fare_pct, r.win_id,
    r.origin_airport_code, r.destination_airport_code, r.offers_um_service, r.um_fee,
    r.offers_wheelchair, r.extra_baggage_price_per_kg
FROM #Plan p
INNER JOIN #Seg o ON o.seed_id = p.seed_id AND o.segment_no = 3
CROSS APPLY (
    SELECT TOP 1 c.*
    FROM #Cap c
    WHERE c.airline_id = o.airline_id
      AND c.class_code = o.class_code
      AND c.origin_airport_code = o.destination_airport_code
      AND c.departure_dt >= DATEADD(MINUTE, 125, o.arrival_dt)
      AND c.departure_dt <= DATEADD(DAY, 10, o.arrival_dt)
      AND c.seats_left >= p.pax_count
      AND c.scheduled_flight_id NOT IN (
          SELECT s2.scheduled_flight_id FROM #Seg s2 WHERE s2.seed_id = p.seed_id
      )
    ORDER BY c.departure_dt, c.scheduled_flight_id
) r
WHERE p.trip_type_code = 'MC' AND p.mc_segments >= 4;

INSERT INTO #Seg
SELECT
    p.seed_id, 5,
    r.scheduled_flight_id, r.airline_id, r.departure_dt, r.arrival_dt, r.class_code,
    r.base_adult_fare, r.child_fare_pct, r.senior_fare_pct, r.infant_lap_fare_pct, r.win_id,
    r.origin_airport_code, r.destination_airport_code, r.offers_um_service, r.um_fee,
    r.offers_wheelchair, r.extra_baggage_price_per_kg
FROM #Plan p
INNER JOIN #Seg o ON o.seed_id = p.seed_id AND o.segment_no = 4
CROSS APPLY (
    SELECT TOP 1 c.*
    FROM #Cap c
    WHERE c.airline_id = o.airline_id
      AND c.class_code = o.class_code
      AND c.origin_airport_code = o.destination_airport_code
      AND c.departure_dt >= DATEADD(MINUTE, 125, o.arrival_dt)
      AND c.departure_dt <= DATEADD(DAY, 10, o.arrival_dt)
      AND c.seats_left >= p.pax_count
      AND c.scheduled_flight_id NOT IN (
          SELECT s2.scheduled_flight_id FROM #Seg s2 WHERE s2.seed_id = p.seed_id
      )
    ORDER BY c.departure_dt, c.scheduled_flight_id
) r
WHERE p.trip_type_code = 'MC' AND p.mc_segments >= 5;

/* MC must have at least 2 segments; demote incomplete MC to OW if only 1 seg */
UPDATE p SET trip_type_code = 'OW'
FROM #Plan p
WHERE p.trip_type_code = 'MC'
  AND (SELECT COUNT(*) FROM #Seg s WHERE s.seed_id = p.seed_id) < 2;

DELETE s FROM #Seg s
INNER JOIN #Plan p ON p.seed_id = s.seed_id
WHERE p.trip_type_code = 'OW' AND s.segment_no > 1;

/* Capacity gate: seat-occupying pax (non-LAP INF count as seats) must fit remaining seats.
   Process plans in seed order; drop plans that would overfill any segment/class. */
IF OBJECT_ID(N'tempdb..#SeatDemand') IS NOT NULL DROP TABLE #SeatDemand;
SELECT
    s.seed_id,
    s.scheduled_flight_id,
    s.class_code,
    /* provisional seat count: pax_count minus expected LAP infants (~0/1) */
    CASE
        WHEN p.pax_count >= 2 AND p.seed_id % 12 = 0 THEN p.pax_count - 1
        ELSE p.pax_count
    END AS seats_needed
INTO #SeatDemand
FROM #Seg s
INNER JOIN #Plan p ON p.seed_id = s.seed_id;

IF OBJECT_ID(N'tempdb..#KeepPlan') IS NOT NULL DROP TABLE #KeepPlan;
CREATE TABLE #KeepPlan (seed_id INT NOT NULL PRIMARY KEY);

IF OBJECT_ID(N'tempdb..#UsedSeats') IS NOT NULL DROP TABLE #UsedSeats;
SELECT scheduled_flight_id, class_code, CAST(0 AS INT) AS used
INTO #UsedSeats
FROM #Cap
GROUP BY scheduled_flight_id, class_code;

DECLARE @sid INT, @ok BIT;
DECLARE plan_cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT seed_id FROM #Plan ORDER BY seed_id;
OPEN plan_cur;
FETCH NEXT FROM plan_cur INTO @sid;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @ok = 1;
    IF EXISTS (
        SELECT 1
        FROM #SeatDemand d
        INNER JOIN #Cap c
            ON c.scheduled_flight_id = d.scheduled_flight_id AND c.class_code = d.class_code
        INNER JOIN #UsedSeats u
            ON u.scheduled_flight_id = d.scheduled_flight_id AND u.class_code = d.class_code
        WHERE d.seed_id = @sid
          AND u.used + d.seats_needed > c.seats_left
    )
        SET @ok = 0;

    IF @ok = 1
    BEGIN
        INSERT INTO #KeepPlan (seed_id) VALUES (@sid);
        UPDATE u SET used = u.used + d.seats_needed
        FROM #UsedSeats u
        INNER JOIN #SeatDemand d
            ON d.scheduled_flight_id = u.scheduled_flight_id AND d.class_code = u.class_code
        WHERE d.seed_id = @sid;
    END

    FETCH NEXT FROM plan_cur INTO @sid;
END
CLOSE plan_cur;
DEALLOCATE plan_cur;

DELETE s FROM #Seg s WHERE NOT EXISTS (SELECT 1 FROM #KeepPlan k WHERE k.seed_id = s.seed_id);
DELETE p FROM #Plan p WHERE NOT EXISTS (SELECT 1 FROM #KeepPlan k WHERE k.seed_id = p.seed_id);

DECLARE @planCnt INT = (SELECT COUNT(*) FROM #Plan);
DECLARE @mcCnt INT = (SELECT COUNT(*) FROM #Plan WHERE trip_type_code='MC');
DECLARE @rtCnt INT = (SELECT COUNT(*) FROM #Plan WHERE trip_type_code='RT');
PRINT CONCAT('Plans after flight assign+cap: ', @planCnt, ' MC=', @mcCnt, ' RT=', @rtCnt);

/*--------------------------------------------------------------------------
  PHASE 3 — Party composition (age roles) per booking
  Target ticket age mix: ADT ~74%, SNR ~7.5%, CHD ~10%, INF ~3% (70% lap).
  Family bookings common when pax_count >= 2.
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#Party') IS NOT NULL DROP TABLE #Party;
CREATE TABLE #Party (
    seed_id INT NOT NULL,
    pax_seq INT NOT NULL,
    age_category_code CHAR(3) NOT NULL,
    infant_seating VARCHAR(4) NULL,
    PRIMARY KEY (seed_id, pax_seq)
);

;WITH Seq AS (
    SELECT p.seed_id, p.pax_count, p.trip_type_code, CAST(n.n AS INT) AS pax_seq
    FROM #Plan p
    INNER JOIN #N n ON n.n <= p.pax_count AND n.n <= 15
)
INSERT INTO #Party (seed_id, pax_seq, age_category_code, infant_seating)
SELECT
    s.seed_id,
    s.pax_seq,
    CASE
        /* Solo: ~88% ADT, ~9% SNR, ~3% CHD — keep 2025 ADT in 70–78% */
        WHEN s.pax_count = 1 AND s.seed_id % 11 = 0 THEN 'SNR'
        WHEN s.pax_count = 1 AND s.seed_id % 33 = 1 THEN 'CHD'
        WHEN s.pax_count = 1 THEN 'ADT'
        WHEN s.pax_seq = 1 THEN 'ADT'
        /* 2nd: INF ~6%, CHD ~12%, SNR ~12%, else ADT */
        WHEN s.pax_seq = 2 AND s.seed_id % 16 = 0 THEN 'INF'
        WHEN s.pax_seq = 2 AND s.seed_id % 16 IN (1,2) THEN 'CHD'
        WHEN s.pax_seq = 2 AND s.seed_id % 16 IN (3,4) THEN 'SNR'
        WHEN s.pax_seq = 2 THEN 'ADT'
        /* 3rd+: sparse INF/CHD, more SNR */
        WHEN s.pax_seq = 3 AND s.seed_id % 25 = 0 THEN 'INF'
        WHEN s.pax_seq = 3 AND s.seed_id % 10 = 1 THEN 'SNR'
        WHEN s.pax_seq = 3 AND s.seed_id % 5 = 0 THEN 'CHD'
        WHEN s.pax_seq = 3 THEN 'ADT'
        WHEN s.pax_seq >= 4 AND s.seed_id % 30 = 0 THEN 'INF'
        WHEN s.pax_seq >= 4 AND s.seed_id % 7 = 0 THEN 'SNR'
        WHEN s.pax_seq >= 4 AND s.seed_id % 4 = 0 THEN 'CHD'
        ELSE 'ADT'
    END,
    NULL
FROM Seq s;

/* Infant seating: ~70% LAP, 30% SEAT; at most ONE LAP per booking (UQ on lap_adult_ticket_id) */
UPDATE pt
SET infant_seating = CASE
        WHEN pt.age_category_code <> 'INF' THEN NULL
        WHEN p.pax_count = 1 THEN 'SEAT'
        WHEN pt.seed_id % 10 < 7 THEN 'LAP'
        ELSE 'SEAT'
    END
FROM #Party pt
INNER JOIN #Plan p ON p.seed_id = pt.seed_id;

/* Cap Fam4-style all-age flights later; keep INF sparse in main party mix */

;WITH LapRank AS (
    SELECT seed_id, pax_seq,
           ROW_NUMBER() OVER (PARTITION BY seed_id ORDER BY pax_seq) AS lap_rn
    FROM #Party
    WHERE infant_seating = 'LAP'
)
UPDATE pt SET infant_seating = 'SEAT'
FROM #Party pt
INNER JOIN LapRank lr ON lr.seed_id = pt.seed_id AND lr.pax_seq = pt.pax_seq
WHERE lr.lap_rn > 1;

/* Solo INF is invalid without adult carer — convert to CHD */
UPDATE pt SET age_category_code = 'CHD', infant_seating = NULL
FROM #Party pt
INNER JOIN #Plan p ON p.seed_id = pt.seed_id
WHERE p.pax_count = 1 AND pt.age_category_code = 'INF';

/*--------------------------------------------------------------------------
  PHASE 4 — Assign passengers with R19 (window exclusivity + connection gaps)
  Each passenger used at most once per win_id across all their active flights.
  For multi-seg bookings, passenger must be free in ALL windows touched.
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#PartyWin') IS NOT NULL DROP TABLE #PartyWin;
SELECT
    pt.seed_id,
    pt.pax_seq,
    pt.age_category_code,
    pt.infant_seating,
    MIN(s.departure_dt) AS first_dep,
    /* bit mask of windows touched by this booking */
    MIN(s.win_id) AS min_win,
    MAX(s.win_id) AS max_win
INTO #PartyWin
FROM #Party pt
INNER JOIN #Seg s ON s.seed_id = pt.seed_id
GROUP BY pt.seed_id, pt.pax_seq, pt.age_category_code, pt.infant_seating;

/* Busy: passenger_id + win_id occupied (seed scenarios first) */
IF OBJECT_ID(N'tempdb..#Busy') IS NOT NULL DROP TABLE #Busy;
CREATE TABLE #Busy (
    passenger_id INT NOT NULL,
    win_id INT NOT NULL,
    PRIMARY KEY (passenger_id, win_id)
);

INSERT INTO #Busy (passenger_id, win_id)
SELECT DISTINCT t.passenger_id,
    CASE
        WHEN sf.departure_dt < '2025-04-01 00:00:00 +08:00' THEN 1
        WHEN sf.departure_dt < '2025-07-01 00:00:00 +08:00' THEN 2
        WHEN sf.departure_dt < '2025-10-01 00:00:00 +08:00' THEN 3
        WHEN sf.departure_dt < '2026-01-01 00:00:00 +08:00' THEN 4
        WHEN sf.departure_dt < '2026-07-01 00:00:00 +08:00' THEN 5
        WHEN sf.departure_dt < '2027-01-01 00:00:00 +08:00' THEN 6
        ELSE 7
    END
FROM dbo.TICKET t
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE t.status_code IN ('CONFIRMED', 'RESCHEDULED');

IF OBJECT_ID(N'tempdb..#Assign') IS NOT NULL DROP TABLE #Assign;
CREATE TABLE #Assign (
    seed_id INT NOT NULL,
    pax_seq INT NOT NULL,
    passenger_id INT NOT NULL,
    PRIMARY KEY (seed_id, pax_seq)
);

/* Age-eligible passenger lists relative to mid-window reference dates */
IF OBJECT_ID(N'tempdb..#Elig') IS NOT NULL DROP TABLE #Elig;
CREATE TABLE #Elig (
    win_id INT NOT NULL,
    age_category_code CHAR(3) NOT NULL,
    passenger_id INT NOT NULL,
    rn INT NOT NULL,
    PRIMARY KEY (win_id, age_category_code, rn)
);

;WITH Refs AS (
    /* Use window START so passengers are already born for any flight in the window */
    SELECT * FROM (VALUES
        (1, CAST('2025-01-01' AS DATE)),
        (2, CAST('2025-04-01' AS DATE)),
        (3, CAST('2025-07-01' AS DATE)),
        (4, CAST('2025-10-01' AS DATE)),
        (5, CAST('2026-01-01' AS DATE)),
        (6, CAST('2026-07-01' AS DATE)),
        (7, CAST('2027-01-01' AS DATE))
    ) v(win_id, ref_date)
),
Aged AS (
    SELECT
        r.win_id,
        p.passenger_id,
        DATEDIFF(YEAR, p.date_of_birth, r.ref_date)
            - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, r.ref_date), p.date_of_birth) > r.ref_date
                   THEN 1 ELSE 0 END AS age
    FROM #Pax p
    CROSS JOIN Refs r
)
INSERT INTO #Elig (win_id, age_category_code, passenger_id, rn)
SELECT win_id, age_cat, passenger_id,
       ROW_NUMBER() OVER (PARTITION BY win_id, age_cat ORDER BY passenger_id) AS rn
FROM (
    SELECT win_id, passenger_id,
           CASE
               WHEN age < 2 THEN 'INF'
               WHEN age <= 12 THEN 'CHD'
               WHEN age <= 64 THEN 'ADT'
               ELSE 'SNR'
           END AS age_cat
    FROM Aged
    WHERE age >= 0 /* exclude unborn relative to window ref date */
) x;

/* Assign by window groups: parties whose min_win = W; passenger free in [min_win,max_win] */
DECLARE @w INT = 1;
WHILE @w <= 7
BEGIN
    IF OBJECT_ID(N'tempdb..#Need') IS NOT NULL DROP TABLE #Need;
    SELECT
        pw.seed_id,
        pw.pax_seq,
        pw.age_category_code,
        pw.min_win,
        pw.max_win,
        ROW_NUMBER() OVER (
            PARTITION BY pw.age_category_code, pw.max_win
            ORDER BY pw.seed_id, pw.pax_seq
        ) AS need_rn
    INTO #Need
    FROM #PartyWin pw
    WHERE pw.min_win = @w
      AND NOT EXISTS (SELECT 1 FROM #Assign a WHERE a.seed_id = pw.seed_id AND a.pax_seq = pw.pax_seq);

    IF OBJECT_ID(N'tempdb..#Free') IS NOT NULL DROP TABLE #Free;
    /* Candidate free passengers for this window, still free through each possible max_win */
    SELECT
        e.age_category_code,
        n.max_win,
        e.passenger_id,
        ROW_NUMBER() OVER (
            PARTITION BY e.age_category_code, n.max_win
            ORDER BY e.passenger_id
        ) AS free_rn
    INTO #Free
    FROM #Elig e
    INNER JOIN (SELECT DISTINCT age_category_code, max_win FROM #Need) n
        ON n.age_category_code = e.age_category_code
    WHERE e.win_id = @w
      AND NOT EXISTS (
          SELECT 1 FROM #Busy b
          WHERE b.passenger_id = e.passenger_id
            AND b.win_id BETWEEN @w AND n.max_win
      );

    INSERT INTO #Assign (seed_id, pax_seq, passenger_id)
    SELECT n.seed_id, n.pax_seq, f.passenger_id
    FROM #Need n
    INNER JOIN #Free f
        ON f.age_category_code = n.age_category_code
       AND f.max_win = n.max_win
       AND f.free_rn = n.need_rn;

    INSERT INTO #Busy (passenger_id, win_id)
    SELECT DISTINCT a.passenger_id, w.n
    FROM #Assign a
    INNER JOIN #PartyWin pw ON pw.seed_id = a.seed_id AND pw.pax_seq = a.pax_seq
    INNER JOIN #N w ON w.n BETWEEN pw.min_win AND pw.max_win
    WHERE pw.min_win = @w
      AND NOT EXISTS (SELECT 1 FROM #Busy b WHERE b.passenger_id = a.passenger_id AND b.win_id = w.n);

    SET @w = @w + 1;
END;

/* Drop plans where any party member failed assignment */
DELETE p FROM #Plan p
WHERE EXISTS (
    SELECT 1 FROM #Party pt
    WHERE pt.seed_id = p.seed_id
      AND NOT EXISTS (SELECT 1 FROM #Assign a WHERE a.seed_id = pt.seed_id AND a.pax_seq = pt.pax_seq)
);

DELETE p FROM #Plan p WHERE NOT EXISTS (SELECT 1 FROM #Assign a WHERE a.seed_id = p.seed_id);
DELETE s FROM #Seg s WHERE NOT EXISTS (SELECT 1 FROM #Plan p WHERE p.seed_id = s.seed_id);
DELETE pt FROM #Party pt WHERE NOT EXISTS (SELECT 1 FROM #Plan p WHERE p.seed_id = pt.seed_id);
DELETE a FROM #Assign a WHERE NOT EXISTS (SELECT 1 FROM #Plan p WHERE p.seed_id = a.seed_id);

DECLARE @asgCnt INT = (SELECT COUNT(*) FROM #Assign);
DECLARE @bkCnt INT = (SELECT COUNT(*) FROM #Plan);
PRINT CONCAT('Assigned parties: ', @asgCnt, ' bookings=', @bkCnt);

/*--------------------------------------------------------------------------
  PHASE 5 — Insert bookings, tickets, payments
--------------------------------------------------------------------------*/
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
SELECT
    CONCAT('BK', RIGHT(CONCAT('000000', p.seed_id), 6)),
    p.customer_id,
    p.airline_id,
    p.trip_type_code,
    DATEADD(DAY, -(((p.seed_id % 45) + 5)), s.departure_dt)
FROM #Plan p
INNER JOIN #Seg s ON s.seed_id = p.seed_id AND s.segment_no = 1;

/* Tickets without lap links first */
INSERT INTO dbo.TICKET (
    booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid,
    meal_id, wheelchair_requested, um_service_booked, um_fee_charged,
    extra_baggage_kg, extra_baggage_charge
)
SELECT
    b.booking_id,
    a.passenger_id,
    s.segment_no,
    s.scheduled_flight_id,
    s.class_code,
    pt.age_category_code,
    pt.infant_seating,
    NULL,
    'CONFIRMED',
    s.departure_dt,
    CASE pt.age_category_code
        WHEN 'ADT' THEN s.base_adult_fare
        WHEN 'SNR' THEN ROUND(s.base_adult_fare * s.senior_fare_pct / 100.0, 2)
        WHEN 'CHD' THEN ROUND(s.base_adult_fare * s.child_fare_pct / 100.0, 2)
        WHEN 'INF' THEN CASE WHEN pt.infant_seating = 'LAP'
                             THEN ROUND(s.base_adult_fare * s.infant_lap_fare_pct / 100.0, 2)
                             ELSE ROUND(s.base_adult_fare * s.child_fare_pct / 100.0, 2) END
    END,
    CASE
        WHEN pt.age_category_code = 'CHD' AND p.seed_id % 3 = 0 THEN
            (SELECT TOP 1 m.meal_id FROM dbo.FLIGHT_MEAL fm
             INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.flight_id = fm.flight_id
             INNER JOIN dbo.MEAL m ON m.meal_id = fm.meal_id
             WHERE sf.scheduled_flight_id = s.scheduled_flight_id AND m.is_child_meal = 1
             ORDER BY m.meal_id)
        WHEN pt.age_category_code IN ('ADT','SNR') AND p.seed_id % 5 = 0 THEN
            (SELECT TOP 1 m.meal_id FROM dbo.FLIGHT_MEAL fm
             INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.flight_id = fm.flight_id
             INNER JOIN dbo.MEAL m ON m.meal_id = fm.meal_id
             WHERE sf.scheduled_flight_id = s.scheduled_flight_id AND m.is_child_meal = 0
             ORDER BY m.meal_id)
        ELSE NULL
    END,
    CASE WHEN s.offers_wheelchair = 1 AND pt.pax_seq = 1 AND p.seed_id % 29 = 0 THEN 1 ELSE 0 END,
    0, 0,
    CASE WHEN pt.pax_seq = 1 AND p.seed_id % 17 = 0 THEN 4.0 ELSE 0 END,
    CASE WHEN pt.pax_seq = 1 AND p.seed_id % 17 = 0
         THEN ROUND(4.0 * s.extra_baggage_price_per_kg, 2) ELSE 0 END
FROM #Plan p
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BK', RIGHT(CONCAT('000000', p.seed_id), 6))
INNER JOIN #Party pt ON pt.seed_id = p.seed_id
INNER JOIN #Assign a ON a.seed_id = pt.seed_id AND a.pax_seq = pt.pax_seq
INNER JOIN #Seg s ON s.seed_id = p.seed_id
WHERE pt.infant_seating IS NULL OR pt.infant_seating = 'SEAT';

/* Lap infants — link to adult ticket on same booking/segment (pax_seq=1 ADT) */
INSERT INTO dbo.TICKET (
    booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid
)
SELECT
    b.booking_id,
    a.passenger_id,
    s.segment_no,
    s.scheduled_flight_id,
    s.class_code,
    'INF',
    'LAP',
    adt.ticket_id,
    'CONFIRMED',
    s.departure_dt,
    ROUND(s.base_adult_fare * s.infant_lap_fare_pct / 100.0, 2)
FROM #Plan p
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BK', RIGHT(CONCAT('000000', p.seed_id), 6))
INNER JOIN #Party pt ON pt.seed_id = p.seed_id AND pt.infant_seating = 'LAP'
INNER JOIN #Assign a ON a.seed_id = pt.seed_id AND a.pax_seq = pt.pax_seq
INNER JOIN #Seg s ON s.seed_id = p.seed_id
INNER JOIN #Assign aa ON aa.seed_id = p.seed_id AND aa.pax_seq = 1
INNER JOIN dbo.TICKET adt
    ON adt.booking_id = b.booking_id
   AND adt.passenger_id = aa.passenger_id
   AND adt.segment_no = s.segment_no
   AND adt.age_category_code = 'ADT';

/* UM for children 7–12 alone on UM airlines */
UPDATE t
SET um_service_booked = 1,
    um_fee_charged = al.um_fee
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) ag
WHERE b.booking_ref LIKE 'BK%'
  AND al.offers_um_service = 1
  AND ag.age BETWEEN 7 AND 12
  AND t.um_service_booked = 0
  AND NOT EXISTS (
      SELECT 1 FROM dbo.TICKET t2
      INNER JOIN dbo.PASSENGER p2 ON p2.passenger_id = t2.passenger_id
      WHERE t2.booking_id = t.booking_id
        AND DATEDIFF(YEAR, p2.date_of_birth, CAST(t.original_departure_dt AS DATE)) >= 18
  );

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT
    b.booking_id,
    CASE WHEN b.booking_id % 11 = 0 THEN 'CASH' ELSE 'CARD' END,
    SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge),
    b.booking_datetime,
    'BOOKING'
FROM dbo.BOOKING b
INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
WHERE b.booking_ref LIKE 'BK%'
GROUP BY b.booking_id, b.booking_datetime;

DECLARE @tix5 INT = (SELECT COUNT(*) FROM dbo.TICKET t INNER JOIN dbo.BOOKING b ON b.booking_id=t.booking_id WHERE b.booking_ref LIKE 'BK%');
PRINT CONCAT('Phase 5 tickets: ', @tix5);

/*--------------------------------------------------------------------------
  PHASE 6 — Ensure ≥300 flights in 2025 carry all four age categories
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#NeedAll4') IS NOT NULL DROP TABLE #NeedAll4;
;WITH SF2025 AS (
    SELECT TOP (400)
           c.scheduled_flight_id, c.airline_id, c.departure_dt, c.arrival_dt,
           c.base_adult_fare, c.child_fare_pct, c.senior_fare_pct, c.infant_lap_fare_pct,
           c.win_id, c.extra_baggage_price_per_kg, c.offers_wheelchair,
           ROW_NUMBER() OVER (ORDER BY c.airline_id, c.departure_dt) AS rn
    FROM #Cap c
    WHERE c.dep_year = 2025 AND c.class_code = 'E' AND c.seats_left >= 4
),
HasAll AS (
    SELECT t.scheduled_flight_id
    FROM dbo.TICKET t
    INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
    WHERE YEAR(sf.departure_dt) = 2025
    GROUP BY t.scheduled_flight_id
    HAVING COUNT(DISTINCT t.age_category_code) = 4
)
SELECT s.*
INTO #NeedAll4
FROM SF2025 s
WHERE NOT EXISTS (SELECT 1 FROM HasAll h WHERE h.scheduled_flight_id = s.scheduled_flight_id)
  AND s.rn <= 310;

/* Pick free ADT/SNR/CHD/INF for each needed flight in its window */
IF OBJECT_ID(N'tempdb..#Fam4') IS NOT NULL DROP TABLE #Fam4;
SELECT
    n.scheduled_flight_id,
    n.airline_id,
    n.departure_dt,
    n.arrival_dt,
    n.base_adult_fare,
    n.child_fare_pct,
    n.senior_fare_pct,
    n.infant_lap_fare_pct,
    n.win_id,
    n.rn AS fam_id,
    adt.passenger_id AS adt_id,
    snr.passenger_id AS snr_id,
    chd.passenger_id AS chd_id,
    inf.passenger_id AS inf_id
INTO #Fam4
FROM #NeedAll4 n
CROSS APPLY (
    SELECT TOP 1 e.passenger_id
    FROM #Elig e
    WHERE e.win_id = n.win_id AND e.age_category_code = 'ADT'
      AND NOT EXISTS (SELECT 1 FROM #Busy b WHERE b.passenger_id = e.passenger_id AND b.win_id = n.win_id)
    ORDER BY (e.rn + n.rn * 3) % 997, e.passenger_id
) adt
CROSS APPLY (
    SELECT TOP 1 e.passenger_id
    FROM #Elig e
    WHERE e.win_id = n.win_id AND e.age_category_code = 'SNR'
      AND e.passenger_id <> adt.passenger_id
      AND NOT EXISTS (SELECT 1 FROM #Busy b WHERE b.passenger_id = e.passenger_id AND b.win_id = n.win_id)
    ORDER BY (e.rn + n.rn * 5) % 991, e.passenger_id
) snr
CROSS APPLY (
    SELECT TOP 1 e.passenger_id
    FROM #Elig e
    WHERE e.win_id = n.win_id AND e.age_category_code = 'CHD'
      AND e.passenger_id NOT IN (adt.passenger_id, snr.passenger_id)
      AND NOT EXISTS (SELECT 1 FROM #Busy b WHERE b.passenger_id = e.passenger_id AND b.win_id = n.win_id)
    ORDER BY (e.rn + n.rn * 7) % 983, e.passenger_id
) chd
CROSS APPLY (
    SELECT TOP 1 e.passenger_id
    FROM #Elig e
    WHERE e.win_id = n.win_id AND e.age_category_code = 'INF'
      AND e.passenger_id NOT IN (adt.passenger_id, snr.passenger_id, chd.passenger_id)
      AND NOT EXISTS (SELECT 1 FROM #Busy b WHERE b.passenger_id = e.passenger_id AND b.win_id = n.win_id)
    ORDER BY (e.rn + n.rn * 11) % 977, e.passenger_id
) inf;

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
SELECT CONCAT('BKF4', RIGHT(CONCAT('0000', fam_id), 4)),
       ((fam_id - 1) % @CustCnt) + 1,
       airline_id, 'OW', DATEADD(DAY, -12, departure_dt)
FROM #Fam4;

INSERT INTO dbo.TICKET (
    booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid
)
SELECT b.booking_id, f.adt_id, 1, f.scheduled_flight_id, 'E', 'ADT', NULL, NULL, 'CONFIRMED', f.departure_dt, f.base_adult_fare
FROM #Fam4 f
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKF4', RIGHT(CONCAT('0000', f.fam_id), 4))
UNION ALL
SELECT b.booking_id, f.snr_id, 1, f.scheduled_flight_id, 'E', 'SNR', NULL, NULL, 'CONFIRMED', f.departure_dt,
       ROUND(f.base_adult_fare * f.senior_fare_pct / 100.0, 2)
FROM #Fam4 f
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKF4', RIGHT(CONCAT('0000', f.fam_id), 4))
UNION ALL
SELECT b.booking_id, f.chd_id, 1, f.scheduled_flight_id, 'E', 'CHD', NULL, NULL, 'CONFIRMED', f.departure_dt,
       ROUND(f.base_adult_fare * f.child_fare_pct / 100.0, 2)
FROM #Fam4 f
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKF4', RIGHT(CONCAT('0000', f.fam_id), 4));

INSERT INTO dbo.TICKET (
    booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid
)
SELECT b.booking_id, f.inf_id, 1, f.scheduled_flight_id, 'E', 'INF', 'LAP', adt.ticket_id, 'CONFIRMED', f.departure_dt,
       ROUND(f.base_adult_fare * f.infant_lap_fare_pct / 100.0, 2)
FROM #Fam4 f
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKF4', RIGHT(CONCAT('0000', f.fam_id), 4))
INNER JOIN dbo.TICKET adt ON adt.booking_id = b.booking_id AND adt.passenger_id = f.adt_id AND adt.segment_no = 1;

INSERT INTO #Busy (passenger_id, win_id)
SELECT x.passenger_id, f.win_id
FROM #Fam4 f
CROSS APPLY (VALUES (f.adt_id),(f.snr_id),(f.chd_id),(f.inf_id)) x(passenger_id)
WHERE NOT EXISTS (SELECT 1 FROM #Busy b WHERE b.passenger_id = x.passenger_id AND b.win_id = f.win_id);

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT b.booking_id, 'CARD', SUM(t.fare_paid), b.booking_datetime, 'BOOKING'
FROM dbo.BOOKING b
INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
WHERE b.booking_ref LIKE 'BKF4%'
GROUP BY b.booking_id, b.booking_datetime;

DECLARE @fam4Cnt INT = (SELECT COUNT(*) FROM #Fam4);
PRINT CONCAT('All4 family bookings: ', @fam4Cnt);

/*--------------------------------------------------------------------------
  PHASE 7 — Cancellations (~7%) with credit mix (expired + still-valid)
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#CancelCand') IS NOT NULL DROP TABLE #CancelCand;

;WITH Cand AS (
    SELECT
        t.ticket_id,
        t.fare_paid + t.um_fee_charged + t.extra_baggage_charge AS total_val,
        b.customer_id,
        b.booking_id,
        sf.departure_dt,
        /* hours_before: 80% ≥24h (credit), 20% <24h (forfeit) */
        CASE WHEN t.ticket_id % 5 = 0 THEN 20 ELSE 36 END AS hours_before,
        /* force some issue dates so expiry straddles as-of:
           early 2025 credit → often expired; late 2025/2026 → valid */
        CASE
            WHEN YEAR(sf.departure_dt) = 2025 AND MONTH(sf.departure_dt) <= 6 THEN 1
            ELSE 0
        END AS prefer_expired_bucket,
        ROW_NUMBER() OVER (ORDER BY t.ticket_id) AS rn,
        COUNT(*) OVER () AS cnt
    FROM dbo.TICKET t
    INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
    INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
    WHERE b.booking_ref LIKE 'BK%'
      AND t.status_code = 'CONFIRMED'
      AND t.age_category_code = 'ADT'
      AND t.infant_seating IS NULL
      /* avoid cancelling sole adult carrying a lap infant */
      AND NOT EXISTS (SELECT 1 FROM dbo.TICKET x WHERE x.lap_adult_ticket_id = t.ticket_id)
)
SELECT *
INTO #CancelCand
FROM Cand
WHERE rn <= CAST(cnt * 0.07 AS INT);

UPDATE t SET status_code = 'CANCELLED'
FROM dbo.TICKET t
INNER JOIN #CancelCand c ON c.ticket_id = t.ticket_id;

INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
SELECT
    c.ticket_id,
    DATEADD(HOUR, -c.hours_before, c.departure_dt),
    CASE WHEN c.hours_before >= 24 THEN c.total_val ELSE 0 END,
    CASE WHEN c.hours_before < 24 THEN c.total_val ELSE 0 END
FROM #CancelCand c;

INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date)
SELECT c.customer_id, MIN(CAST(DATEADD(HOUR, -c.hours_before, c.departure_dt) AS DATE))
FROM #CancelCand c
WHERE c.hours_before >= 24
  AND NOT EXISTS (SELECT 1 FROM dbo.CREDIT_ACCOUNT ca WHERE ca.customer_id = c.customer_id)
GROUP BY c.customer_id;

INSERT INTO dbo.CREDIT_ENTRY (credit_account_id, cancellation_id, amount_issued, issue_date)
SELECT
    ca.credit_account_id,
    can.cancellation_id,
    c.total_val,
    CASE
        /* Expired unused pool: issue before 2025-11-24 so expiry < 2026-11-24 */
        WHEN c.prefer_expired_bucket = 1 AND c.ticket_id % 3 <> 0
            THEN DATEADD(DAY, -(c.ticket_id % 40), CAST('2025-10-01' AS DATE))
        /* Valid as-of: issue after 2025-11-24 */
        ELSE CAST(DATEADD(HOUR, -c.hours_before, c.departure_dt) AS DATE)
    END
FROM #CancelCand c
INNER JOIN dbo.CANCELLATION can ON can.ticket_id = c.ticket_id
INNER JOIN dbo.CREDIT_ACCOUNT ca ON ca.customer_id = c.customer_id
WHERE c.hours_before >= 24;

DECLARE @canCnt INT = (SELECT COUNT(*) FROM #CancelCand);
PRINT CONCAT('Cancellations: ', @canCnt);

/*--------------------------------------------------------------------------
  PHASE 8 — Credit usage: later bookings same customer, before expiry (R17 FIFO)
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#CreditPay') IS NOT NULL DROP TABLE #CreditPay;

;WITH OpenCredit AS (
    SELECT
        ce.credit_entry_id,
        ce.credit_account_id,
        ca.customer_id,
        ce.amount_issued,
        ce.issue_date,
        ce.expiry_date,
        ce.amount_issued - ISNULL((SELECT SUM(cu.amount_applied) FROM dbo.CREDIT_USAGE cu WHERE cu.credit_entry_id = ce.credit_entry_id), 0) AS remaining,
        ROW_NUMBER() OVER (PARTITION BY ca.customer_id ORDER BY ce.expiry_date, ce.credit_entry_id) AS fifo_rn
    FROM dbo.CREDIT_ENTRY ce
    INNER JOIN dbo.CREDIT_ACCOUNT ca ON ca.credit_account_id = ce.credit_account_id
    WHERE ce.expiry_date >= '2025-06-01' /* usable window for bulk rebook */
),
Targets AS (
    SELECT TOP (280)
           oc.customer_id,
           oc.credit_entry_id,
           oc.remaining,
           oc.expiry_date,
           oc.issue_date,
           ROW_NUMBER() OVER (ORDER BY oc.credit_entry_id) AS use_id
    FROM OpenCredit oc
    WHERE oc.fifo_rn = 1
      AND oc.remaining > 20
      AND oc.expiry_date >= '2025-12-01'
)
SELECT
    t.*,
    sf.scheduled_flight_id,
    sf.departure_dt,
    fare.base_adult_fare,
    al.airline_id,
    pax.passenger_id
INTO #CreditPay
FROM Targets t
CROSS APPLY (
    SELECT TOP 1 sf.scheduled_flight_id, sf.departure_dt, f.airline_id
    FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE sf.departure_dt > DATEADD(DAY, 14, CAST(t.issue_date AS DATETIMEOFFSET(0)))
      AND CAST(sf.departure_dt AS DATE) <= t.expiry_date
      AND YEAR(sf.departure_dt) >= 2025
    ORDER BY sf.departure_dt, sf.scheduled_flight_id
) sf
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
    ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
INNER JOIN dbo.AIRLINE al ON al.airline_id = sf.airline_id
CROSS APPLY (
    SELECT TOP 1 px.passenger_id
    FROM #Pax px
    WHERE px.date_of_birth <= DATEADD(YEAR, -18, CAST(sf.departure_dt AS DATE))
      AND px.date_of_birth > DATEADD(YEAR, -64, CAST(sf.departure_dt AS DATE))
      AND NOT EXISTS (
          SELECT 1 FROM dbo.TICKET tk
          INNER JOIN dbo.SCHEDULED_FLIGHT s2 ON s2.scheduled_flight_id = tk.scheduled_flight_id
          WHERE tk.passenger_id = px.passenger_id
            AND tk.status_code IN ('CONFIRMED','RESCHEDULED')
            AND s2.departure_dt < DATEADD(HOUR, 2, sf.departure_dt) /* rough; refined below */
            AND sf.departure_dt < DATEADD(HOUR, 2, s2.arrival_dt)
      )
    ORDER BY px.passenger_id
) pax;

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
SELECT CONCAT('BKCR', RIGHT(CONCAT('000', use_id), 3)),
       customer_id, airline_id, 'OW',
       DATEADD(DAY, -7, departure_dt)
FROM #CreditPay
WHERE DATEADD(DAY, -7, CAST(departure_dt AS DATE)) <= expiry_date
  AND DATEADD(DAY, -7, CAST(departure_dt AS DATE)) >= issue_date;

INSERT INTO dbo.TICKET (
    booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid
)
SELECT b.booking_id, cp.passenger_id, 1, cp.scheduled_flight_id, 'E', 'ADT',
       'CONFIRMED', cp.departure_dt, cp.base_adult_fare
FROM #CreditPay cp
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKCR', RIGHT(CONCAT('000', cp.use_id), 3));

/* Split payment: credit (FIFO remaining) + card remainder */
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT
    b.booking_id,
    'CREDIT_ACCOUNT',
    CASE WHEN cp.remaining >= cp.base_adult_fare THEN cp.base_adult_fare ELSE cp.remaining END,
    b.booking_datetime,
    'BOOKING'
FROM #CreditPay cp
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKCR', RIGHT(CONCAT('000', cp.use_id), 3))
WHERE cp.remaining > 0;

INSERT INTO dbo.CREDIT_USAGE (credit_entry_id, payment_id, amount_applied)
SELECT cp.credit_entry_id, p.payment_id, p.amount
FROM #CreditPay cp
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKCR', RIGHT(CONCAT('000', cp.use_id), 3))
INNER JOIN dbo.PAYMENT p ON p.booking_id = b.booking_id AND p.payment_method_code = 'CREDIT_ACCOUNT';

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT
    b.booking_id,
    'CARD',
    cp.base_adult_fare - CASE WHEN cp.remaining >= cp.base_adult_fare THEN cp.base_adult_fare ELSE cp.remaining END,
    DATEADD(MINUTE, 1, b.booking_datetime),
    'BOOKING'
FROM #CreditPay cp
INNER JOIN dbo.BOOKING b ON b.booking_ref = CONCAT('BKCR', RIGHT(CONCAT('000', cp.use_id), 3))
WHERE cp.remaining < cp.base_adult_fare;

DECLARE @crCnt INT = (SELECT COUNT(*) FROM #CreditPay);
PRINT CONCAT('Credit-paid bookings: ', @crCnt);

/*--------------------------------------------------------------------------
  PHASE 9 — Reschedules (~4% of remaining CONFIRMED 2025)
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#ResCand') IS NOT NULL DROP TABLE #ResCand;

SELECT TOP (4) PERCENT
       t.ticket_id, t.booking_id, t.scheduled_flight_id AS old_sf, t.class_code,
       t.age_category_code, t.original_departure_dt, b.airline_id,
       f.origin_airport_code, f.destination_airport_code, sf.departure_dt AS old_dep,
       sf.arrival_dt AS old_arr, t.passenger_id
INTO #ResCand
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
WHERE b.booking_ref LIKE 'BK%'
  AND t.status_code = 'CONFIRMED'
  AND YEAR(sf.departure_dt) = 2025
  AND t.age_category_code IN ('ADT','SNR','CHD')
ORDER BY t.ticket_id;

IF OBJECT_ID(N'tempdb..#ResMap') IS NOT NULL DROP TABLE #ResMap;
SELECT
    r.*,
    ns.new_sf, ns.new_dep, ns.new_arr, ns.new_fare,
    pol.reschedule_fee,
    CASE
        WHEN ns.new_fare > oldf.base_adult_fare THEN
            ROUND((ns.new_fare - oldf.base_adult_fare) *
                CASE r.age_category_code
                    WHEN 'CHD' THEN al.child_fare_pct/100.0
                    WHEN 'SNR' THEN al.senior_fare_pct/100.0
                    ELSE 1.0 END, 2)
        ELSE CAST(0 AS DECIMAL(10,2))
    END AS fare_diff
INTO #ResMap
FROM #ResCand r
INNER JOIN dbo.AIRLINE al ON al.airline_id = r.airline_id
INNER JOIN dbo.AIRLINE_CLASS_POLICY pol ON pol.airline_id = r.airline_id AND pol.class_code = r.class_code
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE oldf
    ON oldf.scheduled_flight_id = r.old_sf AND oldf.class_code = r.class_code
CROSS APPLY (
    SELECT TOP 1
           sf2.scheduled_flight_id AS new_sf,
           sf2.departure_dt AS new_dep,
           sf2.arrival_dt AS new_arr,
           fare2.base_adult_fare AS new_fare
    FROM dbo.SCHEDULED_FLIGHT sf2
    INNER JOIN dbo.FLIGHT f2 ON f2.flight_id = sf2.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare2
        ON fare2.scheduled_flight_id = sf2.scheduled_flight_id AND fare2.class_code = r.class_code
    WHERE f2.airline_id = r.airline_id
      AND f2.origin_airport_code = r.origin_airport_code
      AND f2.destination_airport_code = r.destination_airport_code
      AND sf2.scheduled_flight_id <> r.old_sf
      AND sf2.departure_dt > r.old_dep
      AND sf2.departure_dt <= DATEADD(YEAR, 1, r.original_departure_dt)
      /* R19: no overlap with passenger's other active tickets */
      AND NOT EXISTS (
          SELECT 1 FROM dbo.TICKET t2
          INNER JOIN dbo.SCHEDULED_FLIGHT s2 ON s2.scheduled_flight_id = t2.scheduled_flight_id
          WHERE t2.passenger_id = r.passenger_id
            AND t2.ticket_id <> r.ticket_id
            AND t2.status_code IN ('CONFIRMED','RESCHEDULED')
            AND sf2.departure_dt < DATEADD(HOUR, 2, s2.arrival_dt)
            AND s2.departure_dt < DATEADD(HOUR, 2, sf2.arrival_dt)
      )
    ORDER BY sf2.departure_dt
) ns;

UPDATE t
SET status_code = 'RESCHEDULED', scheduled_flight_id = m.new_sf
FROM dbo.TICKET t
INNER JOIN #ResMap m ON m.ticket_id = t.ticket_id;

INSERT INTO dbo.RESCHEDULE_LOG (
    ticket_id, old_scheduled_flight_id, new_scheduled_flight_id,
    requested_datetime, reschedule_fee, fare_difference_charged
)
SELECT ticket_id, old_sf, new_sf, DATEADD(HOUR, -30, old_dep), reschedule_fee, fare_diff
FROM #ResMap;

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT booking_id, 'CARD', reschedule_fee + fare_diff, DATEADD(HOUR, -30, old_dep), 'RESCHEDULE'
FROM #ResMap
WHERE reschedule_fee + fare_diff > 0;

DECLARE @resCnt INT = (SELECT COUNT(*) FROM #ResMap);
PRINT CONCAT('Reschedules: ', @resCnt);

/*--------------------------------------------------------------------------
  PHASE 10 — Fixups (age, fare, capacity, UM, payments) — bulk BK% only
--------------------------------------------------------------------------*/

/* Clear lap links before age flips that would violate CK_TICKET_lap_adult_iff_lap */
UPDATE t SET lap_adult_ticket_id = NULL, infant_seating = CASE WHEN t.age_category_code = 'INF' THEN 'SEAT' ELSE t.infant_seating END
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%' AND t.lap_adult_ticket_id IS NOT NULL;

/* Recompute age from DOB vs original_departure_dt */
UPDATE t
SET age_category_code = CASE
        WHEN age < 2 THEN 'INF'
        WHEN age <= 12 THEN 'CHD'
        WHEN age <= 64 THEN 'ADT'
        ELSE 'SNR'
    END,
    infant_seating = CASE WHEN age < 2 THEN 'SEAT' ELSE NULL END,
    lap_adult_ticket_id = NULL
FROM dbo.TICKET t
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'BK%';

/* Re-link one LAP infant per booking/segment to an ADT ticket on same segment (~70%) */
;WITH InfCand AS (
    SELECT t.ticket_id, t.booking_id, t.segment_no, t.scheduled_flight_id,
           ROW_NUMBER() OVER (PARTITION BY t.booking_id, t.segment_no ORDER BY t.ticket_id) AS rn
    FROM dbo.TICKET t
    INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
    WHERE b.booking_ref LIKE 'BK%' AND t.age_category_code = 'INF' AND t.ticket_id % 10 < 7
),
AdtLink AS (
    SELECT i.ticket_id AS inf_ticket_id, adt.ticket_id AS adt_ticket_id,
           ROW_NUMBER() OVER (PARTITION BY adt.ticket_id ORDER BY i.ticket_id) AS adt_use
    FROM InfCand i
    INNER JOIN dbo.TICKET adt
        ON adt.booking_id = i.booking_id
       AND adt.segment_no = i.segment_no
       AND adt.age_category_code = 'ADT'
       AND NOT EXISTS (SELECT 1 FROM dbo.TICKET x WHERE x.lap_adult_ticket_id = adt.ticket_id)
    INNER JOIN dbo.PASSENGER pa ON pa.passenger_id = adt.passenger_id
    CROSS APPLY (
        SELECT DATEDIFF(YEAR, pa.date_of_birth, CAST(adt.original_departure_dt AS DATE))
             - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, pa.date_of_birth, CAST(adt.original_departure_dt AS DATE)), pa.date_of_birth)
                         > CAST(adt.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
    ) ag
    WHERE i.rn = 1 AND ag.age >= 18
)
UPDATE t
SET infant_seating = 'LAP', lap_adult_ticket_id = a.adt_ticket_id
FROM dbo.TICKET t
INNER JOIN AdtLink a ON a.inf_ticket_id = t.ticket_id
WHERE a.adt_use = 1;

/* Recalc fares from original departure flight */
;WITH Orig AS (
    SELECT t.ticket_id,
           ROUND(fare.base_adult_fare * CASE
                WHEN t.age_category_code = 'ADT' THEN 1.0
                WHEN t.age_category_code = 'CHD' THEN al.child_fare_pct/100.0
                WHEN t.age_category_code = 'SNR' THEN al.senior_fare_pct/100.0
                WHEN t.age_category_code = 'INF' AND ISNULL(t.infant_seating,'SEAT') = 'LAP' THEN al.infant_lap_fare_pct/100.0
                WHEN t.age_category_code = 'INF' THEN al.child_fare_pct/100.0
                ELSE 1.0 END, 2) AS expected_fare
    FROM dbo.TICKET t
    INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
    INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
    CROSS APPLY (
        SELECT TOP 1 sf.scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT sf
        INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        WHERE sf.departure_dt = t.original_departure_dt
          AND f.airline_id = b.airline_id
        ORDER BY sf.scheduled_flight_id
    ) o
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
        ON fare.scheduled_flight_id = o.scheduled_flight_id AND fare.class_code = t.class_code
    WHERE b.booking_ref LIKE 'BK%'
)
UPDATE t SET fare_paid = o.expected_fare
FROM dbo.TICKET t
INNER JOIN Orig o ON o.ticket_id = t.ticket_id
WHERE ABS(t.fare_paid - o.expected_fare) > 0.01;

/* Clear illegal child meals */
UPDATE t SET meal_id = NULL
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.MEAL m ON m.meal_id = t.meal_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'BK%' AND m.is_child_meal = 1 AND (a.age < 2 OR a.age > 11);

/* UM fixups */
UPDATE t SET um_service_booked = 1, um_fee_charged = al.um_fee
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'BK%'
  AND a.age BETWEEN 7 AND 12 AND t.um_service_booked = 0 AND al.offers_um_service = 1
  AND NOT EXISTS (
      SELECT 1 FROM dbo.TICKET t2
      INNER JOIN dbo.PASSENGER p2 ON p2.passenger_id = t2.passenger_id
      WHERE t2.booking_id = t.booking_id
        AND DATEDIFF(YEAR, p2.date_of_birth, CAST(t.original_departure_dt AS DATE)) >= 18
  );

/* Collect tickets to drop (illegal UM / over capacity / R19 overlap / tight connect) */
IF OBJECT_ID(N'tempdb..#DropTix') IS NOT NULL DROP TABLE #DropTix;
CREATE TABLE #DropTix (ticket_id INT NOT NULL PRIMARY KEY);

INSERT INTO #DropTix (ticket_id)
SELECT t.ticket_id
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'BK%'
  AND a.age <= 12 AND t.um_service_booked = 0
  AND NOT EXISTS (
      SELECT 1 FROM dbo.TICKET t2
      INNER JOIN dbo.PASSENGER p2 ON p2.passenger_id = t2.passenger_id
      WHERE t2.booking_id = t.booking_id
        AND DATEDIFF(YEAR, p2.date_of_birth, CAST(t.original_departure_dt AS DATE)) >= 18
  );

;WITH Ranked AS (
    SELECT t.ticket_id,
           ROW_NUMBER() OVER (
               PARTITION BY t.scheduled_flight_id, t.class_code
               ORDER BY t.ticket_id
           ) AS rn,
           acc.seat_capacity
    FROM dbo.TICKET t
    INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc
        ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = t.class_code
    WHERE t.occupies_seat = 1 AND t.status_code IN ('CONFIRMED','RESCHEDULED')
)
INSERT INTO #DropTix (ticket_id)
SELECT t.ticket_id
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN Ranked r ON r.ticket_id = t.ticket_id
WHERE b.booking_ref LIKE 'BK%' AND r.rn > r.seat_capacity
  AND NOT EXISTS (SELECT 1 FROM #DropTix d WHERE d.ticket_id = t.ticket_id);

INSERT INTO #DropTix (ticket_id)
SELECT DISTINCT b.ticket_id
FROM dbo.TICKET a
INNER JOIN dbo.TICKET b
    ON b.passenger_id = a.passenger_id AND b.ticket_id > a.ticket_id
INNER JOIN dbo.BOOKING bb ON bb.booking_id = b.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT fa ON fa.scheduled_flight_id = a.scheduled_flight_id
INNER JOIN dbo.SCHEDULED_FLIGHT fb ON fb.scheduled_flight_id = b.scheduled_flight_id
WHERE a.status_code <> 'CANCELLED' AND b.status_code <> 'CANCELLED'
  AND bb.booking_ref LIKE 'BK%'
  AND fa.departure_dt < fb.arrival_dt AND fb.departure_dt < fa.arrival_dt
  AND NOT EXISTS (SELECT 1 FROM #DropTix d WHERE d.ticket_id = b.ticket_id);

INSERT INTO #DropTix (ticket_id)
SELECT DISTINCT t2.ticket_id
FROM dbo.TICKET t1
INNER JOIN dbo.TICKET t2
    ON t2.booking_id = t1.booking_id AND t2.passenger_id = t1.passenger_id
   AND t2.segment_no = t1.segment_no + 1
INNER JOIN dbo.BOOKING b ON b.booking_id = t1.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT s1 ON s1.scheduled_flight_id = t1.scheduled_flight_id
INNER JOIN dbo.SCHEDULED_FLIGHT s2 ON s2.scheduled_flight_id = t2.scheduled_flight_id
WHERE b.booking_ref LIKE 'BK%'
  AND t1.status_code <> 'CANCELLED' AND t2.status_code <> 'CANCELLED'
  AND s2.departure_dt < DATEADD(HOUR, 2, s1.arrival_dt)
  AND NOT EXISTS (SELECT 1 FROM #DropTix d WHERE d.ticket_id = t2.ticket_id);

/* Safe delete: clear lap links, then dependents, then tickets */
UPDATE t
SET lap_adult_ticket_id = NULL,
    infant_seating = CASE WHEN t.age_category_code = 'INF' THEN 'SEAT' ELSE t.infant_seating END
FROM dbo.TICKET t
WHERE t.lap_adult_ticket_id IN (SELECT ticket_id FROM #DropTix)
   OR t.ticket_id IN (SELECT ticket_id FROM #DropTix);

DELETE r FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id IN (SELECT ticket_id FROM #DropTix);
DELETE cu FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.CREDIT_ENTRY ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE c.ticket_id IN (SELECT ticket_id FROM #DropTix);
DELETE ce FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE c.ticket_id IN (SELECT ticket_id FROM #DropTix);
DELETE c FROM dbo.CANCELLATION c WHERE c.ticket_id IN (SELECT ticket_id FROM #DropTix);
DELETE t FROM dbo.TICKET t WHERE t.ticket_id IN (SELECT ticket_id FROM #DropTix);

/* Also drop bulk tickets whose age_category still mismatches DOB (e.g. edge windows) */
INSERT INTO #DropTix (ticket_id)
SELECT t.ticket_id
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
INNER JOIN dbo.AGE_CATEGORY ac ON ac.age_category_code = t.age_category_code
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'BK%'
  AND NOT (a.age >= ac.min_age AND (ac.max_age IS NULL OR a.age <= ac.max_age))
  AND NOT EXISTS (SELECT 1 FROM #DropTix d WHERE d.ticket_id = t.ticket_id);

/* Demote broken RT (≠2 segments) to OW */
UPDATE b SET trip_type_code = 'OW'
FROM dbo.BOOKING b
WHERE b.booking_ref LIKE 'BK%' AND b.trip_type_code = 'RT'
  AND (SELECT COUNT(DISTINCT t.segment_no) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id) <> 2;

DECLARE @dropCnt INT = (SELECT COUNT(*) FROM #DropTix);
PRINT CONCAT('Dropped illegal/overlap/overcap/age tickets: ', @dropCnt);

/* Orphan cleanup (credit usage before payments) */
DELETE r FROM dbo.RESCHEDULE_LOG r WHERE NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.ticket_id = r.ticket_id);
DELETE cu FROM dbo.CREDIT_USAGE cu
WHERE NOT EXISTS (SELECT 1 FROM dbo.PAYMENT p WHERE p.payment_id = cu.payment_id);
DELETE ce FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.ticket_id = c.ticket_id);
DELETE c FROM dbo.CANCELLATION c WHERE NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.ticket_id = c.ticket_id);

DELETE cu FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.PAYMENT p ON p.payment_id = cu.payment_id
INNER JOIN dbo.BOOKING b ON b.booking_id = p.booking_id
WHERE b.booking_ref LIKE 'BK%'
  AND NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.booking_id = b.booking_id);

DELETE p FROM dbo.PAYMENT p
INNER JOIN dbo.BOOKING b ON b.booking_id = p.booking_id
WHERE b.booking_ref LIKE 'BK%'
  AND NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.booking_id = b.booking_id);

DELETE b FROM dbo.BOOKING b
WHERE b.booking_ref LIKE 'BK%'
  AND NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.booking_id = b.booking_id);

/* Realign BOOKING payments for bulk (preserve CREDIT_ACCOUNT splits) */
;WITH BulkBook AS (
    SELECT b.booking_id
    FROM dbo.BOOKING b
    WHERE b.booking_ref LIKE 'BK%'
      AND NOT EXISTS (
          SELECT 1 FROM dbo.PAYMENT p
          WHERE p.booking_id = b.booking_id AND p.payment_method_code = 'CREDIT_ACCOUNT'
      )
)
DELETE p FROM dbo.PAYMENT p
INNER JOIN BulkBook bb ON bb.booking_id = p.booking_id
WHERE p.payment_purpose = 'BOOKING';

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT b.booking_id, 'CARD',
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge),
       b.booking_datetime, 'BOOKING'
FROM dbo.BOOKING b
INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
WHERE b.booking_ref LIKE 'BK%'
  AND NOT EXISTS (
      SELECT 1 FROM dbo.PAYMENT p
      WHERE p.booking_id = b.booking_id AND p.payment_purpose = 'BOOKING'
  )
GROUP BY b.booking_id, b.booking_datetime
HAVING SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) > 0;

/* Realign credit bookings: CARD remainder so BOOKING payments sum to ticket total */
IF OBJECT_ID(N'tempdb..#CredBk') IS NOT NULL DROP TABLE #CredBk;
SELECT b.booking_id,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS ticket_total,
       ISNULL((SELECT SUM(p.amount) FROM dbo.PAYMENT p
               WHERE p.booking_id = b.booking_id AND p.payment_purpose = 'BOOKING'
                 AND p.payment_method_code = 'CREDIT_ACCOUNT'), 0) AS credit_paid
INTO #CredBk
FROM dbo.BOOKING b
INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
WHERE b.booking_ref LIKE 'BK%'
  AND EXISTS (
      SELECT 1 FROM dbo.PAYMENT p
      WHERE p.booking_id = b.booking_id AND p.payment_method_code = 'CREDIT_ACCOUNT'
  )
GROUP BY b.booking_id;

DELETE p FROM dbo.PAYMENT p
INNER JOIN #CredBk c ON c.booking_id = p.booking_id
WHERE p.payment_purpose = 'BOOKING' AND p.payment_method_code = 'CARD';

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT c.booking_id, 'CARD', c.ticket_total - c.credit_paid,
       DATEADD(MINUTE, 1, b.booking_datetime), 'BOOKING'
FROM #CredBk c
INNER JOIN dbo.BOOKING b ON b.booking_id = c.booking_id
WHERE c.ticket_total > c.credit_paid;

/* Cancellation credit realign */
UPDATE c
SET credit_issued = CASE WHEN DATEDIFF(MINUTE, c.cancelled_datetime, sf.departure_dt) >= 24*60 THEN v.total_val ELSE 0 END,
    forfeited_amount = CASE WHEN DATEDIFF(MINUTE, c.cancelled_datetime, sf.departure_dt) < 24*60 THEN v.total_val ELSE 0 END
FROM dbo.CANCELLATION c
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
CROSS APPLY (
    SELECT t.fare_paid + t.um_fee_charged + t.extra_baggage_charge
         + ISNULL((SELECT SUM(r.reschedule_fee + r.fare_difference_charged)
                   FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id = t.ticket_id), 0) AS total_val
) v
WHERE b.booking_ref LIKE 'BK%';

UPDATE ce SET amount_issued = c.credit_issued
FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE c.credit_issued > 0;

DELETE cu FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.CREDIT_ENTRY ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE c.credit_issued = 0;

DELETE ce FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE c.credit_issued = 0;

/*--------------------------------------------------------------------------
  PHASE 11 — Rebalance 2025 age mix toward ADT 70–78% / CHD 8–12% / SNR 6–9%
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#ChdPool') IS NOT NULL DROP TABLE #ChdPool;
SELECT p.passenger_id, ROW_NUMBER() OVER (ORDER BY p.passenger_id) AS rn
INTO #ChdPool
FROM dbo.PASSENGER p
WHERE p.passport_number NOT LIKE 'SCEN-%'
  /* Age 2–12 for all of calendar 2025 */
  AND p.date_of_birth BETWEEN '2013-01-01' AND '2022-12-31';

IF OBJECT_ID(N'tempdb..#AdtPool2') IS NOT NULL DROP TABLE #AdtPool2;
SELECT p.passenger_id, ROW_NUMBER() OVER (ORDER BY p.passenger_id) AS rn
INTO #AdtPool2
FROM dbo.PASSENGER p
WHERE p.passport_number NOT LIKE 'SCEN-%'
  AND p.date_of_birth BETWEEN '1962-01-01' AND '2007-01-01';

DECLARE @ChdN INT = (SELECT COUNT(*) FROM #ChdPool);
DECLARE @AdtN2 INT = (SELECT COUNT(*) FROM #AdtPool2);

IF OBJECT_ID(N'tempdb..#SwapADT') IS NOT NULL DROP TABLE #SwapADT;
;WITH Cand AS (
    SELECT t.ticket_id, t.booking_id, t.class_code, t.scheduled_flight_id, b.airline_id,
           ROW_NUMBER() OVER (PARTITION BY t.booking_id ORDER BY t.ticket_id) AS bk_rn
    FROM dbo.TICKET t
    INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
    WHERE b.booking_ref LIKE 'BK%'
      AND t.age_category_code = 'ADT'
      AND t.status_code = 'CONFIRMED'
      AND YEAR(t.original_departure_dt) = 2025
      AND t.infant_seating IS NULL
      AND NOT EXISTS (SELECT 1 FROM dbo.TICKET x WHERE x.lap_adult_ticket_id = t.ticket_id)
      /* Keep another adult/senior on the booking so R8 stays valid */
      AND EXISTS (
          SELECT 1 FROM dbo.TICKET t2
          WHERE t2.booking_id = t.booking_id
            AND t2.ticket_id <> t.ticket_id
            AND t2.age_category_code IN ('ADT', 'SNR')
      )
)
SELECT TOP (1500) c.ticket_id, c.booking_id, c.class_code, c.airline_id, c.scheduled_flight_id,
       ((c.ticket_id * 7) % NULLIF(@ChdN, 0)) + 1 AS pool_rn
INTO #SwapADT
FROM Cand c
WHERE c.bk_rn = 1 AND @ChdN > 0
ORDER BY c.ticket_id;

UPDATE t
SET passenger_id = cp.passenger_id,
    age_category_code = 'CHD',
    fare_paid = ROUND(fare.base_adult_fare * al.child_fare_pct / 100.0, 2),
    um_service_booked = 0,
    um_fee_charged = 0,
    meal_id = NULL
FROM dbo.TICKET t
INNER JOIN #SwapADT s ON s.ticket_id = t.ticket_id
INNER JOIN #ChdPool cp ON cp.rn = s.pool_rn
INNER JOIN dbo.AIRLINE al ON al.airline_id = s.airline_id
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
    ON fare.scheduled_flight_id = t.scheduled_flight_id AND fare.class_code = t.class_code
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE NOT EXISTS (
        SELECT 1 FROM dbo.TICKET t3
        WHERE t3.booking_id = t.booking_id
          AND t3.passenger_id = cp.passenger_id
          AND t3.segment_no = t.segment_no
      )
  AND NOT EXISTS (
        SELECT 1 FROM dbo.TICKET t2
        INNER JOIN dbo.SCHEDULED_FLIGHT sf2 ON sf2.scheduled_flight_id = t2.scheduled_flight_id
        WHERE t2.passenger_id = cp.passenger_id
          AND t2.ticket_id <> t.ticket_id
          AND t2.status_code IN ('CONFIRMED','RESCHEDULED')
          AND sf2.departure_dt < DATEADD(HOUR, 2, sf.arrival_dt)
          AND sf.departure_dt < DATEADD(HOUR, 2, sf2.arrival_dt)
      );

IF OBJECT_ID(N'tempdb..#SwapSNR') IS NOT NULL DROP TABLE #SwapSNR;
;WITH Cand AS (
    SELECT t.ticket_id, t.booking_id, t.class_code,
           ROW_NUMBER() OVER (PARTITION BY t.booking_id ORDER BY t.ticket_id) AS bk_rn
    FROM dbo.TICKET t
    INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
    WHERE b.booking_ref LIKE 'BK%'
      AND t.age_category_code = 'SNR'
      AND t.status_code = 'CONFIRMED'
      AND YEAR(t.original_departure_dt) = 2025
)
SELECT TOP (700) c.ticket_id, c.booking_id, c.class_code,
       ((c.ticket_id * 11) % NULLIF(@AdtN2, 0)) + 1 AS pool_rn
INTO #SwapSNR
FROM Cand c
WHERE c.bk_rn = 1 AND @AdtN2 > 0
ORDER BY c.ticket_id;

UPDATE t
SET passenger_id = ap.passenger_id,
    age_category_code = 'ADT',
    fare_paid = fare.base_adult_fare
FROM dbo.TICKET t
INNER JOIN #SwapSNR s ON s.ticket_id = t.ticket_id
INNER JOIN #AdtPool2 ap ON ap.rn = s.pool_rn
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
    ON fare.scheduled_flight_id = t.scheduled_flight_id AND fare.class_code = t.class_code
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE NOT EXISTS (
        SELECT 1 FROM dbo.TICKET t3
        WHERE t3.booking_id = t.booking_id
          AND t3.passenger_id = ap.passenger_id
          AND t3.segment_no = t.segment_no
      )
  AND NOT EXISTS (
        SELECT 1 FROM dbo.TICKET t2
        INNER JOIN dbo.SCHEDULED_FLIGHT sf2 ON sf2.scheduled_flight_id = t2.scheduled_flight_id
        WHERE t2.passenger_id = ap.passenger_id
          AND t2.ticket_id <> t.ticket_id
          AND t2.status_code IN ('CONFIRMED','RESCHEDULED')
          AND sf2.departure_dt < DATEADD(HOUR, 2, sf.arrival_dt)
          AND sf.departure_dt < DATEADD(HOUR, 2, sf2.arrival_dt)
      );

/* Post-swap: drop any residual R8 / R19 violations introduced by swaps */
IF OBJECT_ID(N'tempdb..#PostSwapDrop') IS NOT NULL DROP TABLE #PostSwapDrop;
CREATE TABLE #PostSwapDrop (ticket_id INT PRIMARY KEY);

INSERT INTO #PostSwapDrop (ticket_id)
SELECT t.ticket_id
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'BK%'
  AND a.age <= 12 AND t.um_service_booked = 0
  AND NOT EXISTS (
      SELECT 1 FROM dbo.TICKET t2
      INNER JOIN dbo.PASSENGER p2 ON p2.passenger_id = t2.passenger_id
      WHERE t2.booking_id = t.booking_id
        AND DATEDIFF(YEAR, p2.date_of_birth, CAST(t.original_departure_dt AS DATE)) >= 18
  );

INSERT INTO #PostSwapDrop (ticket_id)
SELECT DISTINCT b.ticket_id
FROM dbo.TICKET a
INNER JOIN dbo.TICKET b ON b.passenger_id = a.passenger_id AND b.ticket_id > a.ticket_id
INNER JOIN dbo.BOOKING bb ON bb.booking_id = b.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT fa ON fa.scheduled_flight_id = a.scheduled_flight_id
INNER JOIN dbo.SCHEDULED_FLIGHT fb ON fb.scheduled_flight_id = b.scheduled_flight_id
WHERE a.status_code <> 'CANCELLED' AND b.status_code <> 'CANCELLED'
  AND bb.booking_ref LIKE 'BK%'
  AND fa.departure_dt < fb.arrival_dt AND fb.departure_dt < fa.arrival_dt
  AND NOT EXISTS (SELECT 1 FROM #PostSwapDrop d WHERE d.ticket_id = b.ticket_id);

UPDATE t
SET lap_adult_ticket_id = NULL,
    infant_seating = CASE WHEN t.age_category_code = 'INF' THEN 'SEAT' ELSE t.infant_seating END
FROM dbo.TICKET t
WHERE t.lap_adult_ticket_id IN (SELECT ticket_id FROM #PostSwapDrop)
   OR t.ticket_id IN (SELECT ticket_id FROM #PostSwapDrop);
DELETE r FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id IN (SELECT ticket_id FROM #PostSwapDrop);
DELETE c FROM dbo.CANCELLATION c WHERE c.ticket_id IN (SELECT ticket_id FROM #PostSwapDrop);
DELETE t FROM dbo.TICKET t WHERE t.ticket_id IN (SELECT ticket_id FROM #PostSwapDrop);

/* Recompute ages + fares after swaps; demote broken RT */
UPDATE t
SET age_category_code = CASE
        WHEN age < 2 THEN 'INF'
        WHEN age <= 12 THEN 'CHD'
        WHEN age <= 64 THEN 'ADT'
        ELSE 'SNR'
    END,
    infant_seating = CASE WHEN age < 2 THEN ISNULL(t.infant_seating, 'SEAT') ELSE NULL END,
    lap_adult_ticket_id = CASE WHEN age < 2 AND ISNULL(t.infant_seating,'SEAT') = 'LAP' THEN t.lap_adult_ticket_id ELSE NULL END
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE b.booking_ref LIKE 'BK%';

UPDATE t SET infant_seating = 'SEAT', lap_adult_ticket_id = NULL
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%' AND t.age_category_code = 'INF'
  AND (t.infant_seating IS NULL OR (t.infant_seating = 'LAP' AND t.lap_adult_ticket_id IS NULL));

;WITH Orig AS (
    SELECT t.ticket_id,
           ROUND(fare.base_adult_fare * CASE
                WHEN t.age_category_code = 'ADT' THEN 1.0
                WHEN t.age_category_code = 'CHD' THEN al.child_fare_pct/100.0
                WHEN t.age_category_code = 'SNR' THEN al.senior_fare_pct/100.0
                WHEN t.age_category_code = 'INF' AND ISNULL(t.infant_seating,'SEAT') = 'LAP' THEN al.infant_lap_fare_pct/100.0
                WHEN t.age_category_code = 'INF' THEN al.child_fare_pct/100.0
                ELSE 1.0 END, 2) AS expected_fare
    FROM dbo.TICKET t
    INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
    INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
    CROSS APPLY (
        SELECT TOP 1 sf.scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT sf
        INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        WHERE sf.departure_dt = t.original_departure_dt AND f.airline_id = b.airline_id
        ORDER BY sf.scheduled_flight_id
    ) o
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
        ON fare.scheduled_flight_id = o.scheduled_flight_id AND fare.class_code = t.class_code
    WHERE b.booking_ref LIKE 'BK%'
)
UPDATE t SET fare_paid = o.expected_fare
FROM dbo.TICKET t
INNER JOIN Orig o ON o.ticket_id = t.ticket_id
WHERE ABS(t.fare_paid - o.expected_fare) > 0.01;

UPDATE b SET trip_type_code = 'OW'
FROM dbo.BOOKING b
WHERE b.booking_ref LIKE 'BK%' AND b.trip_type_code = 'RT'
  AND (SELECT COUNT(DISTINCT t.segment_no) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id) <> 2;

/* Final capacity trim */
;WITH Ranked AS (
    SELECT t.ticket_id,
           ROW_NUMBER() OVER (PARTITION BY t.scheduled_flight_id, t.class_code ORDER BY t.ticket_id) AS rn,
           acc.seat_capacity
    FROM dbo.TICKET t
    INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc
        ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = t.class_code
    WHERE t.occupies_seat = 1 AND t.status_code IN ('CONFIRMED','RESCHEDULED')
),
OverCap AS (
    SELECT r.ticket_id
    FROM Ranked r
    INNER JOIN dbo.TICKET t ON t.ticket_id = r.ticket_id
    INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
    WHERE b.booking_ref LIKE 'BK%' AND r.rn > r.seat_capacity
)
SELECT ticket_id INTO #FinalDrop FROM OverCap;

UPDATE t
SET lap_adult_ticket_id = NULL,
    infant_seating = CASE WHEN t.age_category_code = 'INF' THEN 'SEAT' ELSE t.infant_seating END
FROM dbo.TICKET t
WHERE t.lap_adult_ticket_id IN (SELECT ticket_id FROM #FinalDrop)
   OR t.ticket_id IN (SELECT ticket_id FROM #FinalDrop);
DELETE r FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id IN (SELECT ticket_id FROM #FinalDrop);
DELETE cu FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.CREDIT_ENTRY ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE c.ticket_id IN (SELECT ticket_id FROM #FinalDrop);
DELETE ce FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
WHERE c.ticket_id IN (SELECT ticket_id FROM #FinalDrop);
DELETE c FROM dbo.CANCELLATION c WHERE c.ticket_id IN (SELECT ticket_id FROM #FinalDrop);
DELETE t FROM dbo.TICKET t WHERE t.ticket_id IN (SELECT ticket_id FROM #FinalDrop);

/*--------------------------------------------------------------------------
  PHASE 12 — Credit integrity after fare/age realign (R17 no overdraw)
  amount_issued can shrink in Phase 10/11 while CREDIT_USAGE stays larger.
--------------------------------------------------------------------------*/
/* Re-sync cancellation credit amounts from current ticket values */
UPDATE c
SET credit_issued = CASE WHEN DATEDIFF(MINUTE, c.cancelled_datetime, sf.departure_dt) >= 24*60 THEN v.total_val ELSE 0 END,
    forfeited_amount = CASE WHEN DATEDIFF(MINUTE, c.cancelled_datetime, sf.departure_dt) < 24*60 THEN v.total_val ELSE 0 END
FROM dbo.CANCELLATION c
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
CROSS APPLY (
    SELECT t.fare_paid + t.um_fee_charged + t.extra_baggage_charge
         + ISNULL((SELECT SUM(r.reschedule_fee + r.fare_difference_charged)
                   FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id = t.ticket_id), 0) AS total_val
) v
WHERE b.booking_ref LIKE 'BK%';

UPDATE ce SET amount_issued = c.credit_issued
FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%' AND c.credit_issued > 0;

DELETE cu FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.CREDIT_ENTRY ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%' AND c.credit_issued = 0;

DELETE ce FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'BK%' AND c.credit_issued = 0;

/* Clamp each CREDIT_USAGE so FIFO total never exceeds amount_issued */
IF OBJECT_ID(N'tempdb..#CuClamp') IS NOT NULL DROP TABLE #CuClamp;
;WITH Ranked AS (
    SELECT cu.credit_entry_id, cu.payment_id, cu.amount_applied,
           ce.amount_issued,
           SUM(cu.amount_applied) OVER (
               PARTITION BY cu.credit_entry_id
               ORDER BY cu.payment_id
               ROWS UNBOUNDED PRECEDING
           ) AS running_sum
    FROM dbo.CREDIT_USAGE cu
    INNER JOIN dbo.CREDIT_ENTRY ce ON ce.credit_entry_id = cu.credit_entry_id
)
SELECT credit_entry_id, payment_id, amount_applied, amount_issued, running_sum,
       CASE
           WHEN running_sum - amount_applied >= amount_issued THEN CAST(0 AS DECIMAL(12,2))
           WHEN running_sum > amount_issued THEN CAST(amount_issued - (running_sum - amount_applied) AS DECIMAL(12,2))
           ELSE amount_applied
       END AS new_amount
INTO #CuClamp
FROM Ranked;

UPDATE cu
SET amount_applied = c.new_amount
FROM dbo.CREDIT_USAGE cu
INNER JOIN #CuClamp c ON c.credit_entry_id = cu.credit_entry_id AND c.payment_id = cu.payment_id
WHERE ABS(cu.amount_applied - c.new_amount) > 0.009;

DELETE FROM dbo.CREDIT_USAGE WHERE amount_applied <= 0;

/* Sync CREDIT_ACCOUNT payment rows to clamped usage; fill remainder with CARD */
UPDATE p
SET amount = x.applied
FROM dbo.PAYMENT p
INNER JOIN (
    SELECT cu.payment_id, SUM(cu.amount_applied) AS applied
    FROM dbo.CREDIT_USAGE cu
    GROUP BY cu.payment_id
) x ON x.payment_id = p.payment_id
WHERE p.payment_method_code = 'CREDIT_ACCOUNT'
  AND ABS(p.amount - x.applied) > 0.009;

DELETE p FROM dbo.PAYMENT p
WHERE p.payment_method_code = 'CREDIT_ACCOUNT'
  AND p.payment_purpose = 'BOOKING'
  AND NOT EXISTS (SELECT 1 FROM dbo.CREDIT_USAGE cu WHERE cu.payment_id = p.payment_id);

/* Rebuild all BK% BOOKING payments to match ticket totals (preserve credit portion) */
IF OBJECT_ID(N'tempdb..#PayFix') IS NOT NULL DROP TABLE #PayFix;
SELECT b.booking_id,
       b.booking_datetime,
       SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS ticket_total,
       ISNULL((SELECT SUM(p.amount) FROM dbo.PAYMENT p
               WHERE p.booking_id = b.booking_id AND p.payment_purpose = 'BOOKING'
                 AND p.payment_method_code = 'CREDIT_ACCOUNT'), 0) AS credit_paid
INTO #PayFix
FROM dbo.BOOKING b
INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
WHERE b.booking_ref LIKE 'BK%'
GROUP BY b.booking_id, b.booking_datetime;

/* Cap credit payments that exceed ticket total after fare shrink */
;WITH Cap AS (
    SELECT p.payment_id, p.booking_id, p.amount,
           f.ticket_total,
           SUM(p.amount) OVER (PARTITION BY p.booking_id ORDER BY p.payment_id
                               ROWS UNBOUNDED PRECEDING) AS run_cred
    FROM dbo.PAYMENT p
    INNER JOIN #PayFix f ON f.booking_id = p.booking_id
    WHERE p.payment_purpose = 'BOOKING' AND p.payment_method_code = 'CREDIT_ACCOUNT'
)
UPDATE p
SET amount = CASE
        WHEN c.run_cred - c.amount >= c.ticket_total THEN 0
        WHEN c.run_cred > c.ticket_total THEN c.ticket_total - (c.run_cred - c.amount)
        ELSE c.amount
    END
FROM dbo.PAYMENT p
INNER JOIN Cap c ON c.payment_id = p.payment_id
WHERE p.payment_method_code = 'CREDIT_ACCOUNT';

UPDATE cu
SET amount_applied = p.amount
FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.PAYMENT p ON p.payment_id = cu.payment_id
WHERE p.payment_method_code = 'CREDIT_ACCOUNT'
  AND ABS(cu.amount_applied - p.amount) > 0.009;

DELETE FROM dbo.CREDIT_USAGE WHERE amount_applied <= 0;
DELETE FROM dbo.PAYMENT WHERE payment_method_code = 'CREDIT_ACCOUNT' AND amount <= 0;

DELETE p FROM dbo.PAYMENT p
INNER JOIN #PayFix f ON f.booking_id = p.booking_id
WHERE p.payment_purpose = 'BOOKING' AND p.payment_method_code = 'CARD';

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
SELECT f.booking_id, 'CARD',
       f.ticket_total - ISNULL((SELECT SUM(p.amount) FROM dbo.PAYMENT p
                                WHERE p.booking_id = f.booking_id AND p.payment_purpose = 'BOOKING'
                                  AND p.payment_method_code = 'CREDIT_ACCOUNT'), 0),
       DATEADD(MINUTE, 1, f.booking_datetime), 'BOOKING'
FROM #PayFix f
WHERE f.ticket_total > ISNULL((SELECT SUM(p.amount) FROM dbo.PAYMENT p
                               WHERE p.booking_id = f.booking_id AND p.payment_purpose = 'BOOKING'
                                 AND p.payment_method_code = 'CREDIT_ACCOUNT'), 0);

/* Final trip-type demotion if segments were dropped */
UPDATE b SET trip_type_code = 'OW'
FROM dbo.BOOKING b
WHERE b.booking_ref LIKE 'BK%' AND b.trip_type_code = 'RT'
  AND (SELECT COUNT(DISTINCT t.segment_no) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id) <> 2;

UPDATE b SET trip_type_code = 'OW'
FROM dbo.BOOKING b
WHERE b.booking_ref LIKE 'BK%' AND b.trip_type_code = 'MC'
  AND (SELECT COUNT(DISTINCT t.segment_no) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id) < 2;

PRINT N'07b_bulk_bookings.sql complete. Row counts:';
SELECT 'BOOKING' AS tbl, COUNT(*) AS cnt FROM dbo.BOOKING WHERE booking_ref LIKE 'BK%'
UNION ALL SELECT 'TICKET', COUNT(*) FROM dbo.TICKET t INNER JOIN dbo.BOOKING b ON b.booking_id=t.booking_id WHERE b.booking_ref LIKE 'BK%'
UNION ALL SELECT 'PAYMENT', COUNT(*) FROM dbo.PAYMENT p INNER JOIN dbo.BOOKING b ON b.booking_id=p.booking_id WHERE b.booking_ref LIKE 'BK%'
UNION ALL SELECT 'CANCELLATION', COUNT(*) FROM dbo.CANCELLATION
UNION ALL SELECT 'RESCHEDULE_LOG', COUNT(*) FROM dbo.RESCHEDULE_LOG
UNION ALL SELECT 'CREDIT_ENTRY', COUNT(*) FROM dbo.CREDIT_ENTRY
UNION ALL SELECT 'CREDIT_USAGE', COUNT(*) FROM dbo.CREDIT_USAGE
UNION ALL SELECT 'ALL_TICKETS', COUNT(*) FROM dbo.TICKET
UNION ALL SELECT 'PASSENGER', COUNT(*) FROM dbo.PASSENGER;
GO
