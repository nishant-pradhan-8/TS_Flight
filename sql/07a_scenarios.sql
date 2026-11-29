/*
================================================================================
  TSI_DB — 07a_scenarios.sql
  Hand-crafted scenario bookings SC-001 … with labelled comments.
  Future flights (Dec 2026+) kept CONFIRMED for live demos where required.
  Uses +08:00 throughout. Deterministic lookups by flight_number + date.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

/* Remove prior scenario data only (booking_ref like SC-%) */
DELETE cu FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.PAYMENT p ON p.payment_id = cu.payment_id
INNER JOIN dbo.BOOKING b ON b.booking_id = p.booking_id
WHERE b.booking_ref LIKE 'SC-%';

DELETE ce FROM dbo.CREDIT_ENTRY ce
INNER JOIN dbo.CANCELLATION c ON c.cancellation_id = ce.cancellation_id
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'SC-%';

DELETE c FROM dbo.CANCELLATION c
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'SC-%';

DELETE r FROM dbo.RESCHEDULE_LOG r
INNER JOIN dbo.TICKET t ON t.ticket_id = r.ticket_id
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'SC-%';

DELETE p FROM dbo.PAYMENT p
INNER JOIN dbo.BOOKING b ON b.booking_id = p.booking_id
WHERE b.booking_ref LIKE 'SC-%';

DELETE t FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE 'SC-%';

DELETE FROM dbo.BOOKING WHERE booking_ref LIKE 'SC-%';
GO

/* Dedicated scenario passengers with exact ages relative to Dec 2026 */
IF NOT EXISTS (SELECT 1 FROM dbo.PASSENGER WHERE passport_number = 'SCEN-INF-LAP')
INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number) VALUES
    ('Baby',   'Lapson',  '2025-08-01', 'SCEN-INF-LAP'),  /* age 1 INF Dec 2026 */
    ('Baby',   'Seatson', '2025-10-01', 'SCEN-INF-SEAT'), /* age 1 INF */
    ('Child',  'Eight',   '2018-10-01', 'SCEN-CHD-08'),   /* age 8 */
    ('Child',  'TwelveA', '2014-10-01', 'SCEN-CHD-12A'),  /* age 12 */
    ('Child',  'TwelveB', '2014-10-01', 'SCEN-CHD-12B'),  /* age 12 */
    ('Teen',   'Fifteen', '2011-10-01', 'SCEN-ADT-15'),   /* age 15 ADT */
    ('Teen',   'FifteenB','2011-10-01', 'SCEN-ADT-15B'),
    ('Child',  'Two',     '2024-10-01', 'SCEN-CHD-02'),   /* age 2 */
    ('Child',  'Eleven',  '2015-10-01', 'SCEN-CHD-11');   /* age 11 */

DECLARE @PInfLap INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-INF-LAP');
DECLARE @PInfSeat INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-INF-SEAT');
DECLARE @P8 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-CHD-08');
DECLARE @P12A INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-CHD-12A');
DECLARE @P12B INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-CHD-12B');
DECLARE @P15 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-ADT-15');
DECLARE @P15B INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-ADT-15B');
DECLARE @P2 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-CHD-02');
DECLARE @P11 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='SCEN-CHD-11');

DECLARE @KidsMac INT = (SELECT meal_id FROM dbo.MEAL WHERE meal_name = 'Kids Mac and Cheese');
DECLARE @KidsNug INT = (SELECT meal_id FROM dbo.MEAL WHERE meal_name = 'Kids Chicken Nuggets');
DECLARE @Chicken INT = (SELECT meal_id FROM dbo.MEAL WHERE meal_name = 'Grilled Chicken Breast');
DECLARE @Pasta INT = (SELECT meal_id FROM dbo.MEAL WHERE meal_name = 'Garden Vegetable Pasta');

/*==========================================================================
  S01 — Adult-only one-way Economy (MDA)
==========================================================================*/
DECLARE @sf1 INT = (
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.flight_number = 'MDA101' AND sf.departure_dt >= '2026-12-05 00:00:00 +08:00'
    ORDER BY sf.departure_dt
);
DECLARE @fare1 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf1 AND class_code = 'E');
DECLARE @dep1 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf1);

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-001', 1, 1, 'OW', DATEADD(DAY, -14, @dep1));
DECLARE @b1 INT = SCOPE_IDENTITY();

INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid, meal_id)
VALUES (@b1, 9, 1, @sf1, 'E', 'ADT', NULL, NULL, 'CONFIRMED', @dep1, @fare1, NULL); /* pax 9 = age 18 edge */

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b1, 'CARD', @fare1, DATEADD(DAY, -14, @dep1), 'BOOKING');

