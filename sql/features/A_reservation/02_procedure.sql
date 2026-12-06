/*
================================================================================
  Member A — 02_procedure.sql
  Objects:
    - dbo.TicketLineType (user-defined table type)
    - dbo.seq_booking_ref (SEQUENCE)
    - dbo.usp_CreateBooking (procedure)

  Purpose:
    Create a validated booking with tickets and payments in one transaction.
    Age category is computed from DOB and flight departure date (never passed in).

  Business rules enforced: see FEATURE_CONTRACT §3 (airline match, trip type,
    passenger cap, age/infant/UM/wheelchair/meal/baggage, seat capacity with
    UPDLOCK/HOLDLOCK on fares, gap rule, double-booking index, R12 payment totals,
    credit earliest-expiry-first).

  Parameters:
    @customer_id, @airline_id, @trip_type_code, @tickets (TicketLineType READONLY),
    @payment_method_code (CARD|CASH), @use_credit BIT = 0,
    @RequestDateTime DATETIMEOFFSET(0) = NULL,
    @booking_id INT OUTPUT, @booking_ref VARCHAR(10) OUTPUT

  Error codes (50101+):
    50101 CUSTOMER_NOT_FOUND
    50102 AIRLINE_NOT_FOUND
    50103 TRIP_TYPE_NOT_FOUND
    50104 NO_TICKET_LINES
    50105 PAYMENT_METHOD_INVALID
    50106 FLIGHT_AIRLINE_MISMATCH
    50107 FLIGHT_NOT_FUTURE
    50108 TRIP_TYPE_STRUCTURE
    50109 PASSENGER_SEGMENT_CLASS
    50110 FARE_MISSING
    50111 PASSENGER_CAP
    50112 PASSENGER_OR_AGE
    50113 INFANT_SEATING
    50114 LAP_ADULT
    50115 LAP_ADULT_CAPACITY
    50116 UNACCOMPANIED_UM
    50117 WHEELCHAIR_NOT_OFFERED
    50118 MEAL_RULE
    50119 BAGGAGE_NEGATIVE
    50120 SEAT_CAPACITY
    50121 GAP_RULE
    50122 DOUBLE_BOOKING
    50123 CREDIT_UNAVAILABLE
    50124 CREDIT_ACCOUNT_MISSING

  How to explain in a presentation:
    1. Validate everything before opening a write transaction.
    2. Lock fare rows (UPDLOCK, HOLDLOCK) in key order before counting seats.
    3. Insert non-LAP tickets first so lap_adult_ticket_id can be resolved set-based.
    4. Payments always sum exactly to ticket totals (R12); credit is FIFO by expiry.
    5. booking_ref uses SEQUENCE prefix NB so it never collides with BK/SC seeds.

  Tests: sql/tests/A_procedure.sql (positive + negative cases)
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*--------------------------------------------------------------------------
  Table type — drop dependents then recreate (re-runnable)
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'dbo.usp_CreateBooking', N'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_CreateBooking;
GO

IF TYPE_ID(N'dbo.TicketLineType') IS NOT NULL
    DROP TYPE dbo.TicketLineType;
GO

CREATE TYPE dbo.TicketLineType AS TABLE
(
    passenger_id            INT            NOT NULL,
    segment_no              TINYINT        NOT NULL,
    scheduled_flight_id     INT            NOT NULL,
    class_code              CHAR(1)        NOT NULL,
    infant_seating          VARCHAR(4)     NULL,
    lap_adult_passenger_id  INT            NULL,
    meal_id                 INT            NULL,
    wheelchair_requested    BIT            NOT NULL,
    um_service_booked       BIT            NOT NULL,
    extra_baggage_kg        DECIMAL(5,1)   NOT NULL,
    PRIMARY KEY (passenger_id, segment_no)
);
GO

PRINT N'02_procedure.sql: created dbo.TicketLineType.';
GO

/*--------------------------------------------------------------------------
  SEQUENCE for booking_ref: NB + 8 zero-padded digits
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'dbo.seq_booking_ref', N'SO') IS NULL
BEGIN
    CREATE SEQUENCE dbo.seq_booking_ref
        AS INT
        START WITH 1
        INCREMENT BY 1
        MINVALUE 1
        NO MAXVALUE
        CACHE 50;
END;
GO

PRINT N'02_procedure.sql: ensured dbo.seq_booking_ref.';
GO

CREATE OR ALTER PROCEDURE dbo.usp_CreateBooking
    @customer_id          INT,
    @airline_id           INT,
    @trip_type_code       CHAR(2),
    @tickets              dbo.TicketLineType READONLY,
    @payment_method_code  VARCHAR(15),
    @use_credit           BIT = 0,
    @RequestDateTime      DATETIMEOFFSET(0) = NULL,
    @booking_id           INT OUTPUT,
    @booking_ref          VARCHAR(10) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ARITHABORT ON;
    SET ANSI_WARNINGS ON;
    SET ANSI_PADDING ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;

    DECLARE @req DATETIMEOFFSET(0) = ISNULL(@RequestDateTime, SYSDATETIMEOFFSET());
    DECLARE @req_date DATE = CAST(@req AS DATE);
    DECLARE @opened_tran BIT = 0;
    DECLARE @max_pax TINYINT;
    DECLARE @offers_um BIT;
    DECLARE @um_fee DECIMAL(8,2);
    DECLARE @offers_wc BIT;
    DECLARE @bag_price DECIMAL(6,2);
    DECLARE @child_pct DECIMAL(5,2);
    DECLARE @senior_pct DECIMAL(5,2);
    DECLARE @lap_pct DECIMAL(5,2);
    DECLARE @line_count INT;
    DECLARE @seg_count INT;
    DECLARE @pax_count INT;
    DECLARE @total_due DECIMAL(12,2);
    DECLARE @credit_pay DECIMAL(12,2) = 0;
    DECLARE @cash_pay DECIMAL(12,2);
    DECLARE @credit_payment_id INT;
    DECLARE @seq_val INT;

    BEGIN TRY
        /*==== Existence / basic input =====================================*/
        IF NOT EXISTS (SELECT 1 FROM dbo.CUSTOMER WHERE customer_id = @customer_id)
            THROW 50101, 'CUSTOMER_NOT_FOUND: customer_id not found', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.AIRLINE WHERE airline_id = @airline_id)
            THROW 50102, 'AIRLINE_NOT_FOUND: airline_id not found', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.TRIP_TYPE WHERE trip_type_code = @trip_type_code)
            THROW 50103, 'TRIP_TYPE_NOT_FOUND: trip_type_code not found', 1;

        SELECT @line_count = COUNT(*) FROM @tickets;
        IF @line_count = 0
            THROW 50104, 'NO_TICKET_LINES: at least one ticket line is required', 1;

        IF @payment_method_code NOT IN ('CARD', 'CASH')
            THROW 50105, 'PAYMENT_METHOD_INVALID: payment_method_code must be CARD or CASH', 1;

        SELECT
            @max_pax     = max_pax_per_booking,
            @offers_um   = offers_um_service,
            @um_fee      = um_fee,
            @offers_wc   = offers_wheelchair,
            @bag_price   = extra_baggage_price_per_kg,
            @child_pct   = child_fare_pct,
            @senior_pct  = senior_fare_pct,
            @lap_pct     = infant_lap_fare_pct
        FROM dbo.AIRLINE
        WHERE airline_id = @airline_id;

        /*==== Enrich ticket lines (age, flight, fare) =====================*/
        IF OBJECT_ID(N'tempdb..#lines') IS NOT NULL DROP TABLE #lines;

        SELECT
            tl.passenger_id,
            tl.segment_no,
            tl.scheduled_flight_id,
            tl.class_code,
            tl.infant_seating,
            tl.lap_adult_passenger_id,
            tl.meal_id,
            tl.wheelchair_requested,
            tl.um_service_booked,
            tl.extra_baggage_kg,
            p.date_of_birth,
            sf.departure_dt,
            sf.arrival_dt,
            f.airline_id AS flight_airline_id,
            f.origin_airport_code,
            f.destination_airport_code,
            f.flight_id,
            fare.base_adult_fare,
            CAST(NULL AS INT) AS age_years,
            CAST(NULL AS CHAR(3)) AS age_category_code,
            CAST(NULL AS DECIMAL(5,2)) AS fare_pct,
            CAST(NULL AS DECIMAL(10,2)) AS fare_paid,
            CAST(NULL AS DECIMAL(8,2)) AS um_fee_charged,
            CAST(NULL AS DECIMAL(8,2)) AS extra_baggage_charge,
            CAST(NULL AS BIT) AS occupies_seat
        INTO #lines
        FROM @tickets AS tl
        LEFT JOIN dbo.PASSENGER AS p
            ON p.passenger_id = tl.passenger_id
        LEFT JOIN dbo.SCHEDULED_FLIGHT AS sf
            ON sf.scheduled_flight_id = tl.scheduled_flight_id
        LEFT JOIN dbo.FLIGHT AS f
            ON f.flight_id = sf.flight_id
        LEFT JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
            ON fare.scheduled_flight_id = tl.scheduled_flight_id
           AND fare.class_code = tl.class_code;

        IF EXISTS (SELECT 1 FROM #lines WHERE date_of_birth IS NULL OR departure_dt IS NULL)
            THROW 50112, 'PASSENGER_OR_AGE: passenger_id or scheduled_flight_id not found', 1;

        UPDATE L
        SET
            age_years = DATEDIFF(YEAR, L.date_of_birth, CAST(L.departure_dt AS DATE))
                - CASE
                      WHEN DATEADD(
                               YEAR,
                               DATEDIFF(YEAR, L.date_of_birth, CAST(L.departure_dt AS DATE)),
                               L.date_of_birth
                           ) > CAST(L.departure_dt AS DATE)
                      THEN 1 ELSE 0
                  END
        FROM #lines AS L;

        UPDATE L
        SET age_category_code = ac.age_category_code
        FROM #lines AS L
        INNER JOIN dbo.AGE_CATEGORY AS ac
            ON L.age_years >= ac.min_age
           AND (ac.max_age IS NULL OR L.age_years <= ac.max_age);

        IF EXISTS (SELECT 1 FROM #lines WHERE age_category_code IS NULL)
            THROW 50112, 'PASSENGER_OR_AGE: age category could not be determined', 1;

        /*==== Flight airline + future departure ===========================*/
        IF EXISTS (SELECT 1 FROM #lines WHERE flight_airline_id <> @airline_id)
            THROW 50106, 'FLIGHT_AIRLINE_MISMATCH: every flight must belong to the booking airline', 1;

        IF EXISTS (SELECT 1 FROM #lines WHERE departure_dt <= @req)
            THROW 50107, 'FLIGHT_NOT_FUTURE: every flight must depart after the request time', 1;

        /*==== Trip-type structure =========================================*/
        SELECT @seg_count = COUNT(DISTINCT segment_no) FROM #lines;
        SELECT @pax_count = COUNT(DISTINCT passenger_id) FROM #lines;

        IF @trip_type_code = 'OW'
        BEGIN
            IF @seg_count <> 1
                THROW 50108, 'TRIP_TYPE_STRUCTURE: OW requires exactly 1 segment', 1;
        END
        ELSE IF @trip_type_code = 'RT'
        BEGIN
            IF @seg_count <> 2
                THROW 50108, 'TRIP_TYPE_STRUCTURE: RT requires exactly 2 segments', 1;

            IF EXISTS (
                SELECT 1
                FROM (
                    SELECT DISTINCT segment_no, origin_airport_code, destination_airport_code
                    FROM #lines
                ) AS s1
                INNER JOIN (
                    SELECT DISTINCT segment_no, origin_airport_code, destination_airport_code
                    FROM #lines
                ) AS s2
                    ON s1.segment_no = 1 AND s2.segment_no = 2
                WHERE s2.origin_airport_code <> s1.destination_airport_code
                   OR s2.destination_airport_code <> s1.origin_airport_code
            )
                THROW 50108, 'TRIP_TYPE_STRUCTURE: RT segment 2 must reverse segment 1', 1;
        END
        ELSE IF @trip_type_code = 'MC'
        BEGIN
            IF @seg_count < 2
                THROW 50108, 'TRIP_TYPE_STRUCTURE: MC requires 2 or more segments', 1;

            IF EXISTS (
                SELECT 1
                FROM (
                    SELECT DISTINCT segment_no, origin_airport_code, destination_airport_code
                    FROM #lines
                ) AS a
                INNER JOIN (
                    SELECT DISTINCT segment_no, origin_airport_code, destination_airport_code
                    FROM #lines
                ) AS b
                    ON b.segment_no = a.segment_no + 1
                WHERE a.destination_airport_code <> b.origin_airport_code
            )
                THROW 50108, 'TRIP_TYPE_STRUCTURE: MC segments must form a connected chain', 1;

            /* Segments must be contiguous starting at 1 */
            IF EXISTS (
                SELECT 1
                FROM (SELECT DISTINCT segment_no FROM #lines) AS s
                WHERE s.segment_no < 1 OR s.segment_no > @seg_count
            )
            OR (SELECT COUNT(DISTINCT segment_no) FROM #lines) <> @seg_count
                THROW 50108, 'TRIP_TYPE_STRUCTURE: MC segment numbers must be contiguous from 1', 1;
        END
        ELSE
            THROW 50108, 'TRIP_TYPE_STRUCTURE: unsupported trip_type_code', 1;

        /* Every passenger on every segment; one class for the booking */
        IF EXISTS (
            SELECT 1
            FROM (SELECT DISTINCT passenger_id FROM #lines) AS p
            CROSS JOIN (SELECT DISTINCT segment_no FROM #lines) AS s
            WHERE NOT EXISTS (
                SELECT 1 FROM #lines AS L
                WHERE L.passenger_id = p.passenger_id AND L.segment_no = s.segment_no
            )
        )
            THROW 50109, 'PASSENGER_SEGMENT_CLASS: every passenger must have a ticket on every segment', 1;

        IF (SELECT COUNT(DISTINCT class_code) FROM #lines) <> 1
            THROW 50109, 'PASSENGER_SEGMENT_CLASS: all tickets in the booking must share one class', 1;

        /* Same flight must be used for a given segment across passengers */
        IF EXISTS (
            SELECT segment_no
            FROM #lines
            GROUP BY segment_no
            HAVING COUNT(DISTINCT scheduled_flight_id) > 1
        )
            THROW 50109, 'PASSENGER_SEGMENT_CLASS: all passengers on a segment must share the same flight', 1;

        /*==== Fare present ================================================*/
        IF EXISTS (SELECT 1 FROM #lines WHERE base_adult_fare IS NULL)
            THROW 50110, 'FARE_MISSING: class has no fare on one or more flights', 1;

        /*==== Passenger cap ===============================================*/
        IF @max_pax IS NOT NULL AND @pax_count > @max_pax
            THROW 50111, 'PASSENGER_CAP: distinct passengers exceed airline max_pax_per_booking', 1;

        /*==== Infant seating ==============================================*/
        IF EXISTS (
            SELECT 1 FROM #lines
            WHERE age_category_code = 'INF'
              AND (infant_seating IS NULL OR infant_seating NOT IN ('LAP', 'SEAT'))
        )
            THROW 50113, 'INFANT_SEATING: infant_seating required (LAP or SEAT) exactly for INF', 1;

        IF EXISTS (
            SELECT 1 FROM #lines
            WHERE age_category_code <> 'INF' AND infant_seating IS NOT NULL
        )
            THROW 50113, 'INFANT_SEATING: infant_seating must be NULL for non-INF', 1;

        IF EXISTS (
            SELECT 1 FROM #lines
            WHERE ISNULL(infant_seating, '') <> 'LAP' AND lap_adult_passenger_id IS NOT NULL
        )
            THROW 50114, 'LAP_ADULT: lap_adult_passenger_id only allowed for LAP infants', 1;

        IF EXISTS (
            SELECT 1 FROM #lines
            WHERE infant_seating = 'LAP' AND lap_adult_passenger_id IS NULL
        )
            THROW 50114, 'LAP_ADULT: LAP infant requires lap_adult_passenger_id', 1;

        /* Lap adult: different passenger, age >= 18 on same segment, present in lines */
        IF EXISTS (
            SELECT 1
            FROM #lines AS inf
            INNER JOIN #lines AS adt
                ON adt.passenger_id = inf.lap_adult_passenger_id
               AND adt.segment_no = inf.segment_no
            WHERE inf.infant_seating = 'LAP'
              AND (
                    inf.lap_adult_passenger_id = inf.passenger_id
                 OR adt.age_years < 18
              )
        )
            THROW 50114, 'LAP_ADULT: lap adult must be a different passenger aged >= 18 on the same segment', 1;

        IF EXISTS (
            SELECT 1
            FROM #lines AS inf
            WHERE inf.infant_seating = 'LAP'
              AND NOT EXISTS (
                  SELECT 1 FROM #lines AS adt
                  WHERE adt.passenger_id = inf.lap_adult_passenger_id
                    AND adt.segment_no = inf.segment_no
              )
        )
            THROW 50114, 'LAP_ADULT: lap_adult_passenger_id not present on the same segment', 1;

        /* At most one lap infant per adult per segment */
        IF EXISTS (
            SELECT lap_adult_passenger_id, segment_no
            FROM #lines
            WHERE infant_seating = 'LAP'
            GROUP BY lap_adult_passenger_id, segment_no
            HAVING COUNT(*) > 1
        )
            THROW 50115, 'LAP_ADULT_CAPACITY: at most one lap infant per adult per segment', 1;

        /*==== Unaccompanied / UM ==========================================*/
        /* Accompanying adult = different pax age >= 18 on same booking+segment */
        IF OBJECT_ID(N'tempdb..#um') IS NOT NULL DROP TABLE #um;
        SELECT
            L.passenger_id,
            L.segment_no,
            L.age_years,
            L.um_service_booked,
            CASE
                WHEN EXISTS (
                    SELECT 1 FROM #lines AS A
                    WHERE A.segment_no = L.segment_no
                      AND A.passenger_id <> L.passenger_id
                      AND A.age_years >= 18
                ) THEN CAST(1 AS BIT) ELSE CAST(0 AS BIT)
            END AS has_adult
        INTO #um
        FROM #lines AS L;

        IF EXISTS (
            SELECT 1 FROM #um
            WHERE has_adult = 0 AND age_years BETWEEN 0 AND 6
        )
            THROW 50116, 'UNACCOMPANIED_UM: passengers aged 0-6 cannot travel unaccompanied', 1;

        IF EXISTS (
            SELECT 1 FROM #um
            WHERE has_adult = 0
              AND age_years BETWEEN 7 AND 12
              AND (@offers_um = 0 OR um_service_booked = 0)
        )
            THROW 50116, 'UNACCOMPANIED_UM: ages 7-12 unaccompanied require airline UM and um_service_booked=1', 1;

        IF EXISTS (
            SELECT 1 FROM #um
            WHERE has_adult = 0
              AND age_years BETWEEN 13 AND 16
              AND um_service_booked = 1
              AND @offers_um = 0
        )
            THROW 50116, 'UNACCOMPANIED_UM: airline does not offer UM service', 1;

        /* UM only for ages 7-16 and only when unaccompanied */
        IF EXISTS (
            SELECT 1 FROM #um
            WHERE um_service_booked = 1
              AND (has_adult = 1 OR age_years < 7 OR age_years > 16)
        )
            THROW 50116, 'UNACCOMPANIED_UM: UM may be booked only for ages 7-16 when unaccompanied', 1;

        /* Airline without UM: anyone <= 12 must have accompanying adult */
        IF @offers_um = 0
           AND EXISTS (
               SELECT 1 FROM #um
               WHERE has_adult = 0 AND age_years <= 12
           )
            THROW 50116, 'UNACCOMPANIED_UM: airline without UM requires accompanying adult for ages <= 12', 1;

        /*==== Wheelchair ==================================================*/
        IF @offers_wc = 0
           AND EXISTS (SELECT 1 FROM #lines WHERE wheelchair_requested = 1)
            THROW 50117, 'WHEELCHAIR_NOT_OFFERED: airline does not offer wheelchair assistance', 1;

        /*==== Meal rules ==================================================*/
        IF EXISTS (
            SELECT 1 FROM #lines AS L
            WHERE L.meal_id IS NOT NULL
              AND NOT EXISTS (
                  SELECT 1 FROM dbo.FLIGHT_MEAL AS fm
                  WHERE fm.flight_id = L.flight_id AND fm.meal_id = L.meal_id
              )
        )
            THROW 50118, 'MEAL_RULE: meal is not offered on the ticket flight', 1;

        IF EXISTS (
            SELECT 1
            FROM #lines AS L
            INNER JOIN dbo.MEAL AS m ON m.meal_id = L.meal_id
            WHERE m.is_child_meal = 1
              AND (L.age_years < 2 OR L.age_years > 11)
        )
            THROW 50118, 'MEAL_RULE: child meal only allowed for ages 2-11', 1;

        IF EXISTS (
            SELECT 1 FROM #lines
            WHERE age_years < 2 AND meal_id IS NOT NULL
        )
            THROW 50118, 'MEAL_RULE: infants (age < 2) take no meal', 1;

        /*==== Baggage =====================================================*/
        IF EXISTS (SELECT 1 FROM #lines WHERE extra_baggage_kg < 0)
            THROW 50119, 'BAGGAGE_NEGATIVE: extra_baggage_kg must be >= 0', 1;

        /*==== Compute fares / fees ========================================*/
        UPDATE L
        SET
            fare_pct = CASE
                WHEN L.age_category_code = 'ADT' THEN CAST(100 AS DECIMAL(5,2))
                WHEN L.age_category_code = 'CHD' THEN @child_pct
                WHEN L.age_category_code = 'SNR' THEN @senior_pct
                WHEN L.age_category_code = 'INF' AND L.infant_seating = 'SEAT' THEN @child_pct
                WHEN L.age_category_code = 'INF' AND L.infant_seating = 'LAP' THEN @lap_pct
            END,
            um_fee_charged = CASE
                WHEN L.um_service_booked = 1 THEN ISNULL(@um_fee, 0) ELSE CAST(0 AS DECIMAL(8,2))
            END,
            extra_baggage_charge = ROUND(L.extra_baggage_kg * @bag_price, 2),
            occupies_seat = CASE WHEN L.infant_seating = 'LAP' THEN CAST(0 AS BIT) ELSE CAST(1 AS BIT) END
        FROM #lines AS L;

        UPDATE #lines
        SET fare_paid = ROUND(base_adult_fare * fare_pct / 100.0, 2);

        /*==== Double booking (pre-check; index is backstop) ===============*/
        IF EXISTS (
            SELECT 1
            FROM #lines AS L
            INNER JOIN dbo.TICKET AS t
                ON t.passenger_id = L.passenger_id
               AND t.scheduled_flight_id = L.scheduled_flight_id
               AND t.status_code <> CAST('CANCELLED' AS VARCHAR(12))
        )
            THROW 50122, 'DOUBLE_BOOKING: passenger already has an active ticket on this flight', 1;

        /* Also within the request itself */
        IF EXISTS (
            SELECT passenger_id, scheduled_flight_id
            FROM #lines
            GROUP BY passenger_id, scheduled_flight_id
            HAVING COUNT(*) > 1
        )
            THROW 50122, 'DOUBLE_BOOKING: duplicate active lines for passenger/flight in request', 1;

        /*==== Gap rule (across all active tickets of each passenger) ======*/
        IF EXISTS (
            SELECT 1
            FROM #lines AS L
            INNER JOIN dbo.TICKET AS t
                ON t.passenger_id = L.passenger_id
               AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
                ON sf.scheduled_flight_id = t.scheduled_flight_id
            WHERE NOT (
                    (L.departure_dt >= DATEADD(HOUR, 2, sf.arrival_dt))
                 OR (sf.departure_dt >= DATEADD(HOUR, 2, L.arrival_dt))
                )
        )
            THROW 50121, 'GAP_RULE: new flight overlaps or is within 2h of passenger other active ticket', 1;

        /* Gap among lines in this booking (any two of same passenger) */
        IF EXISTS (
            SELECT 1
            FROM #lines AS a
            INNER JOIN #lines AS b
                ON b.passenger_id = a.passenger_id
               AND b.segment_no > a.segment_no
            WHERE NOT (
                    (b.departure_dt >= DATEADD(HOUR, 2, a.arrival_dt))
                 OR (a.departure_dt >= DATEADD(HOUR, 2, b.arrival_dt))
                )
        )
            THROW 50121, 'GAP_RULE: flights within this booking violate the 2-hour gap rule', 1;

        /*==== Transaction: lock fares, capacity, write ====================*/
        IF @@TRANCOUNT = 0
        BEGIN
            BEGIN TRANSACTION;
            SET @opened_tran = 1;
        END;

        /* Lock fare rows in ascending (scheduled_flight_id, class_code) order */
        IF OBJECT_ID(N'tempdb..#fare_locks') IS NOT NULL DROP TABLE #fare_locks;
        SELECT DISTINCT scheduled_flight_id, class_code
        INTO #fare_locks
        FROM #lines;

        IF OBJECT_ID(N'tempdb..#locked_fares') IS NOT NULL DROP TABLE #locked_fares;
        CREATE TABLE #locked_fares
        (
            scheduled_flight_id INT NOT NULL,
            class_code          CHAR(1) NOT NULL,
            PRIMARY KEY (scheduled_flight_id, class_code)
        );

        INSERT INTO #locked_fares (scheduled_flight_id, class_code)
        SELECT fare.scheduled_flight_id, fare.class_code
        FROM #fare_locks AS k
        INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare WITH (UPDLOCK, HOLDLOCK)
            ON fare.scheduled_flight_id = k.scheduled_flight_id
           AND fare.class_code = k.class_code
        ORDER BY k.scheduled_flight_id, k.class_code;

        /* Capacity: seat-occupying active tickets + new occupying lines */
        IF EXISTS (
            SELECT 1
            FROM (
                SELECT
                    L.scheduled_flight_id,
                    L.class_code,
                    SUM(CASE WHEN L.occupies_seat = 1 THEN 1 ELSE 0 END) AS new_seats
                FROM #lines AS L
                GROUP BY L.scheduled_flight_id, L.class_code
            ) AS n
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
                ON sf.scheduled_flight_id = n.scheduled_flight_id
            INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
                ON acc.aircraft_code = sf.aircraft_code
               AND acc.class_code = n.class_code
            WHERE n.new_seats + (
                    SELECT COUNT(*)
                    FROM dbo.TICKET AS t
                    WHERE t.scheduled_flight_id = n.scheduled_flight_id
                      AND t.class_code = n.class_code
                      AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
                      AND t.occupies_seat = 1
                  ) > acc.seat_capacity
        )
            THROW 50120, 'SEAT_CAPACITY: not enough seats for one or more (flight, class)', 1;

        /* Credit locks (if requested) — ascending credit_entry_id */
        IF OBJECT_ID(N'tempdb..#credit_plan') IS NOT NULL DROP TABLE #credit_plan;
        CREATE TABLE #credit_plan
        (
            credit_entry_id INT NOT NULL PRIMARY KEY,
            apply_amount    DECIMAL(10,2) NOT NULL
        );

        IF @use_credit = 1
        BEGIN
            DECLARE @credit_account_id INT =
            (
                SELECT credit_account_id
                FROM dbo.CREDIT_ACCOUNT
                WHERE customer_id = @customer_id
            );

            IF @credit_account_id IS NULL
                THROW 50124, 'CREDIT_ACCOUNT_MISSING: customer has no credit account', 1;

            SELECT
                @total_due = SUM(fare_paid + um_fee_charged + extra_baggage_charge)
            FROM #lines;

            /* Lock valid credit entries earliest-expiry-first.
               Remaining uses Member B's indexed view (NOEXPAND). Requires
               dbo.vw_CreditEntryUsage from B_cancellation_credit/04_optimization.sql
               (deploy A then B; procedure CREATE succeeds before the view exists). */
            ;WITH Locked AS
            (
                SELECT
                    ce.credit_entry_id,
                    ce.expiry_date,
                    ce.amount_issued,
                    ce.amount_issued - ISNULL(vu.total_applied, 0) AS remaining
                FROM dbo.CREDIT_ENTRY AS ce WITH (UPDLOCK, HOLDLOCK)
                LEFT JOIN dbo.vw_CreditEntryUsage AS vu WITH (NOEXPAND)
                    ON vu.credit_entry_id = ce.credit_entry_id
                WHERE ce.credit_account_id = @credit_account_id
                  /* R17 validity predicates (issue/expiry vs payment date = request date) */
                  AND ce.issue_date <= @req_date
                  AND ce.expiry_date >= @req_date
            ),
            Ordered AS
            (
                SELECT
                    credit_entry_id,
                    remaining,
                    SUM(remaining) OVER (
                        ORDER BY expiry_date, credit_entry_id
                        ROWS UNBOUNDED PRECEDING
                    ) AS running
                FROM Locked
                WHERE remaining > 0
            )
            INSERT INTO #credit_plan (credit_entry_id, apply_amount)
            SELECT
                o.credit_entry_id,
                CASE
                    WHEN o.running - o.remaining >= @total_due THEN CAST(0 AS DECIMAL(10,2))
                    WHEN o.running <= @total_due THEN o.remaining
                    ELSE @total_due - (o.running - o.remaining)
                END
            FROM Ordered AS o
            WHERE o.running - o.remaining < @total_due;

            DELETE FROM #credit_plan WHERE apply_amount <= 0;

            SELECT @credit_pay = ISNULL(SUM(apply_amount), 0) FROM #credit_plan;

            IF @credit_pay <= 0 AND NOT EXISTS (
                SELECT 1
                FROM dbo.CREDIT_ENTRY AS ce
                LEFT JOIN dbo.vw_CreditEntryUsage AS vu2 WITH (NOEXPAND)
                    ON vu2.credit_entry_id = ce.credit_entry_id
                WHERE ce.credit_account_id = @credit_account_id
                  AND ce.issue_date <= @req_date
                  AND ce.expiry_date >= @req_date
                  AND ce.amount_issued > ISNULL(vu2.total_applied, 0)
            )
                THROW 50123, 'CREDIT_UNAVAILABLE: no valid credit remaining for this customer', 1;
        END
        ELSE
        BEGIN
            SELECT
                @total_due = SUM(fare_paid + um_fee_charged + extra_baggage_charge)
            FROM #lines;
        END;

        SET @cash_pay = @total_due - ISNULL(@credit_pay, 0);

        /* Generate booking_ref from SEQUENCE */
        SET @seq_val = NEXT VALUE FOR dbo.seq_booking_ref;
        SET @booking_ref = 'NB' + RIGHT('00000000' + CAST(@seq_val AS VARCHAR(8)), 8);

        IF EXISTS (SELECT 1 FROM dbo.BOOKING WHERE booking_ref = @booking_ref)
            THROW 50122, 'DOUBLE_BOOKING: generated booking_ref collided (unexpected)', 1;

        INSERT INTO dbo.BOOKING
            (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
        VALUES
            (@booking_ref, @customer_id, @airline_id, @trip_type_code, @req);

        SET @booking_id = SCOPE_IDENTITY();

        /* Insert non-LAP tickets first */
        INSERT INTO dbo.TICKET
        (
            booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
            age_category_code, infant_seating, lap_adult_ticket_id, status_code,
            original_departure_dt, fare_paid, meal_id, wheelchair_requested,
            um_service_booked, um_fee_charged, extra_baggage_kg, extra_baggage_charge
        )
        SELECT
            @booking_id,
            L.passenger_id,
            L.segment_no,
            L.scheduled_flight_id,
            L.class_code,
            L.age_category_code,
            L.infant_seating,
            NULL,
            'CONFIRMED',
            L.departure_dt,
            L.fare_paid,
            L.meal_id,
            L.wheelchair_requested,
            L.um_service_booked,
            L.um_fee_charged,
            L.extra_baggage_kg,
            L.extra_baggage_charge
        FROM #lines AS L
        WHERE ISNULL(L.infant_seating, '') <> 'LAP';

        /* Insert LAP tickets with resolved lap_adult_ticket_id */
        INSERT INTO dbo.TICKET
        (
            booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
            age_category_code, infant_seating, lap_adult_ticket_id, status_code,
            original_departure_dt, fare_paid, meal_id, wheelchair_requested,
            um_service_booked, um_fee_charged, extra_baggage_kg, extra_baggage_charge
        )
        SELECT
            @booking_id,
            L.passenger_id,
            L.segment_no,
            L.scheduled_flight_id,
            L.class_code,
            L.age_category_code,
            L.infant_seating,
            adt.ticket_id,
            'CONFIRMED',
            L.departure_dt,
            L.fare_paid,
            L.meal_id,
            L.wheelchair_requested,
            L.um_service_booked,
            L.um_fee_charged,
            L.extra_baggage_kg,
            L.extra_baggage_charge
        FROM #lines AS L
        INNER JOIN dbo.TICKET AS adt
            ON adt.booking_id = @booking_id
           AND adt.passenger_id = L.lap_adult_passenger_id
           AND adt.segment_no = L.segment_no
        WHERE L.infant_seating = 'LAP';

        /* Payments — CREDIT_ACCOUNT first (optional), then CARD/CASH remainder */
        IF @credit_pay > 0
        BEGIN
            INSERT INTO dbo.PAYMENT
                (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
            VALUES
                (@booking_id, 'CREDIT_ACCOUNT', @credit_pay, @req, 'BOOKING');

            SET @credit_payment_id = SCOPE_IDENTITY();

            /* Single set-based INSERT of CREDIT_USAGE rows */
            INSERT INTO dbo.CREDIT_USAGE (credit_entry_id, payment_id, amount_applied)
            SELECT cp.credit_entry_id, @credit_payment_id, cp.apply_amount
            FROM #credit_plan AS cp;
        END;

        IF @cash_pay > 0
        BEGIN
            INSERT INTO dbo.PAYMENT
                (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
            VALUES
                (@booking_id, @payment_method_code, @cash_pay, @req, 'BOOKING');
        END;

        /* R12 assert: payments == ticket totals */
        IF ABS(
            (SELECT SUM(fare_paid + um_fee_charged + extra_baggage_charge)
             FROM dbo.TICKET WHERE booking_id = @booking_id)
          - (SELECT ISNULL(SUM(amount), 0)
             FROM dbo.PAYMENT
             WHERE booking_id = @booking_id AND payment_purpose = 'BOOKING')
        ) > 0.05
            THROW 50123, 'CREDIT_UNAVAILABLE: payment total does not match ticket total (R12)', 1;

        IF @opened_tran = 1
            COMMIT TRANSACTION;

        /*==== Result sets =================================================*/
        /* 1) Booking summary */
        SELECT
            b.booking_id,
            b.booking_ref,
            b.customer_id,
            b.airline_id,
            b.trip_type_code,
            b.booking_datetime,
            @total_due AS total_amount,
            ISNULL(@credit_pay, 0) AS credit_applied,
            @cash_pay AS other_payment_amount
        FROM dbo.BOOKING AS b
        WHERE b.booking_id = @booking_id;

        /* 2) Ticket lines */
        SELECT
            t.ticket_id,
            t.passenger_id,
            t.segment_no,
            t.scheduled_flight_id,
            t.class_code,
            t.age_category_code,
            t.infant_seating,
            t.lap_adult_ticket_id,
            t.status_code,
            t.fare_paid,
            t.um_fee_charged,
            t.extra_baggage_charge,
            (t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS line_total,
            t.meal_id,
            t.wheelchair_requested,
            t.um_service_booked,
            t.extra_baggage_kg
        FROM dbo.TICKET AS t
        WHERE t.booking_id = @booking_id
        ORDER BY t.segment_no, t.passenger_id;

        /* 3) Payments */
        SELECT
            p.payment_id,
            p.payment_method_code,
            p.amount,
            p.payment_datetime,
            p.payment_purpose
        FROM dbo.PAYMENT AS p
        WHERE p.booking_id = @booking_id
        ORDER BY p.payment_id;

    END TRY
    BEGIN CATCH
        IF @opened_tran = 1 AND @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

PRINT N'02_procedure.sql: created dbo.usp_CreateBooking.';
GO
