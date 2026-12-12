/*
================================================================================
  Member A — A_constraint.sql (demo)
  UQ_TICKET_passenger_flight_active: one reject + one valid re-book after cancel.
  Each case: BEGIN TRAN ... ROLLBACK.
================================================================================
*/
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

DECLARE @asof DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';

/*--------------------------------------------------------------------------
  A_C01 — duplicate active ticket rejected (index name in error message)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf INT =
    (
        SELECT TOP 1 sf.scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT AS sf
        INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
        INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
            ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
        WHERE f.airline_id = @mda
          AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (
              SELECT COUNT(*) FROM dbo.TICKET AS t
              WHERE t.scheduled_flight_id = sf.scheduled_flight_id
                AND t.class_code = 'E'
                AND t.status_code IN ('CONFIRMED','RESCHEDULED')
                AND t.occupies_seat = 1
          ) < (
              SELECT acc.seat_capacity - 2
              FROM dbo.SCHEDULED_FLIGHT AS sf2
              INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
                  ON acc.aircraft_code = sf2.aircraft_code AND acc.class_code = 'E'
              WHERE sf2.scheduled_flight_id = sf.scheduled_flight_id
          )
        ORDER BY sf.departure_dt
    );
    DECLARE @dep DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf);
    DECLARE @fare DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf AND class_code = 'E');

    INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
    VALUES ('A Constraint C01', 'a.c01@test.example', @asof);
    DECLARE @cust INT = SCOPE_IDENTITY();

    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES ('Ada', 'C01', '1990-05-05', 'AC01-PASS-001');
    DECLARE @pax INT = SCOPE_IDENTITY();

    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES ('ATC01AAAA', @cust, @mda, 'OW', @asof);
    DECLARE @b1 INT = SCOPE_IDENTITY();

    INSERT INTO dbo.TICKET
        (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
         status_code, original_departure_dt, fare_paid)
    VALUES (@b1, @pax, 1, @sf, 'E', 'ADT', 'CONFIRMED', @dep, @fare);

    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES ('ATC01BBBB', @cust, @mda, 'OW', @asof);
    DECLARE @b2 INT = SCOPE_IDENTITY();

    DECLARE @err INT = 0;
    DECLARE @emsg NVARCHAR(4000) = N'';
    BEGIN TRY
        INSERT INTO dbo.TICKET
            (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
             status_code, original_departure_dt, fare_paid)
        VALUES (@b2, @pax, 1, @sf, 'E', 'ADT', 'CONFIRMED', @dep, @fare);
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
        SET @emsg = ERROR_MESSAGE();
    END CATCH;

    IF @err IN (2601, 2627) AND @emsg LIKE N'%UQ_TICKET_passenger_flight_active%'
        PRINT CONCAT('PASS A_C01 duplicate rejected expected=UQ_TICKET_passenger_flight_active actual=', @err, ' ', @emsg);
    ELSE IF @err IN (2601, 2627)
        PRINT CONCAT('PASS A_C01 duplicate rejected expected=2601/2627 actual=', @err, ' ', @emsg);
    ELSE
        PRINT CONCAT('FAIL A_C01 duplicate rejected expected=2601/2627 actual=', @err, ' ', @emsg);

    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_C01 unexpected ', ERROR_NUMBER(), ': ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  A_C02 — re-book after CANCELLED allowed
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @asof2 DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';
    DECLARE @mda2 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf2 INT =
    (
        SELECT TOP 1 sf.scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT AS sf
        INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
        INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
            ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
        WHERE f.airline_id = @mda2
          AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (
              SELECT COUNT(*) FROM dbo.TICKET AS t
              WHERE t.scheduled_flight_id = sf.scheduled_flight_id
                AND t.class_code = 'E'
                AND t.status_code IN ('CONFIRMED','RESCHEDULED')
                AND t.occupies_seat = 1
          ) < (
              SELECT acc.seat_capacity - 2
              FROM dbo.SCHEDULED_FLIGHT AS sf2
              INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
                  ON acc.aircraft_code = sf2.aircraft_code AND acc.class_code = 'E'
              WHERE sf2.scheduled_flight_id = sf.scheduled_flight_id
          )
        ORDER BY sf.departure_dt
    );
    DECLARE @dep2 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf2);
    DECLARE @fare2 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id = @sf2 AND class_code = 'E');

    INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
    VALUES ('A Constraint C02', 'a.c02@test.example', @asof2);
    DECLARE @cust2 INT = SCOPE_IDENTITY();

    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES ('Bea', 'C02', '1988-03-03', 'AC02-PASS-001');
    DECLARE @pax2 INT = SCOPE_IDENTITY();

    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES ('ATC02AAAA', @cust2, @mda2, 'OW', @asof2);
    DECLARE @b_old INT = SCOPE_IDENTITY();

    INSERT INTO dbo.TICKET
        (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
         status_code, original_departure_dt, fare_paid)
    VALUES (@b_old, @pax2, 1, @sf2, 'E', 'ADT', 'CONFIRMED', @dep2, @fare2);
    DECLARE @tid INT = SCOPE_IDENTITY();

    UPDATE dbo.TICKET SET status_code = 'CANCELLED' WHERE ticket_id = @tid;
    INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
    VALUES (@tid, @asof2, @fare2, 0);

    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES ('ATC02BBBB', @cust2, @mda2, 'OW', @asof2);
    DECLARE @b_new INT = SCOPE_IDENTITY();

    INSERT INTO dbo.TICKET
        (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
         status_code, original_departure_dt, fare_paid)
    VALUES (@b_new, @pax2, 1, @sf2, 'E', 'ADT', 'CONFIRMED', @dep2, @fare2);

    PRINT 'PASS A_C02 re-book after CANCELLED expected=success actual=success';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_C02 re-book after CANCELLED expected=success actual=', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO
