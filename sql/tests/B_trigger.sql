/*
================================================================================
  Member B — B_trigger.sql (demo)
  trg_CREDIT_USAGE_validate: one raw INSERT rejected (overdraw 50254).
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
  B_T04 — overdraw → 50254
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,10,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T04','b.t04@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@c,'2026-11-01');
    DECLARE @ca INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T04','D','1990-01-01','BT04DDDDD4');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT04DDDDDD',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CANCELLED',@dep,100.00);
    DECLARE @t INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
    VALUES(@t,'2026-11-01 12:00:00 +08:00',100.00,0);
    DECLARE @can INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date)
    VALUES(@ca,@can,100.00,'2026-11-01');
    DECLARE @ce INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT(booking_id,payment_method_code,amount,payment_datetime,payment_purpose)
    VALUES(@b,'CREDIT_ACCOUNT',150.00,@REQ,'BOOKING');
    DECLARE @pay INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    DECLARE @emsg NVARCHAR(4000)=N'';
    BEGIN TRY
        INSERT INTO dbo.CREDIT_USAGE(credit_entry_id,payment_id,amount_applied) VALUES(@ce,@pay,150.00);
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
        SET @emsg=ERROR_MESSAGE();
    END CATCH;
    IF @err=50254
        PRINT CONCAT('PASS B_T04 overdraw expected=50254 actual=',@err,' ',@emsg);
    ELSE
        PRINT CONCAT('FAIL B_T04 overdraw expected=50254 actual=',@err,' ',@emsg);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T04 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
