/*
================================================================================
  Member A — A_trigger.sql (demo)
  trg_TICKET_guard: one raw INSERT rejected (seat capacity 50151).
  BEGIN TRAN ... ROLLBACK.
================================================================================
*/
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET ARITHABORT ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

DECLARE @REQ DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';

/* A_T02 seat capacity exceeded */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @csk INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK');
    DECLARE @sf_full INT;
    SELECT TOP 1 @sf_full = x.scheduled_flight_id
    FROM (
        SELECT t.scheduled_flight_id, COUNT(*) AS cnt, acc.seat_capacity AS cap
        FROM dbo.TICKET t
        JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
        JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc
            ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = t.class_code
        JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        WHERE f.airline_id = @csk
          AND t.class_code = 'E'
          AND t.status_code IN ('CONFIRMED','RESCHEDULED')
          AND t.occupies_seat = 1
          AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
        GROUP BY t.scheduled_flight_id, acc.seat_capacity
        HAVING COUNT(*) >= acc.seat_capacity
    ) AS x
    ORDER BY x.scheduled_flight_id;
    IF @sf_full IS NULL
        THROW 50000, 'A_T02 setup: no sold-out CSK flight found', 1;
    DECLARE @dep2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf_full);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T02','a.t02@test.example',@REQ);
    DECLARE @c2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T','02','1990-01-01','AT02-P1XX');
    DECLARE @p2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT02BOOKX',@c2,@csk,'OW',@REQ);
    DECLARE @b2 INT = SCOPE_IDENTITY();
    DECLARE @err INT = 0;
    DECLARE @emsg NVARCHAR(4000) = N'';
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
        VALUES(@b2,@p2,1,@sf_full,'E','ADT','CONFIRMED',@dep2,100);
        PRINT 'FAIL A_T02 capacity expected=50151 actual=success';
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
        SET @emsg = ERROR_MESSAGE();
        IF @err = 50151
            PRINT CONCAT('PASS A_T02 seat capacity expected=50151 actual=', @err, ' ', @emsg);
        ELSE
            PRINT CONCAT('FAIL A_T02 expected=50151 actual=', @err, ' ', @emsg);
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_T02 setup ',ERROR_MESSAGE());
END CATCH;
GO
