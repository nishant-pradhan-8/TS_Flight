/*
================================================================================
  Member C — 02_procedure.sql
  Object: dbo.usp_RescheduleTicket

  Purpose:
    Reschedule one active ticket to another scheduled flight on the same airline
    and route, charging policy fee + fare difference. If request is < 24 hours
    before current departure, do not reschedule — call usp_CancelTicket (forfeit)
    and return outcome FORFEITED_AS_CANCELLATION.

  Business rules enforced:
    - Ticket active (CONFIRMED/RESCHEDULED); current departure after request
    - < 24h before departure → cancel/forfeit path (exactly 24h → reschedule)
    - New flight ≠ current; same booking airline; same origin & destination
    - Fare row for ticket class; seat available for seat-occupying tickets
      (UPDLOCK, HOLDLOCK on SCHEDULED_FLIGHT_FARE)
    - New departure after request and within 1 year of original_departure_dt
    - Gap rule vs passenger's other active tickets (exclude this ticket)
    - Child ≤12 without UM keeps accompanying adult on same flight; adult must
      not leave such a child behind without one
    - Lap infant cannot be rescheduled alone; adult with active lap infant moves
      infant too (own RESCHEDULE_LOG + fee each)
    - Payment method CARD or CASH only (reject CREDIT_ACCOUNT)
    - Fare difference = ROUND((new_base-old_base)*pct, 2) when new>old else 0;
      pct matches booking fare: ADT 100%, CHD child%, SNR senior%,
      INF LAP infant_lap%, INF SEAT child% (07b used ELSE 1.0 for INF — corrected)
    - One UPDATE of scheduled_flight_id, status_code, meal_id (A's guard)

  Parameters:
    @ticket_id INT
    @new_scheduled_flight_id INT
    @payment_method_code VARCHAR(15) = 'CARD'
    @RequestDateTime DATETIMEOFFSET(0) = NULL  -- ISNULL(..., SYSDATETIMEOFFSET())

  Result set (one row):
    ticket_id, outcome ('RESCHEDULED'|'FORFEITED_AS_CANCELLATION'),
    old_scheduled_flight_id, new_scheduled_flight_id,
    reschedule_fee, fare_difference_charged, total_charged, meal_cleared

  Error codes (50301+):
    50301 TICKET_NOT_FOUND
    50302 TICKET_NOT_ACTIVE
    50303 DEPARTURE_NOT_AFTER_REQUEST
    50304 PAYMENT_METHOD_INVALID
    50305 SAME_FLIGHT
    50306 NEW_FLIGHT_NOT_FOUND
    50307 ROUTE_OR_AIRLINE_MISMATCH
    50308 NO_FARE_FOR_CLASS
    50309 NEW_DEPARTURE_NOT_AFTER_REQUEST
    50310 OUTSIDE_ONE_YEAR_WINDOW
    50311 SEAT_CAPACITY
    50312 GAP_RULE
    50313 LAP_INFANT_ALONE
    50314 CHILD_UNACCOMPANIED
    50315 ADULT_LEAVES_CHILD

  How to explain in a presentation:
    1. 24h gate first: short-notice → cancel/forfeit, never a partial reschedule.
    2. Lock the new (flight, class) fare row before counting seats.
    3. Fare difference matches the bulk loader (base_adult delta × age %, floor 0).
    4. Log + payment then one ticket UPDATE so trg_TICKET_guard sees a consistent row.
    5. Lap infant rides with the adult; each ticket gets its own fee/log row.

  Tests: sql/tests/C_procedure.sql
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_RescheduleTicket
    @ticket_id                INT,
    @new_scheduled_flight_id  INT,
    @payment_method_code      VARCHAR(15) = 'CARD',
    @RequestDateTime          DATETIMEOFFSET(0) = NULL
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
    DECLARE @opened_tran BIT = 0;

    DECLARE @booking_id INT;
    DECLARE @airline_id INT;
    DECLARE @passenger_id INT;
    DECLARE @segment_no TINYINT;
    DECLARE @status_code VARCHAR(12);
    DECLARE @old_sf INT;
    DECLARE @class_code CHAR(1);
    DECLARE @age_category_code VARCHAR(3);
    DECLARE @infant_seating VARCHAR(4);
    DECLARE @meal_id INT;
    DECLARE @um_service_booked BIT;
    DECLARE @original_departure_dt DATETIMEOFFSET(0);
    DECLARE @old_dep DATETIMEOFFSET(0);
    DECLARE @old_arr DATETIMEOFFSET(0);
    DECLARE @old_base DECIMAL(10,2);
    DECLARE @occupies_seat BIT;
    DECLARE @offers_um BIT;

    DECLARE @new_dep DATETIMEOFFSET(0);
    DECLARE @new_arr DATETIMEOFFSET(0);
    DECLARE @new_flight_id INT;
    DECLARE @new_airline_id INT;
    DECLARE @new_origin CHAR(3);
    DECLARE @new_dest CHAR(3);
    DECLARE @old_origin CHAR(3);
    DECLARE @old_dest CHAR(3);
    DECLARE @new_base DECIMAL(10,2);

    DECLARE @reschedule_fee DECIMAL(8,2);
    DECLARE @fare_diff DECIMAL(10,2);
    DECLARE @total_charged DECIMAL(10,2);
    DECLARE @meal_cleared BIT = 0;
    DECLARE @new_meal_id INT;

    DECLARE @infant_ticket_id INT = NULL;
    DECLARE @infant_age_cat VARCHAR(3);
    DECLARE @infant_seating_linked VARCHAR(4);
    DECLARE @infant_meal_id INT;
    DECLARE @infant_fee DECIMAL(8,2);
    DECLARE @infant_diff DECIMAL(10,2);
    DECLARE @infant_total DECIMAL(10,2);
    DECLARE @infant_meal_cleared BIT = 0;
    DECLARE @infant_new_meal INT;
    DECLARE @inf_pax INT;

    DECLARE @child_fare_pct DECIMAL(5,2);
    DECLARE @senior_fare_pct DECIMAL(5,2);
    DECLARE @infant_lap_fare_pct DECIMAL(5,2);
    DECLARE @seats_needed INT;
    DECLARE @msg NVARCHAR(2048);
    DECLARE @pax_age INT;
    DECLARE @dep_date DATE;

    BEGIN TRY
        IF @@TRANCOUNT = 0
        BEGIN
            BEGIN TRANSACTION;
            SET @opened_tran = 1;
        END;

        /*---- Payment method (CARD/CASH only) --------------------------------*/
        IF @payment_method_code NOT IN ('CARD', 'CASH')
        BEGIN
            SET @msg = CONCAT(
                N'PAYMENT_METHOD_INVALID: only CARD or CASH allowed for reschedule; got=',
                ISNULL(@payment_method_code, N'NULL'));
            THROW 50304, @msg, 1;
        END;

        /*---- Lock ticket + current flight ----------------------------------*/
        SELECT
            @booking_id = t.booking_id,
            @passenger_id = t.passenger_id,
            @segment_no = t.segment_no,
            @status_code = t.status_code,
            @old_sf = t.scheduled_flight_id,
            @class_code = t.class_code,
            @age_category_code = t.age_category_code,
            @infant_seating = t.infant_seating,
            @meal_id = t.meal_id,
            @um_service_booked = t.um_service_booked,
            @original_departure_dt = t.original_departure_dt,
            @occupies_seat = t.occupies_seat,
            @old_dep = sf.departure_dt,
            @old_arr = sf.arrival_dt,
            @old_origin = f.origin_airport_code,
            @old_dest = f.destination_airport_code,
            @airline_id = b.airline_id,
            @offers_um = al.offers_um_service,
            @child_fare_pct = al.child_fare_pct,
            @senior_fare_pct = al.senior_fare_pct,
            @infant_lap_fare_pct = al.infant_lap_fare_pct
        FROM dbo.TICKET AS t WITH (UPDLOCK, HOLDLOCK)
        INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
            ON sf.scheduled_flight_id = t.scheduled_flight_id
        INNER JOIN dbo.FLIGHT AS f
            ON f.flight_id = sf.flight_id
        INNER JOIN dbo.BOOKING AS b WITH (UPDLOCK, HOLDLOCK)
            ON b.booking_id = t.booking_id
        INNER JOIN dbo.AIRLINE AS al
            ON al.airline_id = b.airline_id
        WHERE t.ticket_id = @ticket_id;

        IF @booking_id IS NULL
        BEGIN
            SET @msg = CONCAT(N'TICKET_NOT_FOUND: ticket_id=', @ticket_id);
            THROW 50301, @msg, 1;
        END;

        IF @status_code NOT IN ('CONFIRMED', 'RESCHEDULED')
        BEGIN
            SET @msg = CONCAT(
                N'TICKET_NOT_ACTIVE: ticket_id=', @ticket_id,
                N' status=', @status_code);
            THROW 50302, @msg, 1;
        END;

        IF @old_dep <= @req
        BEGIN
            SET @msg = CONCAT(
                N'DEPARTURE_NOT_AFTER_REQUEST: ticket_id=', @ticket_id,
                N' departure=', CONVERT(NVARCHAR(40), @old_dep, 126));
            THROW 50303, @msg, 1;
        END;

        /*---- < 24h → forfeit via cancel (do not reschedule) ----------------*/
        IF @old_dep < DATEADD(HOUR, 24, @req)
        BEGIN
            IF OBJECT_ID(N'dbo.usp_CancelTicket', N'P') IS NULL
            BEGIN
                SET @msg = N'CANCEL_PROC_MISSING: usp_CancelTicket required for <24h forfeiture path';
                THROW 50303, @msg, 1;
            END;

            /*
              Call cancel in-process (joins this transaction). Avoid INSERT EXEC
              so callers may INSERT EXEC usp_RescheduleTicket (SQL Server forbids
              nested INSERT EXEC). Cancel's result set is returned to the client
              ahead of our FORFEITED_AS_CANCELLATION row when both are streamed.
            */
            EXEC dbo.usp_CancelTicket @ticket_id = @ticket_id, @RequestDateTime = @req;

            SELECT
                @ticket_id AS ticket_id,
                CAST('FORFEITED_AS_CANCELLATION' AS VARCHAR(32)) AS outcome,
                @old_sf AS old_scheduled_flight_id,
                CAST(NULL AS INT) AS new_scheduled_flight_id,
                CAST(0 AS DECIMAL(8,2)) AS reschedule_fee,
                CAST(0 AS DECIMAL(10,2)) AS fare_difference_charged,
                CAST(0 AS DECIMAL(10,2)) AS total_charged,
                CAST(0 AS BIT) AS meal_cleared;

            IF @opened_tran = 1
                COMMIT TRANSACTION;
            RETURN;
        END;

        /*---- Lap infant cannot move alone ----------------------------------*/
        IF @infant_seating = 'LAP'
        BEGIN
            SET @msg = CONCAT(
                N'LAP_INFANT_ALONE: ticket_id=', @ticket_id,
                N' cannot be rescheduled on its own; reschedule the carrying adult');
            THROW 50313, @msg, 1;
        END;

        IF @new_scheduled_flight_id = @old_sf
        BEGIN
            SET @msg = CONCAT(
                N'SAME_FLIGHT: ticket_id=', @ticket_id,
                N' new_scheduled_flight_id=', @new_scheduled_flight_id);
            THROW 50305, @msg, 1;
        END;

        /*---- New flight identity / route / airline -------------------------*/
        SELECT
            @new_dep = sf.departure_dt,
            @new_arr = sf.arrival_dt,
            @new_flight_id = sf.flight_id,
            @new_airline_id = f.airline_id,
            @new_origin = f.origin_airport_code,
            @new_dest = f.destination_airport_code
        FROM dbo.SCHEDULED_FLIGHT AS sf
        INNER JOIN dbo.FLIGHT AS f
            ON f.flight_id = sf.flight_id
        WHERE sf.scheduled_flight_id = @new_scheduled_flight_id;

        IF @new_dep IS NULL
        BEGIN
            SET @msg = CONCAT(
                N'NEW_FLIGHT_NOT_FOUND: new_scheduled_flight_id=', @new_scheduled_flight_id);
            THROW 50306, @msg, 1;
        END;

        IF @new_airline_id <> @airline_id
           OR @new_origin <> @old_origin
           OR @new_dest <> @old_dest
        BEGIN
            SET @msg = CONCAT(
                N'ROUTE_OR_AIRLINE_MISMATCH: ticket_id=', @ticket_id,
                N' booking_airline=', @airline_id,
                N' new_airline=', @new_airline_id,
                N' old_route=', @old_origin, N'-', @old_dest,
                N' new_route=', @new_origin, N'-', @new_dest);
            THROW 50307, @msg, 1;
        END;

        IF @new_dep <= @req
        BEGIN
            SET @msg = CONCAT(
                N'NEW_DEPARTURE_NOT_AFTER_REQUEST: new_scheduled_flight_id=',
                @new_scheduled_flight_id);
            THROW 50309, @msg, 1;
        END;

        /* R16 window: new departure within 1 year after original_departure_dt */
        IF @new_dep > DATEADD(YEAR, 1, @original_departure_dt)
        BEGIN
            SET @msg = CONCAT(
                N'OUTSIDE_ONE_YEAR_WINDOW: ticket_id=', @ticket_id,
                N' new_dep=', CONVERT(NVARCHAR(40), @new_dep, 126),
                N' original=', CONVERT(NVARCHAR(40), @original_departure_dt, 126));
            THROW 50310, @msg, 1;
        END;

        /*---- Linked lap infant (move together) -----------------------------*/
        SELECT TOP (1)
            @infant_ticket_id = infant.ticket_id,
            @infant_age_cat = infant.age_category_code,
            @infant_seating_linked = infant.infant_seating,
            @infant_meal_id = infant.meal_id
        FROM dbo.TICKET AS infant WITH (UPDLOCK, HOLDLOCK)
        WHERE infant.lap_adult_ticket_id = @ticket_id
          AND infant.status_code IN ('CONFIRMED', 'RESCHEDULED')
        ORDER BY infant.ticket_id;

        /*---- Lock fare row(s) ascending; read bases ------------------------*/
        SELECT
            fare.scheduled_flight_id,
            fare.class_code,
            fare.base_adult_fare
        INTO #fare_lock
        FROM dbo.SCHEDULED_FLIGHT_FARE AS fare WITH (UPDLOCK, HOLDLOCK)
        WHERE fare.scheduled_flight_id = @new_scheduled_flight_id
          AND fare.class_code = @class_code;

        IF NOT EXISTS (SELECT 1 FROM #fare_lock)
        BEGIN
            SET @msg = CONCAT(
                N'NO_FARE_FOR_CLASS: new_scheduled_flight_id=', @new_scheduled_flight_id,
                N' class_code=', @class_code);
            THROW 50308, @msg, 1;
        END;

        SELECT @new_base = base_adult_fare FROM #fare_lock;

        SELECT @old_base = fare.base_adult_fare
        FROM dbo.SCHEDULED_FLIGHT_FARE AS fare
        WHERE fare.scheduled_flight_id = @old_sf
          AND fare.class_code = @class_code;

        IF @old_base IS NULL
        BEGIN
            SET @msg = CONCAT(
                N'NO_FARE_FOR_CLASS: old_scheduled_flight_id=', @old_sf,
                N' class_code=', @class_code);
            THROW 50308, @msg, 1;
        END;

        /*---- Seat capacity (seat-occupying only) ---------------------------*/
        SET @seats_needed = CASE WHEN @occupies_seat = 1 THEN 1 ELSE 0 END;

        IF @seats_needed > 0
           AND (
                SELECT COUNT(*)
                FROM dbo.TICKET AS t
                WHERE t.scheduled_flight_id = @new_scheduled_flight_id
                  AND t.class_code = @class_code
                  AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
                  AND t.occupies_seat = 1
                  AND t.ticket_id <> @ticket_id
              ) + @seats_needed >
              (
                SELECT acc.seat_capacity
                FROM dbo.SCHEDULED_FLIGHT AS sf
                INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
                    ON acc.aircraft_code = sf.aircraft_code
                   AND acc.class_code = @class_code
                WHERE sf.scheduled_flight_id = @new_scheduled_flight_id
              )
        BEGIN
            SET @msg = CONCAT(
                N'SEAT_CAPACITY: new_scheduled_flight_id=', @new_scheduled_flight_id,
                N' class_code=', @class_code, N' has no seat available');
            THROW 50311, @msg, 1;
        END;

        /*---- Gap rule (treat this ticket as on new flight; exclude self) ---*/
        IF EXISTS (
            SELECT 1
            FROM dbo.TICKET AS other
            INNER JOIN dbo.SCHEDULED_FLIGHT AS osf
                ON osf.scheduled_flight_id = other.scheduled_flight_id
            WHERE other.passenger_id = @passenger_id
              AND other.ticket_id <> @ticket_id
              AND other.status_code IN ('CONFIRMED', 'RESCHEDULED')
              AND NOT (
                    (@new_dep >= DATEADD(HOUR, 2, osf.arrival_dt))
                 OR (osf.departure_dt >= DATEADD(HOUR, 2, @new_arr))
                )
        )
        BEGIN
            SET @msg = CONCAT(
                N'GAP_RULE: ticket_id=', @ticket_id,
                N' new flight overlaps or is within 2h of another active ticket');
            THROW 50312, @msg, 1;
        END;

        /* Infant gap on new flight (same passenger as infant) */
        IF @infant_ticket_id IS NOT NULL
        BEGIN
            SELECT @inf_pax = passenger_id FROM dbo.TICKET WHERE ticket_id = @infant_ticket_id;
            IF EXISTS (
                SELECT 1
                FROM dbo.TICKET AS other
                INNER JOIN dbo.SCHEDULED_FLIGHT AS osf
                    ON osf.scheduled_flight_id = other.scheduled_flight_id
                WHERE other.passenger_id = @inf_pax
                  AND other.ticket_id <> @infant_ticket_id
                  AND other.status_code IN ('CONFIRMED', 'RESCHEDULED')
                  AND NOT (
                        (@new_dep >= DATEADD(HOUR, 2, osf.arrival_dt))
                     OR (osf.departure_dt >= DATEADD(HOUR, 2, @new_arr))
                    )
            )
            BEGIN
                SET @msg = CONCAT(
                    N'GAP_RULE: linked lap infant ticket_id=', @infant_ticket_id,
                    N' would violate 2h gap on new flight');
                THROW 50312, @msg, 1;
            END;
        END;

        /*---- Child accompaniment on NEW flight -----------------------------*/
        SET @dep_date = CAST(@new_dep AS DATE);
        SELECT @pax_age =
            DATEDIFF(YEAR, p.date_of_birth, @dep_date)
            - CASE
                  WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, @dep_date), p.date_of_birth)
                       > @dep_date THEN 1 ELSE 0
              END
        FROM dbo.PASSENGER AS p
        WHERE p.passenger_id = @passenger_id;

        IF @pax_age <= 12
           AND NOT (@um_service_booked = 1 AND @offers_um = 1)
           AND NOT EXISTS (
                SELECT 1
                FROM dbo.TICKET AS adult_t
                INNER JOIN dbo.PASSENGER AS adult_p
                    ON adult_p.passenger_id = adult_t.passenger_id
                CROSS APPLY (
                    SELECT
                        DATEDIFF(YEAR, adult_p.date_of_birth, @dep_date)
                        - CASE
                              WHEN DATEADD(
                                       YEAR,
                                       DATEDIFF(YEAR, adult_p.date_of_birth, @dep_date),
                                       adult_p.date_of_birth
                                   ) > @dep_date
                              THEN 1 ELSE 0
                          END AS age
                ) AS aa
                WHERE adult_t.booking_id = @booking_id
                  AND adult_t.segment_no = @segment_no
                  AND adult_t.passenger_id <> @passenger_id
                  AND adult_t.status_code IN ('CONFIRMED', 'RESCHEDULED')
                  AND adult_t.scheduled_flight_id = @new_scheduled_flight_id
                  AND aa.age >= 18
            )
        BEGIN
            SET @msg = CONCAT(
                N'CHILD_UNACCOMPANIED: ticket_id=', @ticket_id,
                N' age=', @pax_age,
                N' would have no accompanying adult on new flight');
            THROW 50314, @msg, 1;
        END;

        /*---- Adult leaving child on OLD flight -----------------------------*/
        IF @pax_age >= 18
           AND EXISTS (
                SELECT 1
                FROM dbo.TICKET AS child_t
                INNER JOIN dbo.PASSENGER AS child_p
                    ON child_p.passenger_id = child_t.passenger_id
                CROSS APPLY (
                    SELECT
                        DATEDIFF(YEAR, child_p.date_of_birth, CAST(@old_dep AS DATE))
                        - CASE
                              WHEN DATEADD(
                                       YEAR,
                                       DATEDIFF(YEAR, child_p.date_of_birth, CAST(@old_dep AS DATE)),
                                       child_p.date_of_birth
                                   ) > CAST(@old_dep AS DATE)
                              THEN 1 ELSE 0
                          END AS age
                ) AS ca
                WHERE child_t.booking_id = @booking_id
                  AND child_t.segment_no = @segment_no
                  AND child_t.ticket_id <> @ticket_id
                  AND child_t.ticket_id <> ISNULL(@infant_ticket_id, -1)
                  AND child_t.status_code IN ('CONFIRMED', 'RESCHEDULED')
                  AND child_t.scheduled_flight_id = @old_sf
                  AND ca.age <= 12
                  AND NOT (
                        child_t.um_service_booked = 1
                        AND @offers_um = 1
                      )
                  AND NOT EXISTS (
                        SELECT 1
                        FROM dbo.TICKET AS other_adult
                        INNER JOIN dbo.PASSENGER AS other_p
                            ON other_p.passenger_id = other_adult.passenger_id
                        CROSS APPLY (
                            SELECT
                                DATEDIFF(YEAR, other_p.date_of_birth, CAST(@old_dep AS DATE))
                                - CASE
                                      WHEN DATEADD(
                                               YEAR,
                                               DATEDIFF(YEAR, other_p.date_of_birth, CAST(@old_dep AS DATE)),
                                               other_p.date_of_birth
                                           ) > CAST(@old_dep AS DATE)
                                      THEN 1 ELSE 0
                                  END AS age
                        ) AS oa
                        WHERE other_adult.booking_id = @booking_id
                          AND other_adult.segment_no = @segment_no
                          AND other_adult.ticket_id <> @ticket_id
                          AND other_adult.passenger_id <> child_t.passenger_id
                          AND other_adult.status_code IN ('CONFIRMED', 'RESCHEDULED')
                          AND other_adult.scheduled_flight_id = @old_sf
                          AND oa.age >= 18
                    )
            )
        BEGIN
            SET @msg = CONCAT(
                N'ADULT_LEAVES_CHILD: ticket_id=', @ticket_id,
                N' would leave a passenger aged <= 12 without accompanying adult on old flight');
            THROW 50315, @msg, 1;
        END;

        /*---- Fees (booking fare % applied to positive base gap) ------------*/
        SELECT @reschedule_fee = pol.reschedule_fee
        FROM dbo.AIRLINE_CLASS_POLICY AS pol
        WHERE pol.airline_id = @airline_id
          AND pol.class_code = @class_code;

        IF @reschedule_fee IS NULL
            SET @reschedule_fee = 0;

        /*
          Same age/seating percentages as booking fare_paid (FEATURE_CONTRACT):
            ADT 100%; CHD child%; SNR senior%;
            INF LAP infant_lap%; INF SEAT child%.
          Structure matches 07b Phase 9 (positive gap only) but INF is not 100%.
        */
        SET @fare_diff =
            CASE
                WHEN @new_base > @old_base THEN
                    ROUND(
                        (@new_base - @old_base) *
                        CASE
                            WHEN @age_category_code = 'CHD' THEN @child_fare_pct / 100.0
                            WHEN @age_category_code = 'SNR' THEN @senior_fare_pct / 100.0
                            WHEN @age_category_code = 'INF' AND @infant_seating = 'LAP'
                                THEN @infant_lap_fare_pct / 100.0
                            WHEN @age_category_code = 'INF'
                                THEN @child_fare_pct / 100.0
                            ELSE 1.0
                        END,
                        2)
                ELSE CAST(0 AS DECIMAL(10,2))
            END;

        SET @total_charged = CAST(@reschedule_fee + @fare_diff AS DECIMAL(10,2));

        /* Meal: clear if not offered on new flight */
        SET @new_meal_id = @meal_id;
        IF @meal_id IS NOT NULL
           AND NOT EXISTS (
                SELECT 1
                FROM dbo.FLIGHT_MEAL AS fm
                WHERE fm.flight_id = @new_flight_id
                  AND fm.meal_id = @meal_id
            )
        BEGIN
            SET @new_meal_id = NULL;
            SET @meal_cleared = 1;
        END;

        /* Infant fee/diff if moving together */
        IF @infant_ticket_id IS NOT NULL
        BEGIN
            SET @infant_fee = @reschedule_fee; /* same airline/class policy */
            SET @infant_diff =
                CASE
                    WHEN @new_base > @old_base THEN
                        ROUND(
                            (@new_base - @old_base) *
                            CASE
                                WHEN @infant_age_cat = 'CHD' THEN @child_fare_pct / 100.0
                                WHEN @infant_age_cat = 'SNR' THEN @senior_fare_pct / 100.0
                                WHEN @infant_age_cat = 'INF' AND @infant_seating_linked = 'LAP'
                                    THEN @infant_lap_fare_pct / 100.0
                                WHEN @infant_age_cat = 'INF'
                                    THEN @child_fare_pct / 100.0
                                ELSE 1.0
                            END,
                            2)
                    ELSE CAST(0 AS DECIMAL(10,2))
                END;
            SET @infant_total = CAST(@infant_fee + @infant_diff AS DECIMAL(10,2));
            SET @infant_new_meal = @infant_meal_id;
            IF @infant_meal_id IS NOT NULL
               AND NOT EXISTS (
                    SELECT 1 FROM dbo.FLIGHT_MEAL AS fm
                    WHERE fm.flight_id = @new_flight_id AND fm.meal_id = @infant_meal_id
                )
            BEGIN
                SET @infant_new_meal = NULL;
                SET @infant_meal_cleared = 1;
            END;
        END;

        /*---- Writes: log → payment → ticket UPDATE -------------------------*/
        INSERT INTO dbo.RESCHEDULE_LOG (
            ticket_id, old_scheduled_flight_id, new_scheduled_flight_id,
            requested_datetime, reschedule_fee, fare_difference_charged
        )
        VALUES (
            @ticket_id, @old_sf, @new_scheduled_flight_id,
            @req, @reschedule_fee, @fare_diff
        );

        IF @total_charged > 0
        BEGIN
            INSERT INTO dbo.PAYMENT (
                booking_id, payment_method_code, amount, payment_datetime, payment_purpose
            )
            VALUES (
                @booking_id, @payment_method_code, @total_charged, @req, 'RESCHEDULE'
            );
        END;

        UPDATE dbo.TICKET
        SET scheduled_flight_id = @new_scheduled_flight_id,
            status_code = 'RESCHEDULED',
            meal_id = @new_meal_id
        WHERE ticket_id = @ticket_id;

        IF @infant_ticket_id IS NOT NULL
        BEGIN
            INSERT INTO dbo.RESCHEDULE_LOG (
                ticket_id, old_scheduled_flight_id, new_scheduled_flight_id,
                requested_datetime, reschedule_fee, fare_difference_charged
            )
            VALUES (
                @infant_ticket_id, @old_sf, @new_scheduled_flight_id,
                @req, @infant_fee, @infant_diff
            );

            IF @infant_total > 0
            BEGIN
                INSERT INTO dbo.PAYMENT (
                    booking_id, payment_method_code, amount, payment_datetime, payment_purpose
                )
                VALUES (
                    @booking_id, @payment_method_code, @infant_total, @req, 'RESCHEDULE'
                );
            END;

            UPDATE dbo.TICKET
            SET scheduled_flight_id = @new_scheduled_flight_id,
                status_code = 'RESCHEDULED',
                meal_id = @infant_new_meal
            WHERE ticket_id = @infant_ticket_id;
        END;

        SELECT
            @ticket_id AS ticket_id,
            CAST('RESCHEDULED' AS VARCHAR(32)) AS outcome,
            @old_sf AS old_scheduled_flight_id,
            @new_scheduled_flight_id AS new_scheduled_flight_id,
            @reschedule_fee AS reschedule_fee,
            @fare_diff AS fare_difference_charged,
            @total_charged AS total_charged,
            @meal_cleared AS meal_cleared;

        IF @opened_tran = 1
            COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @opened_tran = 1 AND @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

PRINT N'02_procedure.sql: created dbo.usp_RescheduleTicket.';
GO