/*==========================================================================
  S02 — Family: 2 ADT + CHD + LAP INF + SEAT INF (MDA, future)
==========================================================================*/
DECLARE @sf2 INT = (
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.flight_number = 'MDA111' AND sf.departure_dt >= '2026-12-10 00:00:00 +08:00'
    ORDER BY sf.departure_dt
);
DECLARE @fare2 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf2 AND class_code = 'E');
DECLARE @dep2 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf2);
DECLARE @child2 DECIMAL(10,2) = ROUND(@fare2 * 0.75, 2);
DECLARE @lap2 DECIMAL(10,2) = ROUND(@fare2 * 0.10, 2);

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-002', 2, 1, 'OW', DATEADD(DAY, -20, @dep2));
DECLARE @b2 INT = SCOPE_IDENTITY();

/* Adults: passengers with adult DOBs — use IDs 30, 31 (synthetic adults) */
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid, meal_id)
VALUES
    (@b2, 30, 1, @sf2, 'E', 'ADT', 'CONFIRMED', @dep2, @fare2, @Pasta),
    (@b2, 31, 1, @sf2, 'E', 'ADT', 'CONFIRMED', @dep2, @fare2, NULL);
DECLARE @adtA INT = (SELECT ticket_id FROM dbo.TICKET WHERE booking_id = @b2 AND passenger_id = 30 AND segment_no = 1);

INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid, meal_id)
VALUES (@b2, 3, 1, @sf2, 'E', 'CHD', 'CONFIRMED', @dep2, @child2, @KidsMac); /* age 7 edge */

INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid)
VALUES
    (@b2, @PInfLap, 1, @sf2, 'E', 'INF', 'LAP', @adtA, 'CONFIRMED', @dep2, @lap2),
    (@b2, @PInfSeat, 1, @sf2, 'E', 'INF', 'SEAT', NULL, 'CONFIRMED', @dep2, @child2);

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b2, 'CARD', @fare2 + @fare2 + @child2 + @lap2 + @child2, DATEADD(DAY, -20, @dep2), 'BOOKING');

/*==========================================================================
  S03 — 12yo with adult (no UM) + 12yo with UM alone on CSK
==========================================================================*/
DECLARE @sf3a INT = (
    SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.flight_number = 'MDA101' AND sf.departure_dt >= '2026-12-15 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep3a DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf3a);
DECLARE @fare3a DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf3a AND class_code = 'E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-003', 3, 1, 'OW', DATEADD(DAY, -10, @dep3a));
DECLARE @b3 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid)
VALUES
    (@b3, 9, 1, @sf3a, 'E', 'ADT', 'CONFIRMED', @dep3a, @fare3a), /* age-18 edge adult */
    (@b3, @P12A, 1, @sf3a, 'E', 'CHD', 'CONFIRMED', @dep3a, ROUND(@fare3a * 0.75, 2)); /* age 12 with adult */
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b3, 'CASH', @fare3a + ROUND(@fare3a * 0.75, 2), DATEADD(DAY, -10, @dep3a), 'BOOKING');

DECLARE @sf3b INT = (
    SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.flight_number = 'CSK201' AND sf.departure_dt >= '2026-12-15 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep3b DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf3b);
DECLARE @fare3b DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf3b AND class_code = 'E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-004', 4, 2, 'OW', DATEADD(DAY, -10, @dep3b));
DECLARE @b4 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid, um_service_booked, um_fee_charged)
VALUES (@b4, @P12B, 1, @sf3b, 'E', 'CHD', 'CONFIRMED', @dep3b, ROUND(@fare3b * 0.70, 2), 1, 95.00); /* age 12 UM */
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b4, 'CARD', ROUND(@fare3b * 0.70, 2) + 95.00, DATEADD(DAY, -10, @dep3b), 'BOOKING');

/*==========================================================================
  S04 — 8yo UM mandatory (MDA)  — passenger age ~8: DOB 2018-06-15 = pax 14 is age 7 on 2025;
  create dedicated: use pax with DOB for age 8 on Dec 2026 → DOB ~2018-12-01 → use pax 40 adjusted
  We use passenger 14 (DOB 2018-06-15) on a Dec 2026 flight → age 8.
==========================================================================*/
DECLARE @sf4 INT = (
    SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.flight_number = 'MDA112' AND sf.departure_dt >= '2026-12-20 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep4 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf4);
DECLARE @fare4 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf4 AND class_code = 'E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-005', 5, 1, 'OW', DATEADD(DAY, -7, @dep4));
DECLARE @b5 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid, um_service_booked, um_fee_charged)
VALUES (@b5, @P8, 1, @sf4, 'E', 'CHD', 'CONFIRMED', @dep4, ROUND(@fare4 * 0.75, 2), 1, 85.00);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b5, 'CARD', ROUND(@fare4 * 0.75, 2) + 85.00, DATEADD(DAY, -7, @dep4), 'BOOKING');

