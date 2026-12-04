/*
================================================================================
  TSI_DB — 09_data_profile.sql
  Read-only profiling queries for handoff / review.
  Safe to re-run; does not modify data.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

PRINT N'-- 1. Trip type mix (booking and ticket counts)';
SELECT b.trip_type_code, COUNT(DISTINCT b.booking_id) AS bookings, COUNT(*) AS tickets
FROM dbo.BOOKING b
JOIN dbo.TICKET t ON t.booking_id = b.booking_id
GROUP BY b.trip_type_code;
GO

PRINT N'-- 2. Passengers per booking';
SELECT pax, COUNT(*) AS bookings
FROM (
    SELECT booking_id, COUNT(DISTINCT passenger_id) AS pax
    FROM dbo.TICKET
    GROUP BY booking_id
) x
GROUP BY pax
ORDER BY pax;
GO

PRINT N'-- 3. Age category by year (based on original departure)';
SELECT YEAR(original_departure_dt) AS yr, age_category_code, COUNT(*) AS tickets
FROM dbo.TICKET
GROUP BY YEAR(original_departure_dt), age_category_code
ORDER BY yr, age_category_code;
GO

PRINT N'-- 4. Ticket status mix';
SELECT status_code, COUNT(*) AS tickets
FROM dbo.TICKET
GROUP BY status_code;
GO

PRINT N'-- 5. UM tickets in 2025 by airline';
SELECT b.airline_id, COUNT(*) AS um_tickets
FROM dbo.TICKET t
JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE t.um_service_booked = 1
  AND YEAR(t.original_departure_dt) = 2025
GROUP BY b.airline_id
ORDER BY b.airline_id;
GO

PRINT N'-- 6. Scenario bookings, status and ticket counts (SC-xxx)';
SELECT b.booking_ref, b.trip_type_code, t.status_code, COUNT(*) AS tickets
FROM dbo.BOOKING b
JOIN dbo.TICKET t ON t.booking_id = b.booking_id
WHERE b.booking_ref LIKE 'SC-%'
GROUP BY b.booking_ref, b.trip_type_code, t.status_code
ORDER BY b.booking_ref;
GO

PRINT N'-- 7. Same passenger on overlapping active flights';
SELECT COUNT(*) AS overlapping_pairs
FROM dbo.TICKET a
JOIN dbo.TICKET b
    ON b.passenger_id = a.passenger_id
   AND b.ticket_id > a.ticket_id
JOIN dbo.SCHEDULED_FLIGHT fa ON fa.scheduled_flight_id = a.scheduled_flight_id
JOIN dbo.SCHEDULED_FLIGHT fb ON fb.scheduled_flight_id = b.scheduled_flight_id
WHERE a.status_code <> 'CANCELLED'
  AND b.status_code <> 'CANCELLED'
  AND fa.departure_dt < fb.arrival_dt
  AND fb.departure_dt < fa.arrival_dt;
GO

PRINT N'-- 8. Credit situations (as of 2026-11-24)';
SELECT situation, COUNT(*) AS entries
FROM (
    SELECT CASE
             WHEN u.used IS NULL AND ce.expiry_date < '2026-11-24' THEN 'Expired unused'
             WHEN u.used IS NULL THEN 'Valid unused'
             WHEN u.used < ce.amount_issued THEN 'Partially used'
             ELSE 'Fully used'
           END AS situation
    FROM dbo.CREDIT_ENTRY ce
    LEFT JOIN (
        SELECT credit_entry_id, SUM(amount_applied) AS used
        FROM dbo.CREDIT_USAGE
        GROUP BY credit_entry_id
    ) u ON u.credit_entry_id = ce.credit_entry_id
) s
GROUP BY situation;
GO
