/*
================================================================================
  Member B — B_concurrency.sql
  Two-session: cancel two tickets of the same NEW customer at once → exactly
  one CREDIT_ACCOUNT.

  STATUS: NOT EXECUTED unless you manually run Session 1 and Session 2 in
  parallel (two sqlcmd windows). This file alone only prepares shared setup
  when run as a single script with @mode = 'setup' / 'verify'.

  Manual run:
    1. Session setup:  set @mode='setup'  — creates customer + 2 active tickets;
                       prints @customer_id, @ticket_a, @ticket_b
    2. Session 1: EXEC usp_CancelTicket @ticket_a, @REQ;  (commit)
    3. Session 2: EXEC usp_CancelTicket @ticket_b, @REQ;  (commit)  — same time
    4. Verify:    set @mode='verify' — expect CREDIT_ACCOUNT count = 1
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ARITHABORT ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

PRINT N'B_concurrency.sql: SCRIPT WRITTEN — NOT EXECUTED (two-session manual).';
PRINT N'--- Begin pasteable Session setup ---';
GO

DECLARE @mode VARCHAR(10) = 'setup'; /* setup | verify | skip */
DECLARE @REQ DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';

IF @mode = 'setup'
BEGIN
    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf1 INT, @sf2 INT;
    SELECT TOP 1 @sf1 = sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.airline_id = @mda AND sf.departure_dt >= DATEADD(DAY, 3, @REQ)
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @sf2 = sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE f.airline_id = @mda
      AND sf.scheduled_flight_id <> @sf1
      AND sf.departure_dt >= DATEADD(DAY, 6, @REQ)
    ORDER BY sf.departure_dt;

    DECLARE @dep1 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf1);
    DECLARE @dep2 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf2);

    INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
    VALUES ('B Concurrency', 'b.concurrency@test.example', @REQ);
    DECLARE @customer_id INT = SCOPE_IDENTITY();

    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES ('Con', 'One', '1990-01-01', 'BCONAAAAA1');
    DECLARE @p1 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES ('Con', 'Two', '1991-01-01', 'BCONBBBBB2');
    DECLARE @p2 INT = SCOPE_IDENTITY();

    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES ('BCONAAAAAA', @customer_id, @mda, 'OW', @REQ);
    DECLARE @b1 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET
        (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
         status_code, original_departure_dt, fare_paid)
    VALUES (@b1, @p1, 1, @sf1, 'E', 'ADT', 'CONFIRMED', @dep1, 250.00);
    DECLARE @ticket_a INT = SCOPE_IDENTITY();

    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES ('BCONBBBBBB', @customer_id, @mda, 'OW', @REQ);
    DECLARE @b2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET
        (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
         status_code, original_departure_dt, fare_paid)
    VALUES (@b2, @p2, 1, @sf2, 'E', 'ADT', 'CONFIRMED', @dep2, 260.00);
    DECLARE @ticket_b INT = SCOPE_IDENTITY();

    SELECT @customer_id AS customer_id, @ticket_a AS ticket_a, @ticket_b AS ticket_b, @REQ AS request_dt;
    PRINT N'Session 1: EXEC dbo.usp_CancelTicket @ticket_a, @REQ;';
    PRINT N'Session 2: EXEC dbo.usp_CancelTicket @ticket_b, @REQ;';
END
ELSE IF @mode = 'verify'
BEGIN
    DECLARE @cid INT = (
        SELECT customer_id FROM dbo.CUSTOMER WHERE email = 'b.concurrency@test.example'
    );
    DECLARE @acct INT = (SELECT COUNT(*) FROM dbo.CREDIT_ACCOUNT WHERE customer_id = @cid);
    DECLARE @entries INT = (
        SELECT COUNT(*)
        FROM dbo.CREDIT_ENTRY ce
        JOIN dbo.CREDIT_ACCOUNT ca ON ca.credit_account_id = ce.credit_account_id
        WHERE ca.customer_id = @cid
    );
    IF @acct = 1 AND @entries = 2
        PRINT CONCAT('PASS B_CONC one CREDIT_ACCOUNT expected=1 acct/2 entries actual=', @acct, '/', @entries);
    ELSE
        PRINT CONCAT('FAIL B_CONC one CREDIT_ACCOUNT expected=1/2 actual=', @acct, '/', @entries);
END
ELSE
    PRINT N'B_concurrency.sql: mode=skip — NOT EXECUTED.';
GO
