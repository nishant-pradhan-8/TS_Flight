/*
================================================================================
  Member C — C_procedure.sql
  Tests for dbo.usp_RescheduleTicket. Each test: BEGIN TRAN ... ROLLBACK.
  Creates test data directly. As-of: 2026-11-24 +08:00.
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

/* Shared result shape */
/* ticket_id, outcome, old_sf, new_sf, fee, diff, total, meal_cleared */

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
  C_P02 — rescheduled twice (second log continues chain)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf1 INT, @sf2 INT, @sf3 INT, @dep1 DATETIMEOFFSET(0), @fare1 DECIMAL(10,2);
    SELECT TOP 1 @sf1 = sf.scheduled_flight_id, @dep1 = sf.departure_dt, @fare1 = fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @sf2 = sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN'
      AND sf.departure_dt > @dep1 AND sf.scheduled_flight_id<>@sf1
      AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
        < (SELECT acc.seat_capacity FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
    ORDER BY sf.departure_dt;
    DECLARE @dep2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf2);
    SELECT TOP 1 @sf3 = sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN'
      AND sf.departure_dt > @dep2 AND sf.scheduled_flight_id NOT IN (@sf1,@sf2)
      AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1)
        < (SELECT acc.seat_capacity FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id)
    ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P02','c.p02@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Two','Chain','1988-02-02','CP02BBBBB2');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP02BBBBBB',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf1,'E','ADT','CONFIRMED',@dep1,@fare1);
    DECLARE @tid INT=SCOPE_IDENTITY();
    CREATE TABLE #r2a(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT, reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    CREATE TABLE #r2b(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT, reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    DECLARE @req_exec_1 DATETIMEOFFSET(0) = DATEADD(HOUR,-36,@dep1);
    INSERT INTO #r2a EXEC dbo.usp_RescheduleTicket @tid, @sf2, 'CARD', @req_exec_1;
    DECLARE @req_exec_2 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@dep2);
    INSERT INTO #r2b EXEC dbo.usp_RescheduleTicket @tid, @sf3, 'CARD', @req_exec_2;
    DECLARE @logs INT=(SELECT COUNT(*) FROM dbo.RESCHEDULE_LOG WHERE ticket_id=@tid);
    DECLARE @old2 INT, @new2 INT;
    SELECT TOP 1 @old2=old_scheduled_flight_id, @new2=new_scheduled_flight_id FROM dbo.RESCHEDULE_LOG WHERE ticket_id=@tid ORDER BY reschedule_id DESC;
    IF @logs=2 AND @old2=@sf2 AND @new2=@sf3 AND (SELECT outcome FROM #r2b)='RESCHEDULED'
        PRINT CONCAT('PASS C_P02 double reschedule chain expected=2 logs old=sf2 actual=logs=',@logs,' old=',@old2);
    ELSE
        PRINT CONCAT('FAIL C_P02 double reschedule expected=2/sf2 actual=logs=',@logs,' old=',@old2,' new=',@new2);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P02 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P03 — fee = policy + positive fare difference
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @fee DECIMAL(8,2)=(SELECT reschedule_fee FROM dbo.AIRLINE_CLASS_POLICY WHERE airline_id=@mda AND class_code='E');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @nfare DECIMAL(10,2);
    /* Prefer new base > old base */
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id, @nfare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old
    ORDER BY sf.departure_dt;
    /* Ensure positive fare difference inside the rolled-back transaction */
    IF @nfare <= @ofare
    BEGIN
        UPDATE dbo.SCHEDULED_FLIGHT_FARE SET base_adult_fare = @ofare + 50.00
        WHERE scheduled_flight_id=@new AND class_code='E';
        SET @nfare = @ofare + 50.00;
    END
    DECLARE @exp_diff DECIMAL(10,2)=ROUND((@nfare-@ofare)*1.0,2);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P03','c.p03@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Fee','Pos','1991-03-03','CP03CCCCC3');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP03CCCCCC',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    CREATE TABLE #r3(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT, reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    DECLARE @req_exec_3 DATETIMEOFFSET(0) = DATEADD(HOUR,-48,@odep);
    INSERT INTO #r3 EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_3;
    DECLARE @rf DECIMAL(8,2), @fd DECIMAL(10,2), @tot DECIMAL(10,2);
    SELECT @rf=reschedule_fee, @fd=fare_difference_charged, @tot=total_charged FROM #r3;
    IF @rf=@fee AND @fd=@exp_diff AND @fd>0 AND @tot=@fee+@exp_diff
        PRINT CONCAT('PASS C_P03 positive fare diff expected=fee+',@exp_diff,' actual=',@rf,'+',@fd);
    ELSE
        PRINT CONCAT('FAIL C_P03 positive fare diff expected=',@fee,'+',@exp_diff,' actual=',@rf,'+',@fd,' tot=',@tot);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P03 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P04 — no difference when new fare cheaper
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @nfare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id, @nfare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old
    ORDER BY sf.departure_dt;
    IF @nfare >= @ofare
    BEGIN
        UPDATE dbo.SCHEDULED_FLIGHT_FARE SET base_adult_fare = CASE WHEN @ofare > 20 THEN @ofare - 20 ELSE 1.00 END
        WHERE scheduled_flight_id=@new AND class_code='E';
        SET @nfare = CASE WHEN @ofare > 20 THEN @ofare - 20 ELSE 1.00 END;
    END
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P04','c.p04@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Cheap','Fare','1985-04-04','CP04DDDDD4');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP04DDDDDD',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    CREATE TABLE #r4(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT, reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    DECLARE @req_exec_4 DATETIMEOFFSET(0) = DATEADD(HOUR,-40,@odep);
    INSERT INTO #r4 EXEC dbo.usp_RescheduleTicket @tid, @new, 'CASH', @req_exec_4;
    DECLARE @fd DECIMAL(10,2)=(SELECT fare_difference_charged FROM #r4);
    IF @fd=0 AND @nfare<@ofare
        PRINT CONCAT('PASS C_P04 cheaper fare diff=0 expected=0 actual=',@fd);
    ELSE
        PRINT CONCAT('FAIL C_P04 cheaper fare expected=0 actual=',@fd,' nfare=',@nfare,' ofare=',@ofare);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P04 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P05 — adult with lap infant moves both; infant fare_diff uses lap %
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @nfare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='CGK' AND f.destination_airport_code='SIN' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id, @nfare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='CGK' AND f.destination_airport_code='SIN'
      AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old
    ORDER BY sf.departure_dt;
    IF @nfare <= @ofare
    BEGIN
        UPDATE dbo.SCHEDULED_FLIGHT_FARE SET base_adult_fare = @ofare + 50.00
        WHERE scheduled_flight_id=@new AND class_code='E';
        SET @nfare = @ofare + 50.00;
    END
    DECLARE @lap_pct DECIMAL(5,2)=(SELECT infant_lap_fare_pct FROM dbo.AIRLINE WHERE airline_id=@mda);
    DECLARE @exp_adt_diff DECIMAL(10,2)=ROUND((@nfare-@ofare)*1.0,2);
    DECLARE @exp_inf_diff DECIMAL(10,2)=ROUND((@nfare-@ofare)*@lap_pct/100.0,2);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P05','c.p05@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Adult','Lap','1990-05-05','CP05EEEEE5');
    DECLARE @pa INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Baby','Lap','2025-06-01','CP05FFFFF5');
    DECLARE @pi INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP05EEEEEE',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pa,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @adt INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,infant_seating,lap_adult_ticket_id,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pi,1,@old,'E','INF','LAP',@adt,'CONFIRMED',@odep,ROUND(@ofare*@lap_pct/100.0,2));
    DECLARE @inf INT=SCOPE_IDENTITY();
    CREATE TABLE #r5(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT, reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    DECLARE @req_exec_5 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    INSERT INTO #r5 EXEC dbo.usp_RescheduleTicket @adt, @new, 'CARD', @req_exec_5;
    DECLARE @adt_sf INT=(SELECT scheduled_flight_id FROM dbo.TICKET WHERE ticket_id=@adt);
    DECLARE @inf_sf INT=(SELECT scheduled_flight_id FROM dbo.TICKET WHERE ticket_id=@inf);
    DECLARE @logs INT=(SELECT COUNT(*) FROM dbo.RESCHEDULE_LOG WHERE ticket_id IN (@adt,@inf));
    DECLARE @adt_fd DECIMAL(10,2)=(SELECT fare_difference_charged FROM dbo.RESCHEDULE_LOG WHERE ticket_id=@adt);
    DECLARE @inf_fd DECIMAL(10,2)=(SELECT fare_difference_charged FROM dbo.RESCHEDULE_LOG WHERE ticket_id=@inf);
    IF @adt_sf=@new AND @inf_sf=@new AND @logs=2 AND (SELECT outcome FROM #r5)='RESCHEDULED'
       AND @adt_fd=@exp_adt_diff AND @inf_fd=@exp_inf_diff
        PRINT CONCAT('PASS C_P05 adult+infant both moved; infant fare_diff uses lap% expected=adt=',@exp_adt_diff,' inf=',@exp_inf_diff,' actual=adt=',@adt_fd,' inf=',@inf_fd);
    ELSE
        PRINT CONCAT('FAIL C_P05 adult+infant expected=both@new logs=2 adt_fd=',@exp_adt_diff,' inf_fd=',@exp_inf_diff,' actual=adt=',@adt_sf,' inf=',@inf_sf,' logs=',@logs,' adt_fd=',@adt_fd,' inf_fd=',@inf_fd);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P05 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P06 — meal cleared when not offered on new flight
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @old_fid INT, @new_fid INT;
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare, @old_fid=sf.flight_id
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='CGK' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id, @new_fid=sf.flight_id
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='CGK'
      AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old
    ORDER BY sf.departure_dt;
    DECLARE @meal INT = (
        SELECT TOP 1 fm.meal_id
        FROM dbo.FLIGHT_MEAL AS fm
        INNER JOIN dbo.MEAL AS m ON m.meal_id = fm.meal_id AND m.is_child_meal = 0
        WHERE fm.flight_id = @old_fid
        ORDER BY fm.meal_id
    );
    IF @meal IS NULL
    BEGIN
        SET @meal = (SELECT TOP 1 meal_id FROM dbo.MEAL WHERE is_child_meal = 0 ORDER BY meal_id);
        INSERT INTO dbo.FLIGHT_MEAL (flight_id, meal_id) VALUES (@old_fid, @meal);
    END;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P06','c.p06@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Meal','Clear','1992-06-06','CP06GGGGG6');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP06GGGGGG',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    /* Ticket inserted while meal still offered on current flight */
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid,meal_id)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare,@meal);
    DECLARE @tid INT=SCOPE_IDENTITY();
    /* Remove meal from NEW flight after ticket exists (safe even if same flight_id) */
    DELETE FROM dbo.FLIGHT_MEAL WHERE flight_id = @new_fid AND meal_id = @meal;
    CREATE TABLE #r6(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT, reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    DECLARE @req_exec_6 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    INSERT INTO #r6 EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_6;
    DECLARE @mc BIT=(SELECT meal_cleared FROM #r6);
    DECLARE @tm INT=(SELECT meal_id FROM dbo.TICKET WHERE ticket_id=@tid);
    IF @mc=1 AND @tm IS NULL
        PRINT CONCAT('PASS C_P06 meal cleared expected=1/NULL actual=',@mc,'/',ISNULL(CAST(@tm AS VARCHAR(10)),'NULL'));
    ELSE
        PRINT CONCAT('FAIL C_P06 meal cleared expected=1/NULL actual=',@mc,' meal=',ISNULL(CAST(@tm AS VARCHAR(10)),'NULL'));
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P06 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P07 — exactly 24h before departure → reschedules
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-15'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P07','c.p07@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Exact','Day','1987-07-07','CP07HHHHH7');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP07HHHHHH',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    CREATE TABLE #r7(ticket_id INT, outcome VARCHAR(32), old_scheduled_flight_id INT, new_scheduled_flight_id INT, reschedule_fee DECIMAL(8,2), fare_difference_charged DECIMAL(10,2), total_charged DECIMAL(10,2), meal_cleared BIT);
    DECLARE @req_exec_7 DATETIMEOFFSET(0) = DATEADD(HOUR,-24,@odep);
    INSERT INTO #r7 EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_7;
    DECLARE @out VARCHAR(32)=(SELECT outcome FROM #r7);
    IF @out='RESCHEDULED'
        PRINT CONCAT('PASS C_P07 exactly 24h reschedule expected=RESCHEDULED actual=',@out);
    ELSE
        PRINT CONCAT('FAIL C_P07 exactly 24h expected=RESCHEDULED actual=',@out);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P07 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P08 — 23h59m → FORFEITED_AS_CANCELLATION (SKIPPED if cancel missing)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    IF OBJECT_ID(N'dbo.usp_CancelTicket', N'P') IS NULL
    BEGIN
        PRINT 'SKIPPED C_P08 23h59m forfeit (usp_CancelTicket does not exist)';
        ROLLBACK TRANSACTION;
    END
    ELSE
    BEGIN
        DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
        DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
        DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
        SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
        FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
        WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-20'
        ORDER BY sf.departure_dt;
        SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
          AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old ORDER BY sf.departure_dt;
        INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P08','c.p08@test.example',@REQ);
        DECLARE @c INT=SCOPE_IDENTITY();
        INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Forfeit','Path','1986-08-08','CP08IIIII8');
        DECLARE @p INT=SCOPE_IDENTITY();
        INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP08IIIIII',@c,@mda,'OW',@REQ);
        DECLARE @b INT=SCOPE_IDENTITY();
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
        VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
        DECLARE @tid INT=SCOPE_IDENTITY();
        /* EXEC (not INSERT EXEC): forfeit path calls usp_CancelTicket which also returns a result set */
        DECLARE @req_exec_8 DATETIMEOFFSET(0) = DATEADD(MINUTE,-1439,@odep);
        EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_8;
        DECLARE @st VARCHAR(12)=(SELECT status_code FROM dbo.TICKET WHERE ticket_id=@tid);
        DECLARE @logs INT=(SELECT COUNT(*) FROM dbo.RESCHEDULE_LOG WHERE ticket_id=@tid);
        IF @st='CANCELLED' AND @logs=0
            PRINT CONCAT('PASS C_P08 23h59m forfeit expected=CANCELLED/no log actual=',@st,'/logs=',@logs);
        ELSE
            PRINT CONCAT('FAIL C_P08 23h59m expected=CANCELLED/no log actual=',@st,'/logs=',@logs);
        ROLLBACK TRANSACTION;
    END
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P08 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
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
        /* Force window fail by backdating original_departure_dt */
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
    BEGIN TRY
        DECLARE @req_exec_9 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_9;
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50310
        PRINT CONCAT('PASS C_P09 beyond 1y expected=50310 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL C_P09 beyond 1y expected=50310 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P09 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P10 — different route rejected (50307)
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
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='CGK'
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P10','c.p10@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Diff','Route','1983-10-10','CP10KKKKK0');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP10KKKKKK',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_10 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_10; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50307 PRINT CONCAT('PASS C_P10 different route expected=50307 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P10 different route expected=50307 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P10 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P11 — different airline rejected (50307)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @csk INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @oorig CHAR(3), @odest CHAR(3);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare,
           @oorig=f.origin_airport_code, @odest=f.destination_airport_code
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND sf.departure_dt>='2026-12-01' ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@csk AND f.origin_airport_code=@oorig AND f.destination_airport_code=@odest
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    IF @new IS NULL
        SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        WHERE f.airline_id=@csk AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P11','c.p11@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Diff','Air','1982-11-11','CP11LLLLL1');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP11LLLLLL',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_11 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_11; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50307 PRINT CONCAT('PASS C_P11 different airline expected=50307 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P11 different airline expected=50307 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P11 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P12 — class not available (50308)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='F'
    WHERE f.airline_id=@mda AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    DECLARE @o CHAR(3)=(SELECT origin_airport_code FROM dbo.FLIGHT f JOIN dbo.SCHEDULED_FLIGHT sf ON sf.flight_id=f.flight_id WHERE sf.scheduled_flight_id=@old);
    DECLARE @d CHAR(3)=(SELECT destination_airport_code FROM dbo.FLIGHT f JOIN dbo.SCHEDULED_FLIGHT sf ON sf.flight_id=f.flight_id WHERE sf.scheduled_flight_id=@old);
    SELECT TOP 1 @new=sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code=@o AND f.destination_airport_code=@d
      AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old
    ORDER BY sf.departure_dt;
    DELETE FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@new AND class_code='F';
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P12','c.p12@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('No','Fare','1981-12-12','CP12MMMMM2');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP12MMMMMM',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'F','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_12 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_12; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50308 PRINT CONCAT('PASS C_P12 class not available expected=50308 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P12 class not available expected=50308 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P12 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P13 — full flight (50311)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @cap INT;
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id, @cap=acc.seat_capacity
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf.aircraft_code AND acc.class_code='E'
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep AND sf.scheduled_flight_id<>@old
    ORDER BY sf.departure_dt;
    /* Shrink capacity to current occupying count so one more seat fails (rolled back) */
    DECLARE @occ INT = (
        SELECT COUNT(*) FROM dbo.TICKET t
        WHERE t.scheduled_flight_id=@new AND t.class_code='E'
          AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1);
    UPDATE acc SET seat_capacity = @occ
    FROM dbo.AIRCRAFT_CLASS_CAPACITY AS acc
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.aircraft_code = acc.aircraft_code
    WHERE sf.scheduled_flight_id = @new AND acc.class_code = 'E';
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P13','c.p13@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Full','Flight','1980-01-13','CP13NNNNN3');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP13NNNNNN',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_13 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_13; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50311 PRINT CONCAT('PASS C_P13 full flight expected=50311 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P13 full flight expected=50311 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P13 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P14 — lap infant alone (50313)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='CGK' AND f.destination_airport_code='SIN' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code='CGK' AND f.destination_airport_code='SIN' AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P14','c.p14@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Adt','Carry','1990-01-14','CP14OOOOO4');
    DECLARE @pa INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Inf','Alone','2025-01-14','CP14PPPPP4');
    DECLARE @pi INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP14OOOOOO',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pa,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @adt INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,infant_seating,lap_adult_ticket_id,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pi,1,@old,'E','INF','LAP',@adt,'CONFIRMED',@odep,15.00);
    DECLARE @inf INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_14 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @inf, @new, 'CARD', @req_exec_14; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50313 PRINT CONCAT('PASS C_P14 lap infant alone expected=50313 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P14 lap infant alone expected=50313 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P14 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P15 — child separated from adult (50314)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN' AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    DECLARE @chd_pct DECIMAL(5,2)=(SELECT child_fare_pct FROM dbo.AIRLINE WHERE airline_id=@mda);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P15','c.p15@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Adult','Stay','1988-01-15','CP15QQQQQ5');
    DECLARE @pa INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Child','Go','2018-01-15','CP15RRRRR5');
    DECLARE @pc INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP15QQQQQQ',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pa,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pc,1,@old,'E','CHD','CONFIRMED',@odep,ROUND(@ofare*@chd_pct/100.0,2));
    DECLARE @chd INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_15 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @chd, @new, 'CARD', @req_exec_15; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50314 PRINT CONCAT('PASS C_P15 child separated expected=50314 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P15 child separated expected=50314 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P15 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P16 — adult leaving a child behind (50315)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN' AND sf.departure_dt>='2026-12-05'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN' AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    DECLARE @chd_pct DECIMAL(5,2)=(SELECT child_fare_pct FROM dbo.AIRLINE WHERE airline_id=@mda);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P16','c.p16@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Adult','Leave','1988-01-16','CP16SSSSS6');
    DECLARE @pa INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Child','Left','2018-01-16','CP16TTTTT6');
    DECLARE @pc INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP16SSSSSS',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pa,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @adt INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pc,1,@old,'E','CHD','CONFIRMED',@odep,ROUND(@ofare*@chd_pct/100.0,2));
    DECLARE @err INT=0;
    DECLARE @req_exec_16 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @adt, @new, 'CARD', @req_exec_16; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50315 PRINT CONCAT('PASS C_P16 adult leaves child expected=50315 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P16 adult leaves child expected=50315 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P16 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P17 — gap-rule violation (50312)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @other INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @narr DATETIMEOFFSET(0), @ndep DATETIMEOFFSET(0);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id, @ndep=sf.departure_dt, @narr=sf.arrival_dt
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    /* Other active ticket for same pax: create a scheduled flight overlapping new */
    DECLARE @fid_gap INT=(SELECT TOP 1 flight_id FROM dbo.FLIGHT WHERE airline_id=@mda AND origin_airport_code='KUL' AND destination_airport_code='SIN');
    DECLARE @ac_gap VARCHAR(10)=(SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT WHERE airline_id=@mda);
    INSERT INTO dbo.SCHEDULED_FLIGHT(flight_id,aircraft_code,departure_dt,arrival_dt)
    VALUES(@fid_gap,@ac_gap,@ndep,DATEADD(MINUTE,90,@ndep));
    SET @other = SCOPE_IDENTITY();
    INSERT INTO dbo.SCHEDULED_FLIGHT_FARE(scheduled_flight_id,class_code,base_adult_fare) VALUES(@other,'E',100.00);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P17','c.p17@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Gap','Rule','1990-01-17','CP17UUUUU7');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP17UUUUU1',@c,@mda,'OW',@REQ);
    DECLARE @b1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b1,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP17UUUUU2',@c,@mda,'OW',@REQ);
    DECLARE @b2 INT=SCOPE_IDENTITY();
    DECLARE @odep2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@other);
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b2,@p,1,@other,'E','ADT','CONFIRMED',@odep2,@ofare);
    DECLARE @err INT=0;
    DECLARE @req_exec_17 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_17; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50312 PRINT CONCAT('PASS C_P17 gap rule expected=50312 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P17 gap rule expected=50312 actual=',@err,' other=',ISNULL(@other,-1));
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P17 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P18 — already cancelled (50302)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND sf.departure_dt>='2026-12-01' ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P18','c.p18@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Already','Cancel','1990-01-18','CP18VVVVV8');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP18VVVVVV',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CANCELLED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_18 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @req_exec_18; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50302 PRINT CONCAT('PASS C_P18 already cancelled expected=50302 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P18 already cancelled expected=50302 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P18 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P19 — past flight (50303)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND sf.departure_dt < @REQ ORDER BY sf.departure_dt DESC;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code=(SELECT origin_airport_code FROM dbo.FLIGHT f2 JOIN dbo.SCHEDULED_FLIGHT sf2 ON sf2.flight_id=f2.flight_id WHERE sf2.scheduled_flight_id=@old)
      AND f.destination_airport_code=(SELECT destination_airport_code FROM dbo.FLIGHT f2 JOIN dbo.SCHEDULED_FLIGHT sf2 ON sf2.flight_id=f2.flight_id WHERE sf2.scheduled_flight_id=@old)
      AND sf.departure_dt > @REQ ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P19','c.p19@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Past','Flight','1990-01-19','CP19WWWWW9');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP19WWWWWW',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CARD', @REQ; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50303 PRINT CONCAT('PASS C_P19 past flight expected=50303 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P19 past flight expected=50303 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P19 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P20 — same flight (50305)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND sf.departure_dt>='2026-12-01' ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P20','c.p20@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Same','Flight','1990-01-20','CP20XXXXX0');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP20XXXXXX',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_19 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @old, 'CARD', @req_exec_19; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50305 PRINT CONCAT('PASS C_P20 same flight expected=50305 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P20 same flight expected=50305 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P20 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_P21 — CREDIT_ACCOUNT payment method rejected (50304)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND sf.departure_dt>='2026-12-01' ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C P21','c.p21@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Bad','Pay','1990-01-21','CP21YYYYY1');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CP21YYYYYY',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @req_exec_20 DATETIMEOFFSET(0) = DATEADD(HOUR,-30,@odep);
    BEGIN TRY EXEC dbo.usp_RescheduleTicket @tid, @new, 'CREDIT_ACCOUNT', @req_exec_20; END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50304 PRINT CONCAT('PASS C_P21 CREDIT_ACCOUNT rejected expected=50304 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_P21 CREDIT_ACCOUNT rejected expected=50304 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_P21 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
