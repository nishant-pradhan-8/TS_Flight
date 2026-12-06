/*
================================================================================
  Member C — 03_trigger.sql
  Object: dbo.trg_RESCHEDULE_LOG_validate (AFTER INSERT on RESCHEDULE_LOG)

  Purpose:
    Defence-in-depth validation of every RESCHEDULE_LOG insert (including raw
    inserts that bypass usp_RescheduleTicket).

  Business rules enforced (each proven 0 violating rows on baseline):
    - Old/new flights same airline and same origin/destination airports
    - Ticket class has a fare on the new flight
    - requested_datetime at least 24 hours before old flight departure
    - New departure within 1 year of ticket.original_departure_dt
    - New flight airline matches BOOKING.airline_id
    - Chain continuity: old = previous log's new, or original booked flight
      for the first log row (matched via original_departure_dt + booking airline)

  Parameters: n/a (trigger)

  Error codes (50350–50359):
    50350 ROUTE_OR_AIRLINE_MISMATCH
    50351 NO_FARE_FOR_CLASS
    50352 REQUEST_WITHIN_24H
    50353 OUTSIDE_ONE_YEAR_WINDOW
    50354 BOOKING_AIRLINE_MISMATCH
    50355 CHAIN_CONTINUITY

  How to explain in a presentation:
    1. AFTER INSERT, set-based over inserted — never updates RESCHEDULE_LOG.
    2. Each check was a whole-table SELECT returning 0 rows before CREATE.
    3. Chain continuity stops “jump” logs that skip an intermediate flight.
    4. Complements usp_RescheduleTicket; catches hand-crafted inserts.
    5. Error range 50350+ keeps trigger failures distinct from procedure 50301+.

  Tests: sql/tests/C_trigger.sql
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

PRINT N'03_trigger.sql: baseline proof — old/new airline or route mismatch (expect 0)';
SELECT r.reschedule_id, r.ticket_id
FROM dbo.RESCHEDULE_LOG AS r
INNER JOIN dbo.SCHEDULED_FLIGHT AS o ON o.scheduled_flight_id = r.old_scheduled_flight_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS n ON n.scheduled_flight_id = r.new_scheduled_flight_id
INNER JOIN dbo.FLIGHT AS fo ON fo.flight_id = o.flight_id
INNER JOIN dbo.FLIGHT AS fn ON fn.flight_id = n.flight_id
WHERE fo.airline_id <> fn.airline_id
   OR fo.origin_airport_code <> fn.origin_airport_code
   OR fo.destination_airport_code <> fn.destination_airport_code;

PRINT N'03_trigger.sql: baseline proof — no fare for class on new flight (expect 0)';
SELECT r.reschedule_id, r.ticket_id, t.class_code
FROM dbo.RESCHEDULE_LOG AS r
INNER JOIN dbo.TICKET AS t ON t.ticket_id = r.ticket_id
WHERE NOT EXISTS (
    SELECT 1
    FROM dbo.SCHEDULED_FLIGHT_FARE AS fare
    WHERE fare.scheduled_flight_id = r.new_scheduled_flight_id
      AND fare.class_code = t.class_code
);

PRINT N'03_trigger.sql: baseline proof — request < 24h before old departure (expect 0)';
SELECT r.reschedule_id, r.ticket_id
FROM dbo.RESCHEDULE_LOG AS r
INNER JOIN dbo.SCHEDULED_FLIGHT AS o ON o.scheduled_flight_id = r.old_scheduled_flight_id
WHERE r.requested_datetime > DATEADD(HOUR, -24, o.departure_dt);

PRINT N'03_trigger.sql: baseline proof — new departure outside 1-year window (expect 0)';
SELECT r.reschedule_id, r.ticket_id
FROM dbo.RESCHEDULE_LOG AS r
INNER JOIN dbo.TICKET AS t ON t.ticket_id = r.ticket_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS n ON n.scheduled_flight_id = r.new_scheduled_flight_id
WHERE n.departure_dt > DATEADD(YEAR, 1, t.original_departure_dt);

PRINT N'03_trigger.sql: baseline proof — new flight airline <> booking airline (expect 0)';
SELECT r.reschedule_id, r.ticket_id
FROM dbo.RESCHEDULE_LOG AS r
INNER JOIN dbo.TICKET AS t ON t.ticket_id = r.ticket_id
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS n ON n.scheduled_flight_id = r.new_scheduled_flight_id
INNER JOIN dbo.FLIGHT AS fn ON fn.flight_id = n.flight_id
WHERE b.airline_id <> fn.airline_id;

PRINT N'03_trigger.sql: baseline proof — chain continuity breaks (expect 0)';
;WITH ordered AS (
    SELECT
        r.reschedule_id,
        r.ticket_id,
        r.old_scheduled_flight_id,
        r.new_scheduled_flight_id,
        ROW_NUMBER() OVER (PARTITION BY r.ticket_id ORDER BY r.reschedule_id) AS rn,
        LAG(r.new_scheduled_flight_id) OVER (
            PARTITION BY r.ticket_id ORDER BY r.reschedule_id
        ) AS prev_new
    FROM dbo.RESCHEDULE_LOG AS r
)
SELECT o.reschedule_id, o.ticket_id, o.old_scheduled_flight_id, o.prev_new
FROM ordered AS o
INNER JOIN dbo.TICKET AS t ON t.ticket_id = o.ticket_id
INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
WHERE (
        o.rn = 1
        AND NOT EXISTS (
            SELECT 1
            FROM dbo.SCHEDULED_FLIGHT AS sf
            INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
            WHERE sf.scheduled_flight_id = o.old_scheduled_flight_id
              AND sf.departure_dt = t.original_departure_dt
              AND f.airline_id = b.airline_id
        )
      )
   OR (
        o.rn > 1
        AND o.old_scheduled_flight_id <> o.prev_new
      );
GO

CREATE OR ALTER TRIGGER dbo.trg_RESCHEDULE_LOG_validate
ON dbo.RESCHEDULE_LOG
AFTER INSERT
AS
BEGIN
    IF @@ROWCOUNT = 0 RETURN;
    SET NOCOUNT ON;

    /* 50350 — old/new same airline and airports */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.SCHEDULED_FLIGHT AS o ON o.scheduled_flight_id = i.old_scheduled_flight_id
        INNER JOIN dbo.SCHEDULED_FLIGHT AS n ON n.scheduled_flight_id = i.new_scheduled_flight_id
        INNER JOIN dbo.FLIGHT AS fo ON fo.flight_id = o.flight_id
        INNER JOIN dbo.FLIGHT AS fn ON fn.flight_id = n.flight_id
        WHERE fo.airline_id <> fn.airline_id
           OR fo.origin_airport_code <> fn.origin_airport_code
           OR fo.destination_airport_code <> fn.destination_airport_code
    )
        THROW 50350, 'ROUTE_OR_AIRLINE_MISMATCH: RESCHEDULE_LOG old/new flights differ in airline or origin/destination', 1;

    /* 50351 — fare for ticket class on new flight */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.TICKET AS t ON t.ticket_id = i.ticket_id
        WHERE NOT EXISTS (
            SELECT 1
            FROM dbo.SCHEDULED_FLIGHT_FARE AS fare
            WHERE fare.scheduled_flight_id = i.new_scheduled_flight_id
              AND fare.class_code = t.class_code
        )
    )
        THROW 50351, 'NO_FARE_FOR_CLASS: ticket class has no fare on the new scheduled flight', 1;

    /* 50352 — request at least 24h before old departure (exact 24h OK) */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.SCHEDULED_FLIGHT AS o ON o.scheduled_flight_id = i.old_scheduled_flight_id
        WHERE i.requested_datetime > DATEADD(HOUR, -24, o.departure_dt)
    )
        THROW 50352, 'REQUEST_WITHIN_24H: requested_datetime is less than 24 hours before old flight departure', 1;

    /* 50353 — new departure within 1 year of original_departure_dt */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.TICKET AS t ON t.ticket_id = i.ticket_id
        INNER JOIN dbo.SCHEDULED_FLIGHT AS n ON n.scheduled_flight_id = i.new_scheduled_flight_id
        WHERE n.departure_dt > DATEADD(YEAR, 1, t.original_departure_dt)
    )
        THROW 50353, 'OUTSIDE_ONE_YEAR_WINDOW: new departure is more than 1 year after original_departure_dt', 1;

    /* 50354 — new flight airline = booking airline */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.TICKET AS t ON t.ticket_id = i.ticket_id
        INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
        INNER JOIN dbo.SCHEDULED_FLIGHT AS n ON n.scheduled_flight_id = i.new_scheduled_flight_id
        INNER JOIN dbo.FLIGHT AS fn ON fn.flight_id = n.flight_id
        WHERE b.airline_id <> fn.airline_id
    )
        THROW 50354, 'BOOKING_AIRLINE_MISMATCH: new flight airline differs from booking.airline_id', 1;

    /* 50355 — chain continuity */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.TICKET AS t ON t.ticket_id = i.ticket_id
        INNER JOIN dbo.BOOKING AS b ON b.booking_id = t.booking_id
        OUTER APPLY (
            SELECT TOP (1) r.new_scheduled_flight_id AS prev_new
            FROM dbo.RESCHEDULE_LOG AS r
            WHERE r.ticket_id = i.ticket_id
              AND r.reschedule_id < i.reschedule_id
            ORDER BY r.reschedule_id DESC
        ) AS prev
        WHERE (
                prev.prev_new IS NOT NULL
                AND i.old_scheduled_flight_id <> prev.prev_new
              )
           OR (
                prev.prev_new IS NULL
                AND NOT EXISTS (
                    SELECT 1
                    FROM dbo.SCHEDULED_FLIGHT AS sf
                    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
                    WHERE sf.scheduled_flight_id = i.old_scheduled_flight_id
                      AND sf.departure_dt = t.original_departure_dt
                      AND f.airline_id = b.airline_id
                )
              )
    )
        THROW 50355, 'CHAIN_CONTINUITY: old flight must equal previous log new flight (or original booked flight for first log)', 1;
END;
GO

PRINT N'03_trigger.sql: created dbo.trg_RESCHEDULE_LOG_validate.';
GO