/*==========================================================================
  S05 — 15yo with UM and 15yo without UM (PNE offers UM)
  Age 15 on Dec 2026 → DOB ~2011. Use pax 50 and 51 (adult-range synthetic → override via known IDs)
  Passengers 7 (age 16 edge) used as ~15–16; for exact 15 we use DOB-based IDs from bulk range.
==========================================================================*/
DECLARE @sf5 INT = (
    SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.flight_number = 'PNE311' AND sf.departure_dt >= '2026-12-08 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep5 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf5);
DECLARE @fare5 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf5 AND class_code = 'E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-006', 6, 3, 'OW', DATEADD(DAY, -12, @dep5));
DECLARE @b6 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid, um_service_booked, um_fee_charged)
VALUES (@b6, @P15, 1, @sf5, 'E', 'ADT', 'CONFIRMED', @dep5, @fare5, 1, 75.00); /* age 15 with optional UM */

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-007', 7, 3, 'OW', DATEADD(DAY, -12, @dep5));
DECLARE @b7 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid, um_service_booked, um_fee_charged)
VALUES (@b7, @P15B, 1, @sf5, 'E', 'ADT', 'CONFIRMED', @dep5, @fare5, 0, 0); /* age 15 without UM */
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b6, 'CARD', @fare5 + 75.00, DATEADD(DAY, -12, @dep5), 'BOOKING'),
       (@b7, 'CARD', @fare5, DATEADD(DAY, -12, @dep5), 'BOOKING');

/*==========================================================================
  S06 — 17 and 18 alone (no UM) — SC already covers 17 in SC-007; add 18
==========================================================================*/
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-008', 8, 3, 'OW', DATEADD(DAY, -12, @dep5));
DECLARE @b8 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid)
VALUES (@b8, 9, 1, @sf5, 'E', 'ADT', 'CONFIRMED', @dep5, @fare5);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b8, 'CARD', @fare5, DATEADD(DAY, -12, @dep5), 'BOOKING');

/*==========================================================================
  S07 — Booking exactly at MDA max_pax = 10 (infants counted)
==========================================================================*/
DECLARE @sf7 INT = (
    SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.flight_number = 'MDA121' AND sf.departure_dt >= '2027-01-10 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep7 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf7);
DECLARE @fare7 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf7 AND class_code = 'E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-009', 9, 1, 'OW', DATEADD(DAY, -30, @dep7));
DECLARE @b9 INT = SCOPE_IDENTITY();

;WITH P AS (
    SELECT passenger_id, ROW_NUMBER() OVER (ORDER BY passenger_id) AS rn
    FROM dbo.PASSENGER
    WHERE date_of_birth <= DATEADD(YEAR, -18, CAST(@dep7 AS DATE))
      AND date_of_birth > DATEADD(YEAR, -64, CAST(@dep7 AS DATE))
      AND passport_number NOT LIKE 'SCEN-%'
)
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
    status_code, original_departure_dt, fare_paid)
SELECT @b9, passenger_id, 1, @sf7, 'E', 'ADT', 'CONFIRMED', @dep7, @fare7
FROM P WHERE rn BETWEEN 1 AND 10;

INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b9, 'CARD', @fare7 * 10, DATEADD(DAY, -30, @dep7), 'BOOKING');

/*==========================================================================
  S08 — Sold-out scheduled flight+class (fill Economy on a small aircraft)
  Use HBJ-E175 economy-only capacity 80 — fill later in bulk; here fill a
  CSK-E190 (96 seats) partially + mark a specific small-capacity flight full.
  Strategy: pick EQW-B737 Economy 160 is large; use CSK-E190 E=96.
  We'll insert enough CONFIRMED tickets in SC-010 and note bulk finishes fill.
  For exact sell-out: insert capacity count of seats on one SF.
==========================================================================*/
DECLARE @sf8 INT = (
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = 'E'
    WHERE f.flight_number = 'CSK201'
      AND sf.departure_dt >= '2027-02-01 00:00:00 +08:00'
      AND acc.seat_capacity <= 96
    ORDER BY sf.departure_dt
);
DECLARE @cap8 INT = (
    SELECT acc.seat_capacity FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = 'E'
    WHERE sf.scheduled_flight_id = @sf8
);
DECLARE @dep8 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf8);
DECLARE @fare8 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf8 AND class_code = 'E');

/* Fill in chunks of max_pax=8 for CSK — adults only (DOB <= dep-18y) */
DECLARE @need INT = @cap8;
DECLARE @chunk INT;
DECLARE @bi INT;
DECLARE @ci INT = 10;
DECLARE @bref VARCHAR(10);
DECLARE @paxOffset INT = 0;

IF OBJECT_ID(N'tempdb..#SoldOutAdults') IS NOT NULL DROP TABLE #SoldOutAdults;
SELECT passenger_id, ROW_NUMBER() OVER (ORDER BY passenger_id) AS rn
INTO #SoldOutAdults
FROM dbo.PASSENGER
WHERE date_of_birth <= DATEADD(YEAR, -18, CAST(@dep8 AS DATE))
  AND date_of_birth > DATEADD(YEAR, -64, CAST(@dep8 AS DATE))
  AND passport_number NOT LIKE 'SCEN-%';

WHILE @need > 0
BEGIN
    SET @chunk = CASE WHEN @need > 8 THEN 8 ELSE @need END;
    SET @bref = CONCAT('SC-', RIGHT(CONCAT('00', @ci), 3));
    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES (@bref, ((@ci % 50) + 1), 2, 'OW', DATEADD(DAY, -40, @dep8));
    SET @bi = SCOPE_IDENTITY();

    INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
        status_code, original_departure_dt, fare_paid)
    SELECT @bi, passenger_id, 1, @sf8, 'E', 'ADT', 'CONFIRMED', @dep8, @fare8
    FROM #SoldOutAdults
    WHERE rn BETWEEN @paxOffset + 1 AND @paxOffset + @chunk;

    INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
    VALUES (@bi, 'CARD', @fare8 * @chunk, DATEADD(DAY, -40, @dep8), 'BOOKING');

    SET @paxOffset = @paxOffset + @chunk;
    SET @need = @need - @chunk;
    SET @ci = @ci + 1;
END

PRINT CONCAT('S08 sold-out SF=', @sf8, ' capacity=', @cap8, ' last booking SC-', RIGHT(CONCAT('00', @ci-1), 3));

/*==========================================================================
  S09 Round-trip MDA SIN-KUL / KUL-SIN
==========================================================================*/
DECLARE @sf9a INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA101' AND sf.departure_dt>='2027-03-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep9a DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf9a);
DECLARE @sf9b INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA102' AND sf.departure_dt > DATEADD(DAY,1,@dep9a) ORDER BY sf.departure_dt);
DECLARE @dep9b DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf9b);
DECLARE @fare9a DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf9a AND class_code='E');
DECLARE @fare9b DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf9b AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-040', 11, 1, 'RT', DATEADD(DAY,-21,@dep9a));
DECLARE @b40 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b40, 33, 1, @sf9a, 'E', 'ADT', 'CONFIRMED', @dep9a, @fare9a),
       (@b40, 33, 2, @sf9b, 'E', 'ADT', 'CONFIRMED', @dep9b, @fare9b);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b40, 'CARD', @fare9a+@fare9b, DATEADD(DAY,-21,@dep9a), 'BOOKING');

/*==========================================================================
  S10 Multi-city 3 segments SIN-BKK-HKG-SIN on PNE (approx chain)
==========================================================================*/
DECLARE @sf10a INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='PNE311' AND sf.departure_dt>='2027-04-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
/* PNE311 is SIN-HKG; use MDA111 SIN-BKK, PNE312 HKG-SIN — adjust to connected: SIN-BKK, BKK-KUL, KUL-SIN */
DECLARE @mc1 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA111' AND sf.departure_dt>='2027-04-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dmc1 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@mc1);
DECLARE @mc2 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA102' /* KUL-SIN wrong */ AND 1=0);
/* Use CSK221 BKK-KUL after MDA111 arrives, then MDA102 KUL-SIN — but same airline required: all MDA */
SET @mc2 = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA112' AND sf.departure_dt > DATEADD(HOUR,6,@dmc1) ORDER BY sf.departure_dt);
/* MDA111 SIN-BKK, need BKK-X on MDA — use return MDA112 BKK-SIN as 2-seg only for S10 use 3 via SIN-HKG-SYD not possible same airline easily.
   Use: MDA111 SIN-BKK, MDA112 BKK-SIN, MDA101 SIN-KUL as multi-city chain cities SIN→BKK→SIN→KUL */
DECLARE @dmc2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@mc2);
DECLARE @mc3 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA101' AND sf.departure_dt > DATEADD(HOUR,6,@dmc2) ORDER BY sf.departure_dt);
DECLARE @dmc3 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@mc3);
DECLARE @fmc1 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@mc1 AND class_code='B');
DECLARE @fmc2 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@mc2 AND class_code='B');
DECLARE @fmc3 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@mc3 AND class_code='B');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-041', 12, 1, 'MC', DATEADD(DAY,-45,@dmc1));
DECLARE @b41 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b41, 34, 1, @mc1, 'B', 'ADT', 'CONFIRMED', @dmc1, @fmc1),
       (@b41, 34, 2, @mc2, 'B', 'ADT', 'CONFIRMED', @dmc2, @fmc2),
       (@b41, 34, 3, @mc3, 'B', 'ADT', 'CONFIRMED', @dmc3, @fmc3);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b41, 'CARD', @fmc1+@fmc2+@fmc3, DATEADD(DAY,-45,@dmc1), 'BOOKING');

