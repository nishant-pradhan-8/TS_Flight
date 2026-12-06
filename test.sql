/*
================================================================================
  Member A — A_procedure.sql
  Positive and negative tests for dbo.usp_CreateBooking.
  Each test: BEGIN TRAN ... ROLLBACK; prints PASS|FAIL with expected error numbers.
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
DECLARE @pass INT = 0, @fail INT = 0;
/* A_N03 sold-out flight (CSK fill flight from SC-010..021) */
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
    IF @sf_full IS NULL THROW 50000, 'A_N03 setup: no sold-out flight', 1;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N03','a.n03@test.example',@REQ);
    DECLARE @cn3 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Sold','Out','1990-01-01','AN03-P1XX');
    DECLARE @pn3 INT = SCOPE_IDENTITY();
    DECLARE @ln3 dbo.TicketLineType; INSERT INTO @ln3 VALUES(@pn3,1,@sf_full,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn3 INT, @brn3 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn3,@csk,'OW',@ln3,'CARD',0,@REQ,@bn3 OUTPUT,@brn3 OUTPUT;
        PRINT 'FAIL A_N03 sold-out expected=50120 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50120 BEGIN PRINT 'PASS A_N03 sold-out expected=50120 actual=50120'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N03 expected=50120 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    DECLARE @bk3 INT = (SELECT COUNT(*) FROM dbo.BOOKING WHERE customer_id = @cn3);
    DECLARE @tk3 INT = (SELECT COUNT(*) FROM dbo.TICKET WHERE passenger_id = @pn3);
    PRINT CONCAT('CHECK A_N03 bookings=', @bk3, ' tickets=', @tk3);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N03 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;
