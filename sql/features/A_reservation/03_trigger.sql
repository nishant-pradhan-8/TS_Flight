/*
================================================================================
  Member A — 03_trigger.sql
  Object: dbo.trg_TICKET_guard (AFTER INSERT, UPDATE ON dbo.TICKET)

  Purpose:
    Defence-in-depth: reject invalid TICKET rows even when DML bypasses
    usp_CreateBooking (raw INSERT/UPDATE).

  Business rules enforced (error 50150–50157):
    50150 TICKET_AIRLINE_MISMATCH
    50151 TICKET_SEAT_CAPACITY
    50152 TICKET_PASSENGER_CAP
    50153 TICKET_UM_NOT_OFFERED
    50154 TICKET_WHEELCHAIR_NOT_OFFERED
    50155 TICKET_MEAL_NOT_OFFERED
    50156 TICKET_CHILD_MEAL_AGE
    50157 TICKET_LAP_ADULT_LINK

  Parameters: n/a (trigger)

  How to explain in a presentation:
    1. AFTER trigger; set-based over inserted; never UPDATEs TICKET (no recursion).
    2. UPDATE(col) gates skip work on B cancel / C reschedule when irrelevant.
    3. Capacity only when a row becomes/stays active and seat-occupying.
    4. Each check was proven as a SELECT returning 0 rows on baseline data.
    5. Complements the filtered unique index and usp_CreateBooking validations.

  Tests: sql/tests/A_trigger.sql
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*==============================================================================
  Baseline consistency proofs — each must return 0 rows on current data.
  If any returns rows: do NOT alter data; report and exclude/relax that check.
==============================================================================*/

PRINT N'03_trigger.sql: baseline proof — airline mismatch (expect 0)';
SELECT t.ticket_id, b.airline_id AS booking_airline, f.airline_id AS flight_airline
FROM dbo.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
WHERE b.airline_id <> f.airline_id;

PRINT N'03_trigger.sql: baseline proof — seat capacity (expect 0)';
SELECT
    t.scheduled_flight_id,
    t.class_code,
    COUNT(*) AS seat_occupying_active,
    acc.seat_capacity
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
    ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = t.class_code
WHERE t.status_code IN ('CONFIRMED', 'RESCHEDULED')
  AND t.occupies_seat = 1
GROUP BY t.scheduled_flight_id, t.class_code, acc.seat_capacity
HAVING COUNT(*) > acc.seat_capacity;

PRINT N'03_trigger.sql: baseline proof — passenger cap (expect 0)';
SELECT
    b.booking_id,
    b.airline_id,
    al.max_pax_per_booking,
    COUNT(DISTINCT t.passenger_id) AS pax_count
FROM dbo.BOOKING AS b
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
INNER JOIN dbo.TICKET AS t ON t.booking_id = b.booking_id
WHERE al.max_pax_per_booking IS NOT NULL
GROUP BY b.booking_id, b.airline_id, al.max_pax_per_booking
HAVING COUNT(DISTINCT t.passenger_id) > al.max_pax_per_booking;

PRINT N'03_trigger.sql: baseline proof — UM without airline UM (expect 0)';
SELECT t.ticket_id, b.airline_id
FROM dbo.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.um_service_booked = 1 AND al.offers_um_service = 0;

PRINT N'03_trigger.sql: baseline proof — wheelchair without offer (expect 0)';
SELECT t.ticket_id, b.airline_id
FROM dbo.TICKET AS t
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
WHERE t.wheelchair_requested = 1 AND al.offers_wheelchair = 0;

PRINT N'03_trigger.sql: baseline proof — meal not on flight (expect 0)';
SELECT t.ticket_id, t.meal_id, sf.flight_id
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE t.meal_id IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM dbo.FLIGHT_MEAL AS fm
      WHERE fm.flight_id = sf.flight_id AND fm.meal_id = t.meal_id
  );

PRINT N'03_trigger.sql: baseline proof — child meal wrong age (expect 0)';
SELECT t.ticket_id, a.age
FROM dbo.TICKET AS t
INNER JOIN dbo.MEAL AS m ON m.meal_id = t.meal_id
INNER JOIN dbo.PASSENGER AS p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) AS a
WHERE m.is_child_meal = 1 AND (a.age < 2 OR a.age > 11);

PRINT N'03_trigger.sql: baseline proof — lap adult link (expect 0)';
SELECT t.ticket_id, t.lap_adult_ticket_id
FROM dbo.TICKET AS t
INNER JOIN dbo.TICKET AS adt ON adt.ticket_id = t.lap_adult_ticket_id
INNER JOIN dbo.PASSENGER AS pa ON pa.passenger_id = adt.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, pa.date_of_birth, CAST(adt.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, pa.date_of_birth, CAST(adt.original_departure_dt AS DATE)), pa.date_of_birth)
                     > CAST(adt.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS adult_age
) AS ages
WHERE t.infant_seating = 'LAP'
  AND (
        adt.booking_id <> t.booking_id
     OR adt.segment_no <> t.segment_no
     OR ages.adult_age < 18
  );
GO

CREATE OR ALTER TRIGGER dbo.trg_TICKET_guard
ON dbo.TICKET
AFTER INSERT, UPDATE
AS
BEGIN
    IF @@ROWCOUNT = 0 RETURN;
    SET NOCOUNT ON;

    /b.booking_id,
     b.booking_ref,
     b.customer_id,
     b.airline_id,
     b.trip_type_code,
     b.booking_datetime,
     sf.scheduled_flight_id,
     sf.flight_id,
     sf.aircraft_code,
     sf.departure_dt,
     sf.arrival_dt,
     f.flight_id,
     f.airline_id,
     f.flight_number,
     f.origin_airport_code,
     f.destination_airport_code------------------------------------------------------------------
      50150 — ticket flight airline must match booking airline
      Skip when neither scheduled_flight_id nor booking_id changed (UPDATE)
    ------------------------------------------------------------------*/
    IF UPDATE(scheduled_flight_id) OR UPDATE(booking_id) OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.BOOKING AS b ON b.booking_id = i.booking_id
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = i.scheduled_flight_id
            INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
            WHERE b.airline_id <> f.airline_id
        )
            THROW 50150, 'TICKET_AIRLINE_MISMATCH: ticket flight airline <> booking airline', 1;
    END;

    /*------------------------------------------------------------------
      50151 — seat capacity for affected (flight, class)
      Only when a row becomes/stays active and seat-occupying.
      Skip pure non-capacity column updates when status/flight/class/infant unchanged.
    ------------------------------------------------------------------*/
    IF UPDATE(scheduled_flight_id) OR UPDATE(class_code) OR UPDATE(status_code)
       OR UPDATE(infant_seating) OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM (
                SELECT DISTINCT i.scheduled_flight_id, i.class_code
                FROM inserted AS i
                WHERE i.status_code IN ('CONFIRMED', 'RESCHEDULED')
                  AND i.occupies_seat = 1
            ) AS aff
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
                ON sf.scheduled_flight_id = aff.scheduled_flight_id
            INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
                ON acc.aircraft_code = sf.aircraft_code
               AND acc.class_code = aff.class_code
            WHERE (
                SELECT COUNT(*)
                FROM dbo.TICKET AS t
                WHERE t.scheduled_flight_id = aff.scheduled_flight_id
                  AND t.class_code = aff.class_code
                  AND t.status_code IN ('CONFIRMED', 'RESCHEDULED')
                  AND t.occupies_seat = 1
            ) > acc.seat_capacity
        )
            THROW 50151, 'TICKET_SEAT_CAPACITY: seat capacity exceeded for an affected (flight, class)', 1;
    END;

    /*------------------------------------------------------------------
      50152 — passenger cap for affected bookings
      Counts DISTINCT passengers of any status (infants included).
    ------------------------------------------------------------------*/
    IF UPDATE(booking_id) OR UPDATE(passenger_id) OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM (SELECT DISTINCT booking_id FROM inserted) AS aff
            INNER JOIN dbo.BOOKING AS b ON b.booking_id = aff.booking_id
            INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
            WHERE al.max_pax_per_booking IS NOT NULL
              AND (
                  SELECT COUNT(DISTINCT t.passenger_id)
                  FROM dbo.TICKET AS t
                  WHERE t.booking_id = b.booking_id
              ) > al.max_pax_per_booking
        )
            THROW 50152, 'TICKET_PASSENGER_CAP: booking exceeds airline max_pax_per_booking', 1;
    END;

    /*------------------------------------------------------------------
      50153 — UM booked only if airline offers UM
    ------------------------------------------------------------------*/
    IF UPDATE(um_service_booked) OR UPDATE(booking_id) OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.BOOKING AS b ON b.booking_id = i.booking_id
            INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
            WHERE i.um_service_booked = 1 AND al.offers_um_service = 0
        )
            THROW 50153, 'TICKET_UM_NOT_OFFERED: UM booked on an airline without UM service', 1;
    END;

    /*------------------------------------------------------------------
      50154 — wheelchair only if airline offers it
    ------------------------------------------------------------------*/
    IF UPDATE(wheelchair_requested) OR UPDATE(booking_id) OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.BOOKING AS b ON b.booking_id = i.booking_id
            INNER JOIN dbo.AIRLINE AS al ON al.airline_id = b.airline_id
            WHERE i.wheelchair_requested = 1 AND al.offers_wheelchair = 0
        )
            THROW 50154, 'TICKET_WHEELCHAIR_NOT_OFFERED: wheelchair on an airline without wheelchair service', 1;
    END;

    /*------------------------------------------------------------------
      50155 — meal must be offered on the ticket's flight
    ------------------------------------------------------------------*/
    IF UPDATE(meal_id) OR UPDATE(scheduled_flight_id) OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = i.scheduled_flight_id
            WHERE i.meal_id IS NOT NULL
              AND NOT EXISTS (
                  SELECT 1 FROM dbo.FLIGHT_MEAL AS fm
                  WHERE fm.flight_id = sf.flight_id AND fm.meal_id = i.meal_id
              )
        )
            THROW 50155, 'TICKET_MEAL_NOT_OFFERED: meal is not offered on the ticket flight', 1;
    END;

    /*------------------------------------------------------------------
      50156 — child meal only for ages 2–11 (age vs original_departure_dt date)
    ------------------------------------------------------------------*/
    IF UPDATE(meal_id) OR UPDATE(passenger_id) OR UPDATE(original_departure_dt)
       OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.MEAL AS m ON m.meal_id = i.meal_id
            INNER JOIN dbo.PASSENGER AS p ON p.passenger_id = i.passenger_id
            CROSS APPLY (
                SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(i.original_departure_dt AS DATE))
                     - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(i.original_departure_dt AS DATE)), p.date_of_birth)
                                 > CAST(i.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
            ) AS a
            WHERE m.is_child_meal = 1 AND (a.age < 2 OR a.age > 11)
        )
            THROW 50156, 'TICKET_CHILD_MEAL_AGE: child meal for an age outside 2-11', 1;
    END;

    /*------------------------------------------------------------------
      50157 — lap infant linked to adult ticket on same booking + segment, age >= 18
    ------------------------------------------------------------------*/
    IF UPDATE(lap_adult_ticket_id) OR UPDATE(infant_seating) OR UPDATE(booking_id)
       OR UPDATE(segment_no) OR UPDATE(passenger_id) OR UPDATE(original_departure_dt)
       OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            WHERE i.infant_seating = 'LAP'
              AND (
                    i.lap_adult_ticket_id IS NULL
                 OR NOT EXISTS (
                        SELECT 1
                        FROM dbo.TICKET AS adt
                        INNER JOIN dbo.PASSENGER AS pa ON pa.passenger_id = adt.passenger_id
                        CROSS APPLY (
                            SELECT DATEDIFF(YEAR, pa.date_of_birth, CAST(adt.original_departure_dt AS DATE))
                                 - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, pa.date_of_birth, CAST(adt.original_departure_dt AS DATE)), pa.date_of_birth)
                                             > CAST(adt.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS adult_age
                        ) AS ages
                        WHERE adt.ticket_id = i.lap_adult_ticket_id
                          AND adt.booking_id = i.booking_id
                          AND adt.segment_no = i.segment_no
                          AND ages.adult_age >= 18
                    )
              )
        )
            THROW 50157, 'TICKET_LAP_ADULT_LINK: lap infant must link to an adult ticket on same booking and segment', 1;
    END;
END;
GO

PRINT N'03_trigger.sql: created dbo.trg_TICKET_guard.';
GO
