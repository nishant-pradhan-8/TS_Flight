/*
================================================================================
  Member A — A_procedure.sql (demo)
  usp_CreateBooking: one success (family LAP+SEAT) + one reject (sold-out 50120).
  Each case: BEGIN TRAN ... ROLLBACK.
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

/*--------------------------------------------------------------------------
  A_P04 — family with LAP + SEAT infants (success)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda4 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf4 INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@mda4 AND sf.departure_dt >= '2026-12-10 00:00:00 +08:00'
          AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
            < (SELECT acc.seat_capacity-6 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
        ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P04','a.p04@test.example',@REQ);
    DECLARE @c4 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES
        ('Dad','Fam','1980-01-01','AP04-AD1X'),
        ('Mum','Fam','1982-01-01','AP04-AD2X'),
        ('Kid','Fam','2018-06-01','AP04-CH1X'),
        ('Lap','Fam','2026-01-01','AP04-IN1X'),
        ('Seat','Fam','2025-06-01','AP04-IN2X');
    DECLARE @ad1 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AP04-AD1X');
    DECLARE @ad2 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AP04-AD2X');
    DECLARE @ch INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AP04-CH1X');
    DECLARE @il INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AP04-IN1X');
    DECLARE @is INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AP04-IN2X');
    DECLARE @lines4 dbo.TicketLineType;
    INSERT INTO @lines4 VALUES
        (@ad1,1,@sf4,'E',NULL,NULL,NULL,0,0,0),
        (@ad2,1,@sf4,'E',NULL,NULL,NULL,0,0,0),
        (@ch,1,@sf4,'E',NULL,NULL,NULL,0,0,0),
        (@il,1,@sf4,'E','LAP',@ad1,NULL,0,0,0),
        (@is,1,@sf4,'E','SEAT',NULL,NULL,0,0,0);
    DECLARE @bid4 INT, @bref4 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c4, @mda4, 'OW', @lines4, 'CARD', 0, @REQ, @bid4 OUTPUT, @bref4 OUTPUT;
    IF @bid4 IS NOT NULL AND EXISTS(SELECT 1 FROM dbo.TICKET WHERE booking_id=@bid4 AND infant_seating='LAP' AND lap_adult_ticket_id IS NOT NULL)
        PRINT CONCAT('PASS A_P04 family LAP+SEAT expected=success actual=bid=', @bid4, ' ref=', @bref4);
    ELSE
        PRINT CONCAT('FAIL A_P04 family expected=success actual=bid=', @bid4, ' ref=', @bref4);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P04 family expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  A_N03 — sold-out flight rejected (50120)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ2 DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';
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
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N03','a.n03@test.example',@REQ2);
    DECLARE @cn3 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Sold','Out','1990-01-01','AN03-P1XX');
    DECLARE @pn3 INT = SCOPE_IDENTITY();
    DECLARE @ln3 dbo.TicketLineType; INSERT INTO @ln3 VALUES(@pn3,1,@sf_full,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn3 INT, @brn3 VARCHAR(10);
    DECLARE @err INT = 0;
    DECLARE @emsg NVARCHAR(4000) = N'';
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn3,@csk,'OW',@ln3,'CARD',0,@REQ2,@bn3 OUTPUT,@brn3 OUTPUT;
        PRINT 'FAIL A_N03 sold-out expected=50120 actual=success';
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
        SET @emsg = ERROR_MESSAGE();
        IF @err = 50120
            PRINT CONCAT('PASS A_N03 sold-out expected=50120 actual=', @err, ' ', @emsg);
        ELSE
            PRINT CONCAT('FAIL A_N03 expected=50120 actual=', @err, ' ', @emsg);
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_N03 setup ',ERROR_MESSAGE());
END CATCH;
GO
