/*
================================================================================
  Member C — C_trigger.sql (demo)
  trg_RESCHEDULE_LOG_validate: one raw INSERT rejected (route mismatch 50350).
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

/*--------------------------------------------------------------------------
  C_T01 — different route rejected (50350)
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
    DECLARE @emsg NVARCHAR(4000)=N'';
    BEGIN TRY
        INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
        VALUES(@tid,@old,@new,DATEADD(HOUR,-30,@odep),10,0);
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
        SET @emsg=ERROR_MESSAGE();
    END CATCH;
    IF @err=50350
        PRINT CONCAT('PASS C_T01 route mismatch expected=50350 actual=',@err,' ',@emsg);
    ELSE
        PRINT CONCAT('FAIL C_T01 route mismatch expected=50350 actual=',@err,' ',@emsg);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_T01 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
