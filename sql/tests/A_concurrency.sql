/*
================================================================================
  Member A — A_concurrency.sql
  Two-session instructions: last-seat race — exactly one booking succeeds.

  Status: NOT EXECUTED (manual two-session script; not run in this agent session
  unless both sessions were actually started).

  Setup: pick a (scheduled_flight_id, class) with exactly 1 seat remaining.
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

PRINT N'NOT EXECUTED A_concurrency last-seat race (manual two-session)';
PRINT N'---';
PRINT N'Session 1 and Session 2: connect to TSI_DB with -I (QUOTED_IDENTIFIER ON).';
PRINT N'';
PRINT N'-- 0) Finder (run once in either session):';
PRINT N'SELECT TOP 1 sf.scheduled_flight_id, fare.class_code,';
PRINT N'       acc.seat_capacity - COUNT(t.ticket_id) AS seats_left, f.airline_id';
PRINT N'FROM dbo.SCHEDULED_FLIGHT sf';
PRINT N'JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id';
PRINT N'JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code = sf.aircraft_code';
PRINT N'JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = acc.class_code';
PRINT N'LEFT JOIN dbo.TICKET t ON t.scheduled_flight_id = sf.scheduled_flight_id AND t.class_code = fare.class_code';
PRINT N'  AND t.status_code IN (''CONFIRMED'',''RESCHEDULED'') AND t.occupies_seat = 1';
PRINT N'WHERE sf.departure_dt >= ''2026-12-01 00:00:00 +08:00''';
PRINT N'GROUP BY sf.scheduled_flight_id, fare.class_code, acc.seat_capacity, f.airline_id';
PRINT N'HAVING acc.seat_capacity - COUNT(t.ticket_id) = 1;';
PRINT N'';
PRINT N'-- 1) Each session prepares its own customer/passenger and TicketLineType';
PRINT N'--    for that flight/class (one adult OW CARD, @RequestDateTime fixed).';
PRINT N'';
PRINT N'-- 2) Synchronize: both sessions run BEGIN TRANSACTION; then both call';
PRINT N'--    EXEC dbo.usp_CreateBooking ... at the same time.';
PRINT N'';
PRINT N'-- 3) Expected: exactly one session COMMITs successfully; the other';
PRINT N'--    raises 50120 SEAT_CAPACITY (UPDLOCK/HOLDLOCK on fare row serializes).';
PRINT N'';
PRINT N'-- 4) ROLLBACK both sessions afterward so baseline data is unchanged.';
GO
