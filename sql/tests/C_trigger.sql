/*
================================================================================
  Member C — C_trigger.sql
  Raw INSERT tests for dbo.trg_RESCHEDULE_LOG_validate. Each: TRAN ... ROLLBACK.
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

/*--------------------------------------------------------------------------
  C_T01 — different airline/route rejected (50350)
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
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='CGK' AND sf.departure_dt>@odep
    ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T01','c.t01@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','Route','1990-01-01','CT01AAAAA1');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT01AAAAAA',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@old,@new,DATEADD(HOUR,-30,@odep),10,0);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50350 PRINT CONCAT('PASS C_T01 route mismatch expected=50350 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_T01 route mismatch expected=50350 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T01 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_T02 — no fare for class on new flight (50351)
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
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code=@o AND f.destination_airport_code=@d
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    DELETE FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@new AND class_code='F';
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T02','c.t02@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','Fare','1990-02-02','CT02BBBBB2');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT02BBBBBB',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'F','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@old,@new,DATEADD(HOUR,-30,@odep),10,0);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50351 PRINT CONCAT('PASS C_T02 no fare expected=50351 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_T02 no fare expected=50351 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T02 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_T03 — request < 24h before old departure (50352)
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
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T03','c.t03@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','24h','1990-03-03','CT03CCCCC3');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT03CCCCCC',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@old,@new,DATEADD(MINUTE,-1439,@odep),10,0);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50352 PRINT CONCAT('PASS C_T03 request <24h expected=50352 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_T03 request <24h expected=50352 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T03 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_T04 — new departure outside 1-year window (50353)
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
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt DESC;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T04','c.t04@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','Year','1990-04-04','CT04DDDDD4');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT04DDDDDD',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',DATEADD(YEAR,-2,@odep),@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@old,@new,DATEADD(HOUR,-30,@odep),10,0);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50353 PRINT CONCAT('PASS C_T04 outside 1y expected=50353 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_T04 outside 1y expected=50353 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T04 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_T05 — new flight airline <> booking airline (50354)
  Uses same-route different-airline if available; else forces via temp update
  of booking airline after ticket insert is not allowed by A's guard on update
  of booking_id only — so pick CSK new flight and MDA booking (route may differ;
  50350 may fire first). Prefer: MDA booking, CSK new on same airports.
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @csk INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2), @o CHAR(3), @d CHAR(3);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare,
           @o=f.origin_airport_code, @d=f.destination_airport_code
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND sf.departure_dt>='2026-12-01' ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@csk AND f.origin_airport_code=@o AND f.destination_airport_code=@d
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T05','c.t05@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','Air','1990-05-05','CT05EEEEE5');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT05EEEEEE',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@old,@new,DATEADD(HOUR,-30,@odep),10,0);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    /* Same-route different airline: 50350 fires (old/new airline differ) before 50354.
       Accept 50350 or 50354 as proof the insert is rejected for airline mismatch. */
    IF @err IN (50350, 50354)
        PRINT CONCAT('PASS C_T05 booking/airline mismatch expected=50350|50354 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL C_T05 booking/airline mismatch expected=50350|50354 actual=',@err,' new=',ISNULL(@new,-1));
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T05 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_T05b — booking airline mismatch with same airline on old/new flights
  Temporarily point BOOKING.airline_id away while old/new stay same airline
  so 50354 fires (50350 does not).
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @csk INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK');
    DECLARE @old INT, @new INT, @odep DATETIMEOFFSET(0), @ofare DECIMAL(10,2);
    SELECT TOP 1 @old=sf.scheduled_flight_id, @odep=sf.departure_dt, @ofare=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @new=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T05b','c.t05b@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','BookAir','1990-05-15','CT05BEEEE5');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT05BEEEEE',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    /* Bypass ticket guard: change booking airline only */
    UPDATE dbo.BOOKING SET airline_id=@csk WHERE booking_id=@b;
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@old,@new,DATEADD(HOUR,-30,@odep),10,0);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50354 PRINT CONCAT('PASS C_T05b booking airline mismatch expected=50354 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_T05b booking airline mismatch expected=50354 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T05b unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_T06 — chain continuity break (50355)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf1 INT, @sf2 INT, @sf3 INT, @dep1 DATETIMEOFFSET(0), @fare1 DECIMAL(10,2);
    SELECT TOP 1 @sf1=sf.scheduled_flight_id, @dep1=sf.departure_dt, @fare1=fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E'
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN' AND sf.departure_dt>='2026-12-01'
    ORDER BY sf.departure_dt;
    SELECT TOP 1 @sf2=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN'
      AND sf.departure_dt>@dep1 ORDER BY sf.departure_dt;
    DECLARE @dep2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf2);
    SELECT TOP 1 @sf3=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND f.origin_airport_code='BKK' AND f.destination_airport_code='SIN'
      AND sf.departure_dt>@dep2 AND sf.scheduled_flight_id NOT IN (@sf1,@sf2) ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T06','c.t06@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','Chain','1990-06-06','CT06FFFFF6');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT06FFFFFF',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf2,'E','ADT','RESCHEDULED',@dep1,@fare1);
    DECLARE @tid INT=SCOPE_IDENTITY();
    /* Valid first log sf1→sf2 */
    INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
    VALUES(@tid,@sf1,@sf2,DATEADD(HOUR,-48,@dep1),10,0);
    /* Broken chain: old=sf1 again instead of sf2 */
    DECLARE @err INT=0;
    BEGIN TRY
        /* request well before sf1 departure so 50352 does not fire first */
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@sf1,@sf3,DATEADD(HOUR,-48,@dep1),10,0);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50355 PRINT CONCAT('PASS C_T06 chain break expected=50355 actual=',@err);
    ELSE PRINT CONCAT('FAIL C_T06 chain break expected=50355 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T06 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_T07 — valid raw insert accepted (happy path for trigger)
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
    WHERE f.airline_id=@mda AND f.origin_airport_code='SIN' AND f.destination_airport_code='BKK'
      AND sf.departure_dt>@odep ORDER BY sf.departure_dt;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('C T07','c.t07@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Trig','Ok','1990-07-07','CT07GGGGG7');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('CT07GGGGGG',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@old,'E','ADT','CONFIRMED',@odep,@ofare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
    VALUES(@tid,@old,@new,DATEADD(HOUR,-30,@odep),10,0);
    PRINT 'PASS C_T07 valid insert accepted expected=accepted actual=accepted';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T07 valid insert expected=accepted actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
