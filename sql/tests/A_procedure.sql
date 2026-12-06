/*
================================================================================
  Member A — A_procedure.sql
  Positive and negative tests for dbo.usp_CreateBooking.
  Each test: BEGIN TRAN ... ROLLBACK; prints PASS|FAIL with expected error numbers.
================================================================================
*/
USE TSI_DB;
GO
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

/*======== helpers via repeated inline patterns =================================*/

/*--------------------------------------------------------------------------
  A_P01 — one-way adult
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf INT = (
        SELECT TOP 1 sf.scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
        WHERE f.airline_id = @mda AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id = sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
            < (SELECT acc.seat_capacity-5 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
        ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P01','a.p01@test.example',@REQ);
    DECLARE @c INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Pat','Adult','1990-01-01','AP01-P1XX');
    DECLARE @p INT = SCOPE_IDENTITY();
    DECLARE @lines dbo.TicketLineType;
    INSERT INTO @lines VALUES(@p,1,@sf,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bid INT, @bref VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c, @mda, 'OW', @lines, 'CARD', 0, @REQ, @bid OUTPUT, @bref OUTPUT;
    IF @bid IS NOT NULL AND @bref LIKE 'NB%'
    BEGIN PRINT 'PASS A_P01 one-way adult expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT CONCAT('FAIL A_P01 one-way adult expected=success actual=bid=',@bid,' ref=',@bref); SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P01 one-way adult expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P02 — round trip
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda2 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf_out INT, @sf_ret INT, @o CHAR(3), @d CHAR(3);
    SELECT TOP 1 @sf_out = sf.scheduled_flight_id, @o = f.origin_airport_code, @d = f.destination_airport_code
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda2 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @sf_ret = sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code='E'
    JOIN dbo.SCHEDULED_FLIGHT sfo ON sfo.scheduled_flight_id = @sf_out
    WHERE f.airline_id=@mda2 AND f.origin_airport_code=@d AND f.destination_airport_code=@o
      AND sf.departure_dt >= DATEADD(HOUR, 2, sfo.arrival_dt)
    ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P02','a.p02@test.example',@REQ);
    DECLARE @c2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Ray','Trip','1985-06-06','AP02-P1XX');
    DECLARE @p2 INT = SCOPE_IDENTITY();
    DECLARE @lines2 dbo.TicketLineType;
    INSERT INTO @lines2 VALUES(@p2,1,@sf_out,'E',NULL,NULL,NULL,0,0,0),(@p2,2,@sf_ret,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bid2 INT, @bref2 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c2, @mda2, 'RT', @lines2, 'CARD', 0, @REQ, @bid2 OUTPUT, @bref2 OUTPUT;
    IF @bid2 IS NOT NULL BEGIN PRINT 'PASS A_P02 round trip expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P02 round trip'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P02 round trip expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P03 — 3-segment multi-city
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda3 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @s1 INT, @s2 INT, @s3 INT, @a1 CHAR(3), @a2 CHAR(3), @a3 CHAR(3), @a4 CHAR(3);
    SELECT TOP 1 @s1 = sf.scheduled_flight_id, @a1 = f.origin_airport_code, @a2 = f.destination_airport_code
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='B'
    WHERE f.airline_id=@mda3 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt;
    SELECT TOP 1 @s2 = sf.scheduled_flight_id, @a3 = f.destination_airport_code
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='B'
    JOIN dbo.SCHEDULED_FLIGHT prev ON prev.scheduled_flight_id=@s1
    WHERE f.airline_id=@mda3 AND f.origin_airport_code=@a2
      AND sf.departure_dt >= DATEADD(HOUR,2,prev.arrival_dt) ORDER BY sf.departure_dt;
    SELECT TOP 1 @s3 = sf.scheduled_flight_id, @a4 = f.destination_airport_code
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='B'
    JOIN dbo.SCHEDULED_FLIGHT prev ON prev.scheduled_flight_id=@s2
    WHERE f.airline_id=@mda3 AND f.origin_airport_code=@a3
      AND sf.departure_dt >= DATEADD(HOUR,2,prev.arrival_dt) ORDER BY sf.departure_dt;
    IF @s1 IS NULL OR @s2 IS NULL OR @s3 IS NULL
        THROW 50000, 'setup: could not find 3-segment MDA chain', 1;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P03','a.p03@test.example',@REQ);
    DECLARE @c3 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Mia','City','1992-02-02','AP03-P1XX');
    DECLARE @p3 INT = SCOPE_IDENTITY();
    DECLARE @lines3 dbo.TicketLineType;
    INSERT INTO @lines3 VALUES
        (@p3,1,@s1,'B',NULL,NULL,NULL,0,0,0),
        (@p3,2,@s2,'B',NULL,NULL,NULL,0,0,0),
        (@p3,3,@s3,'B',NULL,NULL,NULL,0,0,0);
    DECLARE @bid3 INT, @bref3 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c3, @mda3, 'MC', @lines3, 'CASH', 0, @REQ, @bid3 OUTPUT, @bref3 OUTPUT;
    IF @bid3 IS NOT NULL BEGIN PRINT 'PASS A_P03 3-segment multi-city expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P03'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P03 3-segment multi-city expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P04 — family with LAP + SEAT infants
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
    BEGIN PRINT 'PASS A_P04 family LAP+SEAT expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P04 family'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P04 family expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P05 — 8yo mandatory UM
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda5 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf5 INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@mda5 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
            < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
        ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P05','a.p05@test.example',@REQ);
    DECLARE @c5 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number)
    VALUES('Uma','Eight','2018-06-01','AP05-P1XX'); /* age 8 on Dec 2026 */
    DECLARE @p5 INT = SCOPE_IDENTITY();
    DECLARE @lines5 dbo.TicketLineType;
    INSERT INTO @lines5 VALUES(@p5,1,@sf5,'E',NULL,NULL,NULL,0,1,0);
    DECLARE @bid5 INT, @bref5 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c5, @mda5, 'OW', @lines5, 'CARD', 0, @REQ, @bid5 OUTPUT, @bref5 OUTPUT;
    IF EXISTS(SELECT 1 FROM dbo.TICKET WHERE booking_id=@bid5 AND um_service_booked=1 AND um_fee_charged > 0)
    BEGIN PRINT 'PASS A_P05 8yo mandatory UM expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P05'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P05 8yo UM expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P06 — 15yo optional UM
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @pne6 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'PNE');
    DECLARE @sf6 INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@pne6 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
        ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P06','a.p06@test.example',@REQ);
    DECLARE @c6 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number)
    VALUES('Tim','Fifteen','2011-06-01','AP06-P1XX');
    DECLARE @p6 INT = SCOPE_IDENTITY();
    DECLARE @lines6 dbo.TicketLineType;
    INSERT INTO @lines6 VALUES(@p6,1,@sf6,'E',NULL,NULL,NULL,0,1,0);
    DECLARE @bid6 INT, @bref6 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c6, @pne6, 'OW', @lines6, 'CARD', 0, @REQ, @bid6 OUTPUT, @bref6 OUTPUT;
    IF @bid6 IS NOT NULL BEGIN PRINT 'PASS A_P06 15yo optional UM expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P06'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P06 15yo UM expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P07 — wheelchair
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda7 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf7 INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@mda7 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
            < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
        ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P07','a.p07@test.example',@REQ);
    DECLARE @c7 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Wes','Chair','1975-01-01','AP07-P1XX');
    DECLARE @p7 INT = SCOPE_IDENTITY();
    DECLARE @lines7 dbo.TicketLineType;
    INSERT INTO @lines7 VALUES(@p7,1,@sf7,'E',NULL,NULL,NULL,1,0,0);
    DECLARE @bid7 INT, @bref7 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c7, @mda7, 'OW', @lines7, 'CARD', 0, @REQ, @bid7 OUTPUT, @bref7 OUTPUT;
    IF EXISTS(SELECT 1 FROM dbo.TICKET WHERE booking_id=@bid7 AND wheelchair_requested=1)
    BEGIN PRINT 'PASS A_P07 wheelchair expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P07'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P07 wheelchair expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P08 — meal
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda8 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf8 INT, @fid8 INT, @meal8 INT;
    SELECT TOP 1 @sf8 = sf.scheduled_flight_id, @fid8 = f.flight_id
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda8 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
      AND EXISTS (SELECT 1 FROM dbo.FLIGHT_MEAL fm JOIN dbo.MEAL m ON m.meal_id=fm.meal_id WHERE fm.flight_id=f.flight_id AND m.is_child_meal=0)
      AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
        < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @meal8 = fm.meal_id FROM dbo.FLIGHT_MEAL fm JOIN dbo.MEAL m ON m.meal_id=fm.meal_id
    WHERE fm.flight_id=@fid8 AND m.is_child_meal=0 ORDER BY fm.meal_id;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P08','a.p08@test.example',@REQ);
    DECLARE @c8 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Mel','Meal','1991-01-01','AP08-P1XX');
    DECLARE @p8 INT = SCOPE_IDENTITY();
    DECLARE @lines8 dbo.TicketLineType;
    INSERT INTO @lines8 VALUES(@p8,1,@sf8,'E',NULL,NULL,@meal8,0,0,0);
    DECLARE @bid8 INT, @bref8 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c8, @mda8, 'OW', @lines8, 'CARD', 0, @REQ, @bid8 OUTPUT, @bref8 OUTPUT;
    IF EXISTS(SELECT 1 FROM dbo.TICKET WHERE booking_id=@bid8 AND meal_id=@meal8)
    BEGIN PRINT 'PASS A_P08 meal expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P08'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P08 meal expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P09 — extra baggage
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda9 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf9 INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@mda9 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
            < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
        ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P09','a.p09@test.example',@REQ);
    DECLARE @c9 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Bag','Gage','1993-01-01','AP09-P1XX');
    DECLARE @p9 INT = SCOPE_IDENTITY();
    DECLARE @lines9 dbo.TicketLineType;
    INSERT INTO @lines9 VALUES(@p9,1,@sf9,'E',NULL,NULL,NULL,0,0,5.0);
    DECLARE @bid9 INT, @bref9 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c9, @mda9, 'OW', @lines9, 'CARD', 0, @REQ, @bid9 OUTPUT, @bref9 OUTPUT;
    DECLARE @bag_chg DECIMAL(8,2) = (SELECT extra_baggage_charge FROM dbo.TICKET WHERE booking_id=@bid9);
    IF EXISTS(SELECT 1 FROM dbo.TICKET WHERE booking_id=@bid9 AND extra_baggage_kg=5.0 AND extra_baggage_charge=60.00) /* 5*12 */
    BEGIN PRINT 'PASS A_P09 extra baggage expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT CONCAT('FAIL A_P09 actual_charge=', @bag_chg); SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P09 baggage expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P10 — booking exactly at airline cap (MDA=10)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda10 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf10 INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@mda10 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
            < (SELECT acc.seat_capacity-12 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
        ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P10','a.p10@test.example',@REQ);
    DECLARE @c10 INT = SCOPE_IDENTITY();
    DECLARE @n INT = 1;
    DECLARE @lines10 dbo.TicketLineType;
    WHILE @n <= 10
    BEGIN
        INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number)
        VALUES('Cap', CONCAT('P',@n), '1990-01-01', CONCAT('AP10-PXXX', RIGHT('0'+CAST(@n AS VARCHAR(2)),2)));
        INSERT INTO @lines10(passenger_id,segment_no,scheduled_flight_id,class_code,infant_seating,lap_adult_passenger_id,meal_id,wheelchair_requested,um_service_booked,extra_baggage_kg)
        VALUES(SCOPE_IDENTITY(),1,@sf10,'E',NULL,NULL,NULL,0,0,0);
        SET @n += 1;
    END
    DECLARE @bid10 INT, @bref10 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c10, @mda10, 'OW', @lines10, 'CARD', 0, @REQ, @bid10 OUTPUT, @bref10 OUTPUT;
    IF (SELECT COUNT(DISTINCT passenger_id) FROM dbo.TICKET WHERE booking_id=@bid10) = 10
    BEGIN PRINT 'PASS A_P10 exactly at cap expected=success actual=success'; SET @pass+=1; END
    ELSE BEGIN PRINT 'FAIL A_P10'; SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P10 cap expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*--------------------------------------------------------------------------
  A_P11 — credit pays part of booking; earliest-expiry-first proven
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda11 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf11 INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@mda11 AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
          AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
            < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
        ORDER BY sf.departure_dt);
    DECLARE @dep11 DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf11);
    DECLARE @fare11 DECIMAL(10,2) = (SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf11 AND class_code='E');

    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A P11','a.p11@test.example',@REQ);
    DECLARE @c11 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id, opened_date) VALUES(@c11, '2025-01-01');
    DECLARE @ca11 INT = SCOPE_IDENTITY();

    /* Seed two cancellations/credits: earlier expiry first (issue 2025-12-01 expires 2026-12-01;
       later issue 2026-06-01 expires 2027-06-01). Both valid on @REQ date. */
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Seed','Cred','1990-01-01','AP11-SEED');
    DECLARE @pseed INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AP11SEED1',@c11,@mda11,'OW',@REQ);
    DECLARE @bseed1 INT = SCOPE_IDENTITY();
    /* fare_paid must equal credit_issued so B's trg_CANCELLATION_validate accepts the seed */
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@bseed1,@pseed,1,@sf11,'E','ADT','CANCELLED',@dep11,50.00);
    DECLARE @tseed1 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount) VALUES(@tseed1,'2025-12-01 12:00:00 +08:00',50.00,0);
    DECLARE @can1 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date) VALUES(@ca11,@can1,50.00,'2025-12-01');
    DECLARE @ce_early INT = SCOPE_IDENTITY();

    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Seed2','Cred','1990-01-01','AP11-SEED2');
    DECLARE @pseed2 INT = SCOPE_IDENTITY();
    /* need another flight to avoid unique active — already cancelled so OK same flight */
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AP11SEED2',@c11,@mda11,'OW',@REQ);
    DECLARE @bseed2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@bseed2,@pseed2,1,@sf11,'E','ADT','CANCELLED',@dep11,80.00);
    DECLARE @tseed2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount) VALUES(@tseed2,'2026-06-01 12:00:00 +08:00',80.00,0);
    DECLARE @can2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date) VALUES(@ca11,@can2,80.00,'2026-06-01');
    DECLARE @ce_late INT = SCOPE_IDENTITY();

    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Pay','WithCred','1990-01-01','AP11-P1XX');
    DECLARE @p11 INT = SCOPE_IDENTITY();
    DECLARE @lines11 dbo.TicketLineType;
    INSERT INTO @lines11 VALUES(@p11,1,@sf11,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bid11 INT, @bref11 VARCHAR(10);
    EXEC dbo.usp_CreateBooking @c11, @mda11, 'OW', @lines11, 'CARD', 1, @REQ, @bid11 OUTPUT, @bref11 OUTPUT;

    DECLARE @used_early DECIMAL(10,2) = (SELECT ISNULL(SUM(amount_applied),0) FROM dbo.CREDIT_USAGE WHERE credit_entry_id=@ce_early);
    DECLARE @used_late DECIMAL(10,2) = (SELECT ISNULL(SUM(amount_applied),0) FROM dbo.CREDIT_USAGE WHERE credit_entry_id=@ce_late);
    /* Fare is typically > 50, so early should be fully used (50) before late */
    IF @used_early = 50.00 AND @used_late > 0
    BEGIN PRINT CONCAT('PASS A_P11 credit FIFO expected=early50_then_late actual=early',@used_early,'_late',@used_late); SET @pass+=1; END
    ELSE BEGIN PRINT CONCAT('FAIL A_P11 credit FIFO expected=early50_then_late actual=early',@used_early,'_late',@used_late); SET @fail+=1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL A_P11 credit expected=success actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1;
END CATCH;

/*==================== NEGATIVE TESTS ========================================*/

/* A_N01 airline mismatch */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n1 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @csk_sf INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK') AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N01','a.n01@test.example',@REQ);
    DECLARE @cn1 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('N','01','1990-01-01','AN01-P1XX');
    DECLARE @pn1 INT = SCOPE_IDENTITY();
    DECLARE @ln1 dbo.TicketLineType; INSERT INTO @ln1 VALUES(@pn1,1,@csk_sf,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn1 INT, @brn1 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn1,@mda_n1,'OW',@ln1,'CARD',0,@REQ,@bn1 OUTPUT,@brn1 OUTPUT;
        PRINT 'FAIL A_N01 airline mismatch expected=50106 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50106 BEGIN PRINT 'PASS A_N01 airline mismatch expected=50106 actual=50106'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N01 expected=50106 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N01 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N02 cap + 1 (MDA 11 pax) */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n2 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n2 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n2 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1) < (SELECT acc.seat_capacity-15 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id) ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N02','a.n02@test.example',@REQ);
    DECLARE @cn2 INT = SCOPE_IDENTITY();
    DECLARE @ln2 dbo.TicketLineType;
    DECLARE @i2 INT = 1;
    WHILE @i2 <= 11
    BEGIN
        INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('N2',CAST(@i2 AS VARCHAR(4)),'1990-01-01',CONCAT('AN02-PXXX',@i2));
        INSERT INTO @ln2 VALUES(SCOPE_IDENTITY(),1,@sf_n2,'E',NULL,NULL,NULL,0,0,0);
        SET @i2 += 1;
    END
    DECLARE @bn2 INT, @brn2 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn2,@mda_n2,'OW',@ln2,'CARD',0,@REQ,@bn2 OUTPUT,@brn2 OUTPUT;
        PRINT 'FAIL A_N02 cap+1 expected=50111 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50111 BEGIN PRINT 'PASS A_N02 cap+1 expected=50111 actual=50111'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N02 expected=50111 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N02 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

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
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N03 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N04 8yo alone without UM */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n4 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n4 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n4 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N04','a.n04@test.example',@REQ);
    DECLARE @cn4 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Kid','NoUM','2018-06-01','AN04-P1XX');
    DECLARE @pn4 INT = SCOPE_IDENTITY();
    DECLARE @ln4 dbo.TicketLineType; INSERT INTO @ln4 VALUES(@pn4,1,@sf_n4,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn4 INT, @brn4 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn4,@mda_n4,'OW',@ln4,'CARD',0,@REQ,@bn4 OUTPUT,@brn4 OUTPUT;
        PRINT 'FAIL A_N04 8yo no UM expected=50116 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50116 BEGIN PRINT 'PASS A_N04 8yo alone without UM expected=50116 actual=50116'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N04 expected=50116 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N04 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N05 8yo alone on airline without UM (EQW) */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @eqw INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='EQW');
    DECLARE @sf_n5 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@eqw AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N05','a.n05@test.example',@REQ);
    DECLARE @cn5 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Kid','EQW','2018-06-01','AN05-P1XX');
    DECLARE @pn5 INT = SCOPE_IDENTITY();
    DECLARE @ln5 dbo.TicketLineType; INSERT INTO @ln5 VALUES(@pn5,1,@sf_n5,'E',NULL,NULL,NULL,0,1,0);
    DECLARE @bn5 INT, @brn5 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn5,@eqw,'OW',@ln5,'CARD',0,@REQ,@bn5 OUTPUT,@brn5 OUTPUT;
        PRINT 'FAIL A_N05 8yo EQW UM expected=50116 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50116 BEGIN PRINT 'PASS A_N05 8yo on airline without UM expected=50116 actual=50116'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N05 expected=50116 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N05 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N06 5yo alone */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n6 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n6 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n6 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N06','a.n06@test.example',@REQ);
    DECLARE @cn6 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Tiny','Five','2021-06-01','AN06-P1XX');
    DECLARE @pn6 INT = SCOPE_IDENTITY();
    DECLARE @ln6 dbo.TicketLineType; INSERT INTO @ln6 VALUES(@pn6,1,@sf_n6,'E',NULL,NULL,NULL,0,1,0);
    DECLARE @bn6 INT, @brn6 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn6,@mda_n6,'OW',@ln6,'CARD',0,@REQ,@bn6 OUTPUT,@brn6 OUTPUT;
        PRINT 'FAIL A_N06 5yo alone expected=50116 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50116 BEGIN PRINT 'PASS A_N06 5yo alone expected=50116 actual=50116'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N06 expected=50116 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N06 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N07 lap infant without adult */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n7 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n7 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n7 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N07','a.n07@test.example',@REQ);
    DECLARE @cn7 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Inf','Alone','2026-01-01','AN07-P1XX');
    DECLARE @pn7 INT = SCOPE_IDENTITY();
    DECLARE @ln7 dbo.TicketLineType; INSERT INTO @ln7 VALUES(@pn7,1,@sf_n7,'E','LAP',NULL,NULL,0,0,0);
    DECLARE @bn7 INT, @brn7 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn7,@mda_n7,'OW',@ln7,'CARD',0,@REQ,@bn7 OUTPUT,@brn7 OUTPUT;
        PRINT 'FAIL A_N07 lap without adult expected=50114 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() IN (50114,50116) BEGIN PRINT CONCAT('PASS A_N07 lap without adult expected=50114 actual=',ERROR_NUMBER()); SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N07 expected=50114 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N07 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N08 two lap infants on one adult */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n8 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n8 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n8 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1) < (SELECT acc.seat_capacity-5 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id) ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N08','a.n08@test.example',@REQ);
    DECLARE @cn8 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES
        ('Ad','N8','1980-01-01','AN08-ADXX'),('I1','N8','2026-01-01','AN08-I1XX'),('I2','N8','2026-02-01','AN08-I2XX');
    DECLARE @ad8 INT=(SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AN08-ADXX');
    DECLARE @i81 INT=(SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AN08-I1XX');
    DECLARE @i82 INT=(SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AN08-I2XX');
    DECLARE @ln8 dbo.TicketLineType;
    INSERT INTO @ln8 VALUES(@ad8,1,@sf_n8,'E',NULL,NULL,NULL,0,0,0),(@i81,1,@sf_n8,'E','LAP',@ad8,NULL,0,0,0),(@i82,1,@sf_n8,'E','LAP',@ad8,NULL,0,0,0);
    DECLARE @bn8 INT, @brn8 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn8,@mda_n8,'OW',@ln8,'CARD',0,@REQ,@bn8 OUTPUT,@brn8 OUTPUT;
        PRINT 'FAIL A_N08 two laps expected=50115 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50115 BEGIN PRINT 'PASS A_N08 two lap infants expected=50115 actual=50115'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N08 expected=50115 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N08 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N09 wheelchair on airline without it (CSK) */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @csk9 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK');
    DECLARE @sf_n9 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@csk9 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1) < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id) ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N09','a.n09@test.example',@REQ);
    DECLARE @cn9 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('WC','CSK','1990-01-01','AN09-P1XX');
    DECLARE @pn9 INT = SCOPE_IDENTITY();
    DECLARE @ln9 dbo.TicketLineType; INSERT INTO @ln9 VALUES(@pn9,1,@sf_n9,'E',NULL,NULL,NULL,1,0,0);
    DECLARE @bn9 INT, @brn9 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn9,@csk9,'OW',@ln9,'CARD',0,@REQ,@bn9 OUTPUT,@brn9 OUTPUT;
        PRINT 'FAIL A_N09 wheelchair CSK expected=50117 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50117 BEGIN PRINT 'PASS A_N09 wheelchair not offered expected=50117 actual=50117'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N09 expected=50117 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N09 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N10 meal not offered */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n10 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n10 INT, @fid_n10 INT;
    SELECT TOP 1 @sf_n10=sf.scheduled_flight_id, @fid_n10=f.flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n10 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt;
    DECLARE @bad_meal INT = (SELECT TOP 1 m.meal_id FROM dbo.MEAL m WHERE NOT EXISTS (SELECT 1 FROM dbo.FLIGHT_MEAL fm WHERE fm.flight_id=@fid_n10 AND fm.meal_id=m.meal_id) ORDER BY m.meal_id);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N10','a.n10@test.example',@REQ);
    DECLARE @cn10 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Meal','Bad','1990-01-01','AN10-P1XX');
    DECLARE @pn10 INT = SCOPE_IDENTITY();
    DECLARE @ln10 dbo.TicketLineType; INSERT INTO @ln10 VALUES(@pn10,1,@sf_n10,'E',NULL,NULL,@bad_meal,0,0,0);
    DECLARE @bn10 INT, @brn10 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn10,@mda_n10,'OW',@ln10,'CARD',0,@REQ,@bn10 OUTPUT,@brn10 OUTPUT;
        PRINT 'FAIL A_N10 meal not offered expected=50118 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50118 BEGIN PRINT 'PASS A_N10 meal not offered expected=50118 actual=50118'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N10 expected=50118 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N10 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N11 child meal for 12-year-old */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n11 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n11 INT, @fid_n11 INT, @child_meal INT;
    SELECT TOP 1 @sf_n11=sf.scheduled_flight_id, @fid_n11=f.flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n11 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND EXISTS(SELECT 1 FROM dbo.FLIGHT_MEAL fm JOIN dbo.MEAL m ON m.meal_id=fm.meal_id WHERE fm.flight_id=f.flight_id AND m.is_child_meal=1) ORDER BY sf.departure_dt;
    SELECT TOP 1 @child_meal=fm.meal_id FROM dbo.FLIGHT_MEAL fm JOIN dbo.MEAL m ON m.meal_id=fm.meal_id WHERE fm.flight_id=@fid_n11 AND m.is_child_meal=1;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N11','a.n11@test.example',@REQ);
    DECLARE @cn11 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Twelve','Meal','2014-06-01','AN11-P1XX'); /* age 12 on Dec 2026 */
    DECLARE @pn11 INT = SCOPE_IDENTITY();
    /* 12yo alone needs UM on MDA */
    DECLARE @ln11 dbo.TicketLineType; INSERT INTO @ln11 VALUES(@pn11,1,@sf_n11,'E',NULL,NULL,@child_meal,0,1,0);
    DECLARE @bn11 INT, @brn11 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn11,@mda_n11,'OW',@ln11,'CARD',0,@REQ,@bn11 OUTPUT,@brn11 OUTPUT;
        PRINT 'FAIL A_N11 child meal age12 expected=50118 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50118 BEGIN PRINT 'PASS A_N11 child meal for 12yo expected=50118 actual=50118'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N11 expected=50118 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N11 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N12 meal for infant */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n12 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n12 INT, @fid_n12 INT, @meal12 INT;
    SELECT TOP 1 @sf_n12=sf.scheduled_flight_id, @fid_n12=f.flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n12 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt;
    SELECT TOP 1 @meal12=fm.meal_id FROM dbo.FLIGHT_MEAL fm JOIN dbo.MEAL m ON m.meal_id=fm.meal_id WHERE fm.flight_id=@fid_n12 AND m.is_child_meal=0;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N12','a.n12@test.example',@REQ);
    DECLARE @cn12 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES
        ('Ad','N12','1980-01-01','AN12-ADXX'),('Inf','N12','2026-01-01','AN12-INXX');
    DECLARE @ad12 INT=(SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AN12-ADXX');
    DECLARE @in12 INT=(SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AN12-INXX');
    DECLARE @ln12 dbo.TicketLineType;
    INSERT INTO @ln12 VALUES(@ad12,1,@sf_n12,'E',NULL,NULL,NULL,0,0,0),(@in12,1,@sf_n12,'E','SEAT',NULL,@meal12,0,0,0);
    DECLARE @bn12 INT, @brn12 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn12,@mda_n12,'OW',@ln12,'CARD',0,@REQ,@bn12 OUTPUT,@brn12 OUTPUT;
        PRINT 'FAIL A_N12 meal for infant expected=50118 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50118 BEGIN PRINT 'PASS A_N12 meal for infant expected=50118 actual=50118'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N12 expected=50118 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N12 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N13 round trip not reversing */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n13 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_a INT, @sf_b INT;
    SELECT TOP 1 @sf_a = sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n13 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt;
    SELECT TOP 1 @sf_b = sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.FLIGHT fa ON fa.flight_id=(SELECT flight_id FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf_a) JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' JOIN dbo.SCHEDULED_FLIGHT sfa ON sfa.scheduled_flight_id=@sf_a WHERE f.airline_id=@mda_n13 AND NOT (f.origin_airport_code=fa.destination_airport_code AND f.destination_airport_code=fa.origin_airport_code) AND sf.departure_dt >= DATEADD(HOUR,2,sfa.arrival_dt) ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N13','a.n13@test.example',@REQ);
    DECLARE @cn13 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('RT','Bad','1990-01-01','AN13-P1XX');
    DECLARE @pn13 INT = SCOPE_IDENTITY();
    DECLARE @ln13 dbo.TicketLineType; INSERT INTO @ln13 VALUES(@pn13,1,@sf_a,'E',NULL,NULL,NULL,0,0,0),(@pn13,2,@sf_b,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn13 INT, @brn13 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn13,@mda_n13,'RT',@ln13,'CARD',0,@REQ,@bn13 OUTPUT,@brn13 OUTPUT;
        PRINT 'FAIL A_N13 RT not reverse expected=50108 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50108 BEGIN PRINT 'PASS A_N13 RT not reversing expected=50108 actual=50108'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N13 expected=50108 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N13 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N14 multi-city out of order (broken chain) */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n14 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_x INT, @sf_y INT;
    SELECT TOP 1 @sf_x = sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n14 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt;
    SELECT TOP 1 @sf_y = sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.FLIGHT fx ON fx.flight_id=(SELECT flight_id FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf_x) JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' JOIN dbo.SCHEDULED_FLIGHT sfx ON sfx.scheduled_flight_id=@sf_x WHERE f.airline_id=@mda_n14 AND f.origin_airport_code <> fx.destination_airport_code AND sf.departure_dt >= DATEADD(HOUR,2,sfx.arrival_dt) ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N14','a.n14@test.example',@REQ);
    DECLARE @cn14 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('MC','Bad','1990-01-01','AN14-P1XX');
    DECLARE @pn14 INT = SCOPE_IDENTITY();
    DECLARE @ln14 dbo.TicketLineType; INSERT INTO @ln14 VALUES(@pn14,1,@sf_x,'E',NULL,NULL,NULL,0,0,0),(@pn14,2,@sf_y,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn14 INT, @brn14 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn14,@mda_n14,'MC',@ln14,'CARD',0,@REQ,@bn14 OUTPUT,@brn14 OUTPUT;
        PRINT 'FAIL A_N14 MC out of order expected=50108 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50108 BEGIN PRINT 'PASS A_N14 MC out of order expected=50108 actual=50108'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N14 expected=50108 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N14 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N15 flight in the past */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n15 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_past INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n15 AND sf.departure_dt < @REQ ORDER BY sf.departure_dt DESC);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N15','a.n15@test.example',@REQ);
    DECLARE @cn15 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Past','Fly','1990-01-01','AN15-P1XX');
    DECLARE @pn15 INT = SCOPE_IDENTITY();
    DECLARE @ln15 dbo.TicketLineType; INSERT INTO @ln15 VALUES(@pn15,1,@sf_past,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn15 INT, @brn15 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn15,@mda_n15,'OW',@ln15,'CARD',0,@REQ,@bn15 OUTPUT,@brn15 OUTPUT;
        PRINT 'FAIL A_N15 past flight expected=50107 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50107 BEGIN PRINT 'PASS A_N15 flight in the past expected=50107 actual=50107'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N15 expected=50107 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N15 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N16 gap-rule overlap with other booking (cross-airline active tickets) */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n16 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @pne_n16 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='PNE');
    DECLARE @sf_g1 INT, @sf_g2 INT, @air_g1 INT, @air_g2 INT;
    SELECT TOP 1
        @sf_g1 = a.scheduled_flight_id,
        @sf_g2 = b.scheduled_flight_id,
        @air_g1 = fa.airline_id,
        @air_g2 = fb.airline_id
    FROM dbo.SCHEDULED_FLIGHT AS a
    JOIN dbo.FLIGHT AS fa ON fa.flight_id = a.flight_id
    JOIN dbo.SCHEDULED_FLIGHT AS b ON b.scheduled_flight_id <> a.scheduled_flight_id
    JOIN dbo.FLIGHT AS fb ON fb.flight_id = b.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE AS f1 ON f1.scheduled_flight_id = a.scheduled_flight_id AND f1.class_code = 'E'
    JOIN dbo.SCHEDULED_FLIGHT_FARE AS f2 ON f2.scheduled_flight_id = b.scheduled_flight_id AND f2.class_code = 'E'
    WHERE a.departure_dt >= '2026-12-01 00:00:00 +08:00'
      AND b.departure_dt >= '2026-12-01 00:00:00 +08:00'
      AND b.departure_dt >= a.departure_dt
      AND b.departure_dt < DATEADD(HOUR, 2, a.arrival_dt)
      AND fa.airline_id <> fb.airline_id
      AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=a.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
          < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=a.scheduled_flight_id)
      AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=b.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
          < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=b.scheduled_flight_id)
    ORDER BY a.departure_dt;
    IF @sf_g1 IS NULL OR @sf_g2 IS NULL THROW 50000, 'A_N16 setup: no overlapping flight pair', 1;
    DECLARE @dep_g1 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf_g1);
    DECLARE @fare_g1 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf_g1 AND class_code='E');
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N16','a.n16@test.example',@REQ);
    DECLARE @cn16 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Gap','Rule','1990-01-01','AN16-P1XX');
    DECLARE @pn16 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AN16SEEDX',@cn16,@air_g1,'OW',@REQ);
    DECLARE @bseed16 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@bseed16,@pn16,1,@sf_g1,'E','ADT','CONFIRMED',@dep_g1,@fare_g1);
    DECLARE @ln16 dbo.TicketLineType; INSERT INTO @ln16 VALUES(@pn16,1,@sf_g2,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn16 INT, @brn16 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn16,@air_g2,'OW',@ln16,'CARD',0,@REQ,@bn16 OUTPUT,@brn16 OUTPUT;
        PRINT 'FAIL A_N16 gap rule expected=50121 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() IN (50121,50122) BEGIN PRINT CONCAT('PASS A_N16 gap-rule overlap expected=50121 actual=',ERROR_NUMBER()); SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N16 expected=50121 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N16 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N17 expired or other-customer credit */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n17 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n17 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n17 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    DECLARE @dep17 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf_n17);
    DECLARE @fare17 DECIMAL(10,2)=(SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf_n17 AND class_code='E');
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N17a','a.n17a@test.example',@REQ);
    DECLARE @c_other INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@c_other,'2024-01-01');
    DECLARE @ca_other INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Oth','Cred','1990-01-01','AN17-SEED');
    DECLARE @pseed17 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AN17SEEDX',@c_other,@mda_n17,'OW',@REQ);
    DECLARE @bseed17 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@bseed17,@pseed17,1,@sf_n17,'E','ADT','CANCELLED',@dep17,100.00);
    DECLARE @tseed17 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
    VALUES(@tseed17,'2024-01-01 12:00:00 +08:00',100.00,0);
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date)
    VALUES(@ca_other,SCOPE_IDENTITY(),100.00,'2024-01-01'); /* expired before @REQ */

    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N17','a.n17@test.example',@REQ);
    DECLARE @cn17 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@cn17,'2026-01-01');
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('No','Credit','1990-01-01','AN17-P1XX');
    DECLARE @pn17 INT = SCOPE_IDENTITY();
    DECLARE @ln17 dbo.TicketLineType; INSERT INTO @ln17 VALUES(@pn17,1,@sf_n17,'E',NULL,NULL,NULL,0,0,0);
    DECLARE @bn17 INT, @brn17 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn17,@mda_n17,'OW',@ln17,'CARD',1,@REQ,@bn17 OUTPUT,@brn17 OUTPUT;
        PRINT 'FAIL A_N17 expired/other credit expected=50123 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() IN (50123,50124) BEGIN PRINT CONCAT('PASS A_N17 expired/other credit expected=50123 actual=',ERROR_NUMBER()); SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N17 expected=50123 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N17 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_N18 UM on an adult */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda_n18 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf_n18 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda_n18 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A N18','a.n18@test.example',@REQ);
    DECLARE @cn18 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Adult','UM','1990-01-01','AN18-P1XX');
    DECLARE @pn18 INT = SCOPE_IDENTITY();
    DECLARE @ln18 dbo.TicketLineType; INSERT INTO @ln18 VALUES(@pn18,1,@sf_n18,'E',NULL,NULL,NULL,0,1,0);
    DECLARE @bn18 INT, @brn18 VARCHAR(10);
    BEGIN TRY
        EXEC dbo.usp_CreateBooking @cn18,@mda_n18,'OW',@ln18,'CARD',0,@REQ,@bn18 OUTPUT,@brn18 OUTPUT;
        PRINT 'FAIL A_N18 UM on adult expected=50116 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50116 BEGIN PRINT 'PASS A_N18 UM on adult expected=50116 actual=50116'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_N18 expected=50116 actual=',ERROR_NUMBER()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_N18 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

PRINT CONCAT('--- A_procedure summary pass=',@pass,' fail=',@fail,' ---');
GO