/*==========================================================================
  S11 — Multi-city shared date: several passengers same airline same MC date
==========================================================================*/
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-042', 13, 1, 'MC', DATEADD(DAY,-45,@dmc1));
DECLARE @b42 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b42, 35, 1, @mc1, 'B', 'ADT', 'CONFIRMED', @dmc1, @fmc1),
       (@b42, 35, 2, @mc2, 'B', 'ADT', 'CONFIRMED', @dmc2, @fmc2),
       (@b42, 35, 3, @mc3, 'B', 'ADT', 'CONFIRMED', @dmc3, @fmc3);
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-043', 14, 1, 'MC', DATEADD(DAY,-45,@dmc1));
DECLARE @b43 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b43, 36, 1, @mc1, 'B', 'ADT', 'CONFIRMED', @dmc1, @fmc1),
       (@b43, 36, 2, @mc2, 'B', 'ADT', 'CONFIRMED', @dmc2, @fmc2),
       (@b43, 36, 3, @mc3, 'B', 'ADT', 'CONFIRMED', @dmc3, @fmc3);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b42, 'CARD', @fmc1+@fmc2+@fmc3, DATEADD(DAY,-45,@dmc1), 'BOOKING'),
       (@b43, 'CARD', @fmc1+@fmc2+@fmc3, DATEADD(DAY,-45,@dmc1), 'BOOKING');

/*==========================================================================
  S12 Senior + 64yo adult boundary
==========================================================================*/
DECLARE @sf12 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA131' AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep12 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf12);
DECLARE @fare12 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf12 AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-044', 15, 1, 'OW', DATEADD(DAY,-10,@dep12));
DECLARE @b44 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b44, 10, 1, @sf12, 'E', 'ADT', 'CONFIRMED', @dep12, @fare12), /* 64 */
       (@b44, 11, 1, @sf12, 'E', 'SNR', 'CONFIRMED', @dep12, ROUND(@fare12*0.80,2)); /* 65 */
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b44, 'CARD', @fare12 + ROUND(@fare12*0.80,2), DATEADD(DAY,-10,@dep12), 'BOOKING');

/*==========================================================================
  S13 Wheelchair on MDA
==========================================================================*/
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-045', 16, 1, 'OW', DATEADD(DAY,-10,@dep12));
DECLARE @b45 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid, wheelchair_requested)
VALUES (@b45, 37, 1, @sf12, 'E', 'ADT', 'CONFIRMED', @dep12, @fare12, 1);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b45, 'CARD', @fare12, DATEADD(DAY,-10,@dep12), 'BOOKING');

/*==========================================================================
  S14 Child meals ages 2 and 11; age 12 regular meal
==========================================================================*/
DECLARE @sf14 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA133' AND sf.departure_dt>='2026-12-12 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep14 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf14);
DECLARE @fare14 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf14 AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-046', 17, 1, 'OW', DATEADD(DAY,-15,@dep14));
DECLARE @b46 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid, meal_id)
VALUES
    (@b46, 38, 1, @sf14, 'E', 'ADT', 'CONFIRMED', @dep14, @fare14, NULL),
    (@b46, @P2,  1, @sf14, 'E', 'CHD', 'CONFIRMED', @dep14, ROUND(@fare14*0.75,2), @KidsMac),  /* age 2 */
    (@b46, @P11, 1, @sf14, 'E', 'CHD', 'CONFIRMED', @dep14, ROUND(@fare14*0.75,2), @KidsNug),  /* age 11 */
    (@b46, @P12A,1, @sf14, 'E', 'CHD', 'CONFIRMED', @dep14, ROUND(@fare14*0.75,2), @Chicken); /* age 12 regular — same pax OK across bookings */
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b46, 'CARD', @fare14 + 3*ROUND(@fare14*0.75,2), DATEADD(DAY,-15,@dep14), 'BOOKING');

/*==========================================================================
  S15 Extra baggage
==========================================================================*/
INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-047', 18, 1, 'OW', DATEADD(DAY,-15,@dep14));
DECLARE @b47 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid, extra_baggage_kg, extra_baggage_charge)
VALUES (@b47, 39, 1, @sf14, 'E', 'ADT', 'CONFIRMED', @dep14, @fare14, 5.0, 60.00); /* 5*12 */
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b47, 'CARD', @fare14 + 60.00, DATEADD(DAY,-15,@dep14), 'BOOKING');

