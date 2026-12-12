/*
================================================================================
  Member C — C_procedure.sql (demo)
  usp_RescheduleTicket: one success (same route) + one reject (beyond 1y 50310).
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

/*--------------------------------------------------------------------------
  C_P01 — same route +7 days → RESCHEDULED
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @nfare DECIMAL(10,2);
    SELECT TOP 1 @old = sf.scheduled_flight_id, @odep = sf.departure_dt, @ofare = fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf
    JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = @mda AND f.origin_airport_code = 'SIN' AND f.destination_airport_code = 'BKK'
      AND sf.departure_dt >= '2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new = sf.scheduled_flight_id, @nfare = fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf
    JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = @mda AND f.origin_airport_code = 'SIN' AND f.destination_airport_code = 'BKK'
      AND sf.departure_dt >= DATEADD(DAY, 7, @odep)
      AND sf.scheduled_flight_id <> @old
      AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id = sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
        < (SELECT acc.seat_capacity FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
    ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P01','c.p01@test.example',@REQ);
    DECLARE @c INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Pat','One','1990-01-01','CP01AAAAA1');
    DECLARE @p INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP01AAAAAA',@c,@mda,'OW',@REQ);
    DECLARE @b INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT = SCOPE_IDENTITY();
    DECLARE @req_rs DATETIMEOFFSET(0) = DATEADD(HOUR, -30, @odep);
    CREATE TABLE #r1(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT,
        reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    INSERT INTO #r1 EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_rs;
    DECLARE @out VARCHAR(32), @nsf INT, @st VARCHAR(12);
    SELECT @out = outcome, @nsf = new_scheduled_flight_id FROM #r1;
    SET @st = (SELECT status_code FROM dbo.TICKET WHERE ticket_id = @tid);
    IF @out = 'RESCHEDULED' AND @nsf = @new AND @st = 'RESCHEDULED'
        PRINT CONCAT('PASS C_P01 same route +7d expected=RESCHEDULED actual=', @out);
    ELSE
        PRINT CONCAT('FAIL C_P01 same route +7d expected=RESCHEDULED actual=', @out, ' nsf=', @nsf, ' st=', @st);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P01 unexpected ', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P09 — beyond one year rejected (50310)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt > DATEADD(YEAR,1,@odep) ORDER BY sf.departure_dt;
    IF @new IS NULL
    BEGIN
        SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
          AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old ORDER BY sf.departure_dt DESC;
    END
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P09','c.p09@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Year','Out','1984-09-09','CP09JJJJJ9');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP09JJJJJJ',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    DECLARE @orig DATETIMEOFFSET(0)=DATEADD(YEAR,-2,@odep);
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@orig,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @emsg NVARCHAR(4000)=N'';
    BEGIN TRY
        DECLARE @req_exec_9 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
        EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_9;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
        SET @emsg=ERROR_MESSAGE();
    END CATCH;
    IF @err=50310
        PRINT CONCAT('PASS C_P09 beyond 1y expected=50310 actual=',@err,' ',@emsg);
    ELSE
        PRINT CONCAT('FAIL C_P09 beyond 1y expected=50310 actual=',@err,' ',@emsg);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P09 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
