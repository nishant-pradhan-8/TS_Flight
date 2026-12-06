/*
================================================================================
  Member B — B_trigger.sql
  Raw INSERT tests for trg_CREDIT_USAGE_validate and trg_CANCELLATION_validate.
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

/* Shared helper pattern: build a CREDIT_ENTRY + CREDIT_ACCOUNT payment for customer A,
   and a CARD payment / other-customer payment for negative cases. */

/*--------------------------------------------------------------------------
  B_T01 — another customer's credit → 50251
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,10,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);

    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T01a','b.t01a@test.example',@REQ);
    DECLARE @c1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T01b','b.t01b@test.example',@REQ);
    DECLARE @c2 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@c1,'2026-11-01');
    DECLARE @ca1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T01','A','1990-01-01','BT01AAAAA1');
    DECLARE @p1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT01AAAAAA',@c1,@mda,'OW',@REQ);
    DECLARE @b1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b1,@p1,1,@sf,'E','ADT','CANCELLED',@dep,300.00);
    DECLARE @t1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
    VALUES(@t1,'2026-11-01 12:00:00 +08:00',300.00,0);
    DECLARE @can1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date)
    VALUES(@ca1,@can1,300.00,'2026-11-01');
    DECLARE @ce1 INT=SCOPE_IDENTITY();

    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT01BBBBBB',@c2,@mda,'OW',@REQ);
    DECLARE @b2 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT(booking_id,payment_method_code,amount,payment_datetime,payment_purpose)
    VALUES(@b2,'CREDIT_ACCOUNT',50.00,@REQ,'BOOKING');
    DECLARE @pay2 INT=SCOPE_IDENTITY();

    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.CREDIT_USAGE(credit_entry_id,payment_id,amount_applied) VALUES(@ce1,@pay2,50.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50251 PRINT CONCAT('PASS B_T01 other customer credit expected=50251 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T01 other customer credit expected=50251 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T01 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_T02 — expired credit → 50253
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,10,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T02','b.t02@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@c,'2024-01-01');
    DECLARE @ca INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T02','B','1990-01-01','BT02BBBBB2');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT02BBBBBB',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CANCELLED',@dep,300.00);
    DECLARE @t INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
    VALUES(@t,'2024-06-01 12:00:00 +08:00',300.00,0);
    DECLARE @can INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date)
    VALUES(@ca,@can,300.00,'2024-06-01'); /* expiry 2025-06-01 */
    DECLARE @ce INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT(booking_id,payment_method_code,amount,payment_datetime,payment_purpose)
    VALUES(@b,'CREDIT_ACCOUNT',50.00,@REQ,'BOOKING');
    DECLARE @pay INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.CREDIT_USAGE(credit_entry_id,payment_id,amount_applied) VALUES(@ce,@pay,50.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50253 PRINT CONCAT('PASS B_T02 expired credit expected=50253 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T02 expired credit expected=50253 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T02 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_T03 — before issue date → 50252
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,10,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T03','b.t03@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@c,'2026-11-20');
    DECLARE @ca INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T03','C','1990-01-01','BT03CCCCC3');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT03CCCCCC',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CANCELLED',@dep,300.00);
    DECLARE @t INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
    VALUES(@t,'2026-11-20 12:00:00 +08:00',300.00,0);
    DECLARE @can INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date)
    VALUES(@ca,@can,300.00,'2026-11-20');
    DECLARE @ce INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT(booking_id,payment_method_code,amount,payment_datetime,payment_purpose)
    VALUES(@b,'CREDIT_ACCOUNT',50.00,'2026-11-10 12:00:00 +08:00','BOOKING');
    DECLARE @pay INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.CREDIT_USAGE(credit_entry_id,payment_id,amount_applied) VALUES(@ce,@pay,50.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50252 PRINT CONCAT('PASS B_T03 before issue date expected=50252 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T03 before issue date expected=50252 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T03 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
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
    BEGIN TRY
        INSERT INTO dbo.CREDIT_USAGE(credit_entry_id,payment_id,amount_applied) VALUES(@ce,@pay,150.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50254 PRINT CONCAT('PASS B_T04 overdraw expected=50254 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T04 overdraw expected=50254 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T04 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_T05 — non-credit payment → 50250
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,10,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T05','b.t05@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@c,'2026-11-01');
    DECLARE @ca INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T05','E','1990-01-01','BT05EEEEE5');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT05EEEEEE',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CANCELLED',@dep,300.00);
    DECLARE @t INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
    VALUES(@t,'2026-11-01 12:00:00 +08:00',300.00,0);
    DECLARE @can INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date)
    VALUES(@ca,@can,300.00,'2026-11-01');
    DECLARE @ce INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT(booking_id,payment_method_code,amount,payment_datetime,payment_purpose)
    VALUES(@b,'CARD',50.00,@REQ,'BOOKING');
    DECLARE @pay INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.CREDIT_USAGE(credit_entry_id,payment_id,amount_applied) VALUES(@ce,@pay,50.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50250 PRINT CONCAT('PASS B_T05 non-credit payment expected=50250 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T05 non-credit payment expected=50250 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T05 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_T06 — payment-amount overrun → 50255
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,10,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T06','b.t06@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ACCOUNT(customer_id,opened_date) VALUES(@c,'2026-11-01');
    DECLARE @ca INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T06','F','1990-01-01','BT06FFFFFF6');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT06FFFFFF',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CANCELLED',@dep,500.00);
    DECLARE @t INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
    VALUES(@t,'2026-11-01 12:00:00 +08:00',500.00,0);
    DECLARE @can INT=SCOPE_IDENTITY();
    INSERT INTO dbo.CREDIT_ENTRY(credit_account_id,cancellation_id,amount_issued,issue_date)
    VALUES(@ca,@can,500.00,'2026-11-01');
    DECLARE @ce INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT(booking_id,payment_method_code,amount,payment_datetime,payment_purpose)
    VALUES(@b,'CREDIT_ACCOUNT',40.00,@REQ,'BOOKING');
    DECLARE @pay INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.CREDIT_USAGE(credit_entry_id,payment_id,amount_applied) VALUES(@ce,@pay,41.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50255 PRINT CONCAT('PASS B_T06 payment overrun expected=50255 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T06 payment overrun expected=50255 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T06 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_T07 — CANCELLATION wrong credit/forfeit (24h) → 50261
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,10,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T07','b.t07@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T07','G','1990-01-01','BT07GGGGG7');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT07GGGGGG',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CONFIRMED',@dep,200.00);
    DECLARE @t INT=SCOPE_IDENTITY();
    /* Request is >=24h before dep but we forfeit instead of credit */
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
        VALUES(@t,@REQ,0,200.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50261 PRINT CONCAT('PASS B_T07 wrong credit/forfeit expected=50261 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T07 wrong credit/forfeit expected=50261 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T07 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_T08 — CANCELLATION after departure → 50260
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt < @REQ ORDER BY sf.departure_dt DESC);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B T08','b.t08@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T08','H','1990-01-01','BT08HHHHH8');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BT08HHHHHH',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CONFIRMED',@dep,200.00);
    DECLARE @t INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        INSERT INTO dbo.CANCELLATION(ticket_id,cancelled_datetime,credit_issued,forfeited_amount)
        VALUES(@t,@REQ,0,200.00);
    END TRY
    BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
    IF @err=50260 PRINT CONCAT('PASS B_T08 cancel after departure expected=50260 actual=',@err);
    ELSE PRINT CONCAT('FAIL B_T08 cancel after departure expected=50260 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_T08 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