/*==========================================================================
  S16 Cancellations >24h credit and <24h forfeit (2025 flights)
==========================================================================*/
DECLARE @sf16 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA101' AND sf.departure_dt BETWEEN '2025-06-01 00:00:00 +08:00' AND '2025-06-30 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep16 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf16);
DECLARE @fare16 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf16 AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-048', 19, 1, 'OW', DATEADD(DAY,-30,@dep16));
DECLARE @b48 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b48, 40, 1, @sf16, 'E', 'ADT', 'CANCELLED', @dep16, @fare16);
DECLARE @t48 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b48, 'CARD', @fare16, DATEADD(DAY,-30,@dep16), 'BOOKING');
INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
VALUES (@t48, DATEADD(HOUR, -25, @dep16), @fare16, 0);
DECLARE @c48 INT = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date)
SELECT 19, CAST(DATEADD(HOUR,-25,@dep16) AS DATE)
WHERE NOT EXISTS (SELECT 1 FROM dbo.CREDIT_ACCOUNT WHERE customer_id=19);
DECLARE @ca19 INT = (SELECT credit_account_id FROM dbo.CREDIT_ACCOUNT WHERE customer_id=19);
INSERT INTO dbo.CREDIT_ENTRY (credit_account_id, cancellation_id, amount_issued, issue_date)
VALUES (@ca19, @c48, @fare16, CAST(DATEADD(HOUR,-25,@dep16) AS DATE));

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-049', 20, 1, 'OW', DATEADD(DAY,-30,@dep16));
DECLARE @b49 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b49, 41, 1, @sf16, 'E', 'ADT', 'CANCELLED', @dep16, @fare16);
DECLARE @t49 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b49, 'CARD', @fare16, DATEADD(DAY,-30,@dep16), 'BOOKING');
INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
VALUES (@t49, DATEADD(HOUR, -23, @dep16), 0, @fare16);

/*==========================================================================
  S17 Credit usage patterns — valid unused (from SC-048), partial, full, expired
==========================================================================*/
/* Expired unused: cancel a 2024-ish / early 2025 ticket with credit issued 2024 → expiry before 2026-11-24
   Use Jan 2025 departure cancelled Dec 2024 conceptually — issue_date 2024-12-01 expires 2025-12-01 still valid...
   Need issue_date <= 2025-11-23 for expiry before 2026-11-24. Use cancellation on 2025-01-10 flight. */
DECLARE @sf17 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA102' AND sf.departure_dt BETWEEN '2025-02-01 00:00:00 +08:00' AND '2025-02-28 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep17 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf17);
DECLARE @fare17 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf17 AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-050', 21, 1, 'OW', DATEADD(DAY,-20,@dep17));
DECLARE @b50 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b50, 42, 1, @sf17, 'E', 'ADT', 'CANCELLED', @dep17, @fare17);
DECLARE @t50 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b50, 'CARD', @fare17, DATEADD(DAY,-20,@dep17), 'BOOKING');
INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
VALUES (@t50, DATEADD(DAY,-5,@dep17), @fare17, 0);
DECLARE @c50 INT = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date)
SELECT 21, CAST(DATEADD(DAY,-5,@dep17) AS DATE) WHERE NOT EXISTS (SELECT 1 FROM dbo.CREDIT_ACCOUNT WHERE customer_id=21);
DECLARE @ca21 INT=(SELECT credit_account_id FROM dbo.CREDIT_ACCOUNT WHERE customer_id=21);
/* Force expired: set issue_date to 2024-11-01 via insert — but cancellation is 2025; we document issue_date 2024-11-20 */
INSERT INTO dbo.CREDIT_ENTRY (credit_account_id, cancellation_id, amount_issued, issue_date)
VALUES (@ca21, @c50, @fare17, '2024-11-20'); /* expires 2025-11-20 < 2026-11-24 */

/* Partial use: customer 22 cancels then applies part of credit to later booking */
DECLARE @sf17b INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA111' AND sf.departure_dt BETWEEN '2025-04-01 00:00:00 +08:00' AND '2025-04-30 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep17b DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf17b);
DECLARE @fare17b DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf17b AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-051', 22, 1, 'OW', DATEADD(DAY,-25,@dep17b));
DECLARE @b51 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b51, 43, 1, @sf17b, 'E', 'ADT', 'CANCELLED', @dep17b, @fare17b);
DECLARE @t51 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b51, 'CARD', @fare17b, DATEADD(DAY,-25,@dep17b), 'BOOKING');
INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
VALUES (@t51, DATEADD(DAY,-10,@dep17b), @fare17b, 0);
DECLARE @c51 INT = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date)
SELECT 22, CAST(DATEADD(DAY,-10,@dep17b) AS DATE) WHERE NOT EXISTS (SELECT 1 FROM dbo.CREDIT_ACCOUNT WHERE customer_id=22);
DECLARE @ca22 INT=(SELECT credit_account_id FROM dbo.CREDIT_ACCOUNT WHERE customer_id=22);
INSERT INTO dbo.CREDIT_ENTRY (credit_account_id, cancellation_id, amount_issued, issue_date)
VALUES (@ca22, @c51, @fare17b, CAST(DATEADD(DAY,-10,@dep17b) AS DATE));
DECLARE @ce51 INT = SCOPE_IDENTITY();

DECLARE @sf17c INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA112' AND sf.departure_dt BETWEEN '2025-08-01 00:00:00 +08:00' AND '2025-08-31 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep17c DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf17c);
DECLARE @fare17c DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf17c AND class_code='E');
DECLARE @partial DECIMAL(10,2) = ROUND(@fare17b / 2, 2);
DECLARE @remain DECIMAL(10,2) = @fare17c - @partial;

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-052', 22, 1, 'OW', DATEADD(DAY,-14,@dep17c));
DECLARE @b52 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b52, 44, 1, @sf17c, 'E', 'ADT', 'CONFIRMED', @dep17c, @fare17c);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b52, 'CREDIT_ACCOUNT', @partial, DATEADD(DAY,-14,@dep17c), 'BOOKING');
DECLARE @pay52 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b52, 'CARD', @remain, DATEADD(MINUTE,1,DATEADD(DAY,-14,@dep17c)), 'BOOKING');
INSERT INTO dbo.CREDIT_USAGE (credit_entry_id, payment_id, amount_applied)
VALUES (@ce51, @pay52, @partial);

/* Fully used: cancel then apply entire credit to a later booking of equal fare */
DECLARE @sf17d INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA131' AND sf.departure_dt BETWEEN '2025-05-01 00:00:00 +08:00' AND '2025-05-31 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep17d DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf17d);
DECLARE @fare17d DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf17d AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-057', 27, 1, 'OW', DATEADD(DAY,-20,@dep17d));
DECLARE @b57 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b57, 46, 1, @sf17d, 'E', 'ADT', 'CANCELLED', @dep17d, @fare17d);
DECLARE @t57 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b57, 'CARD', @fare17d, DATEADD(DAY,-20,@dep17d), 'BOOKING');
INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
VALUES (@t57, DATEADD(DAY,-5,@dep17d), @fare17d, 0);
DECLARE @c57 INT = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date)
SELECT 27, CAST(DATEADD(DAY,-5,@dep17d) AS DATE) WHERE NOT EXISTS (SELECT 1 FROM dbo.CREDIT_ACCOUNT WHERE customer_id=27);
DECLARE @ca27 INT=(SELECT credit_account_id FROM dbo.CREDIT_ACCOUNT WHERE customer_id=27);
INSERT INTO dbo.CREDIT_ENTRY (credit_account_id, cancellation_id, amount_issued, issue_date)
VALUES (@ca27, @c57, @fare17d, CAST(DATEADD(DAY,-5,@dep17d) AS DATE));
DECLARE @ce57 INT = SCOPE_IDENTITY();

/* Later flight with the same Economy base so credit covers the whole fare (fully used) */
DECLARE @sf17e INT = (
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
        ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = 1
      AND sf.departure_dt > @dep17d
      AND sf.departure_dt <= DATEADD(YEAR, 1, @dep17d)
      AND fare.base_adult_fare = @fare17d
    ORDER BY sf.departure_dt
);
DECLARE @dep17e DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf17e);
/* Credit from SC-057 is issued at DATEADD(DAY,-5,@dep17d). SC-058 must pay on/after
   that issue instant (R17 before-issue). When the next equal-fare flight is only a day
   later, DATEADD(DAY,-14,@dep17e) can fall BEFORE issue — clamp booking/payment up. */
DECLARE @issue57 DATETIMEOFFSET(0) = DATEADD(DAY,-5,@dep17d);
DECLARE @book58 DATETIMEOFFSET(0) = DATEADD(DAY,-14,@dep17e);
IF @book58 < DATEADD(HOUR, 1, @issue57)
    SET @book58 = DATEADD(HOUR, 1, @issue57);
IF @book58 >= @dep17e
    SET @book58 = DATEADD(HOUR, -2, @dep17e);

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-058', 27, 1, 'OW', @book58);
DECLARE @b58 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b58, 49, 1, @sf17e, 'E', 'ADT', 'CONFIRMED', @dep17e, @fare17d);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b58, 'CREDIT_ACCOUNT', @fare17d, @book58, 'BOOKING');
DECLARE @pay58 INT = SCOPE_IDENTITY();
INSERT INTO dbo.CREDIT_USAGE (credit_entry_id, payment_id, amount_applied)
VALUES (@ce57, @pay58, @fare17d);

/*==========================================================================
  S18 Reschedule once, twice, and leave eligible alternatives
==========================================================================*/
DECLARE @sf18o INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA101' AND sf.departure_dt BETWEEN '2025-09-01 00:00:00 +08:00' AND '2025-09-15 00:00:00 +08:00' ORDER BY sf.departure_dt);
DECLARE @dep18o DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf18o);
DECLARE @sf18n INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA101' AND sf.departure_dt > @dep18o AND sf.departure_dt < DATEADD(YEAR,1,@dep18o) ORDER BY sf.departure_dt);
DECLARE @dep18n DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf18n);
DECLARE @fare18o DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf18o AND class_code='E');
DECLARE @fare18n DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf18n AND class_code='E');
DECLARE @rsfee DECIMAL(8,2)=(SELECT reschedule_fee FROM dbo.AIRLINE_CLASS_POLICY WHERE airline_id=1 AND class_code='E');
DECLARE @fdiff DECIMAL(10,2)=CASE WHEN @fare18n>@fare18o THEN @fare18n-@fare18o ELSE 0 END;

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-053', 23, 1, 'OW', DATEADD(DAY,-40,@dep18o));
DECLARE @b53 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b53, 45, 1, @sf18n, 'E', 'ADT', 'RESCHEDULED', @dep18o, @fare18o);
DECLARE @t53 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b53, 'CARD', @fare18o, DATEADD(DAY,-40,@dep18o), 'BOOKING');
INSERT INTO dbo.RESCHEDULE_LOG (ticket_id, old_scheduled_flight_id, new_scheduled_flight_id, requested_datetime, reschedule_fee, fare_difference_charged)
VALUES (@t53, @sf18o, @sf18n, DATEADD(HOUR,-30,@dep18o), @rsfee, @fdiff);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b53, 'CARD', @rsfee+@fdiff, DATEADD(HOUR,-30,@dep18o), 'RESCHEDULE');

/* Double reschedule */
DECLARE @sf18n2 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA101' AND sf.departure_dt > @dep18n AND sf.departure_dt < DATEADD(YEAR,1,@dep18o) ORDER BY sf.departure_dt);
DECLARE @dep18n2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf18n2);
DECLARE @fare18n2 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf18n2 AND class_code='E');
DECLARE @fdiff2 DECIMAL(10,2)=CASE WHEN @fare18n2>@fare18n THEN @fare18n2-@fare18n ELSE 0 END;

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-054', 24, 1, 'OW', DATEADD(DAY,-40,@dep18o));
DECLARE @b54 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b54, 46, 1, @sf18n2, 'E', 'ADT', 'RESCHEDULED', @dep18o, @fare18o);
DECLARE @t54 INT = SCOPE_IDENTITY();
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b54, 'CARD', @fare18o, DATEADD(DAY,-40,@dep18o), 'BOOKING');
INSERT INTO dbo.RESCHEDULE_LOG (ticket_id, old_scheduled_flight_id, new_scheduled_flight_id, requested_datetime, reschedule_fee, fare_difference_charged)
VALUES (@t54, @sf18o, @sf18n, DATEADD(HOUR,-48,@dep18o), @rsfee, @fdiff),
       (@t54, @sf18n, @sf18n2, DATEADD(HOUR,-36,@dep18n), @rsfee, @fdiff2);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b54, 'CARD', @rsfee+@fdiff, DATEADD(HOUR,-48,@dep18o), 'RESCHEDULE'),
       (@b54, 'CARD', @rsfee+@fdiff2, DATEADD(HOUR,-36,@dep18n), 'RESCHEDULE');

/*==========================================================================
  S19 Passenger across bookings / 2025 multi-airline
==========================================================================*/
DECLARE @sf19a INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='MDA101' AND YEAR(sf.departure_dt)=2025 ORDER BY sf.departure_dt);
DECLARE @sf19b INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.flight_number='CSK201' AND YEAR(sf.departure_dt)=2025 ORDER BY sf.departure_dt);
DECLARE @dep19a DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf19a);
DECLARE @dep19b DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf19b);
DECLARE @fare19a DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf19a AND class_code='E');
DECLARE @fare19b DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf19b AND class_code='E');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-055', 25, 1, 'OW', DATEADD(DAY,-10,@dep19a));
DECLARE @b55 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b55, 47, 1, @sf19a, 'E', 'ADT', 'CONFIRMED', @dep19a, @fare19a);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b55, 'CARD', @fare19a, DATEADD(DAY,-10,@dep19a), 'BOOKING');

INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
VALUES ('SC-056', 26, 2, 'OW', DATEADD(DAY,-10,@dep19b));
DECLARE @b56 INT = SCOPE_IDENTITY();
INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code, status_code, original_departure_dt, fare_paid)
VALUES (@b56, 47, 1, @sf19b, 'E', 'ADT', 'CONFIRMED', @dep19b, @fare19b);
INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
VALUES (@b56, 'CARD', @fare19b, DATEADD(DAY,-10,@dep19b), 'BOOKING');

PRINT N'07a_scenarios.sql: scenario bookings loaded.';
SELECT COUNT(*) AS scenario_bookings FROM dbo.BOOKING WHERE booking_ref LIKE 'SC-%';
SELECT COUNT(*) AS scenario_tickets FROM dbo.TICKET t INNER JOIN dbo.BOOKING b ON b.booking_id=t.booking_id WHERE b.booking_ref LIKE 'SC-%';
GO
