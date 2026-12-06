/*
================================================================================
  Member B — B_procedure.sql
  Tests for dbo.usp_CancelTicket. Each test: BEGIN TRAN ... ROLLBACK.
  Creates test data directly (does not depend on Member A procedures).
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
  B_P01 — cancel 25h before → CREDIT; expiry = issue + 1 year
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf INT = (
        SELECT TOP 1 sf.scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
        WHERE f.airline_id = @mda
          AND sf.departure_dt >= DATEADD(HOUR, 25, @REQ)
          AND sf.departure_dt < DATEADD(HOUR, 30, @REQ)
        ORDER BY sf.departure_dt);
    IF @sf IS NULL
        SET @sf = (
            SELECT TOP 1 sf.scheduled_flight_id
            FROM dbo.SCHEDULED_FLIGHT sf
            JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
            WHERE f.airline_id = @mda AND sf.departure_dt >= DATEADD(HOUR, 25, @REQ)
            ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0) = (SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id = @sf);
    DECLARE @fare DECIMAL(10,2) = ISNULL((SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf AND class_code='E'), 200.00);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P01','b.p01@test.example',@REQ);
    DECLARE @c INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Ann','Adult','1990-01-01','BP01AAAAA1');
    DECLARE @p INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime)
    VALUES('BP01AAAAAA',@c,@mda,'OW',@REQ);
    DECLARE @b INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,
        status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CONFIRMED',@dep,@fare);
    DECLARE @tid INT = SCOPE_IDENTITY();
    DECLARE @req_cancel DATETIMEOFFSET(0) = DATEADD(HOUR, -25, @dep);
    CREATE TABLE #r1(ticket_id INT, outcome VARCHAR(10), total_value DECIMAL(10,2),
        credit_issued DECIMAL(10,2), forfeited_amount DECIMAL(10,2), credit_expiry_date DATE);
    INSERT INTO #r1 EXEC dbo.usp_CancelTicket @tid, @req_cancel;
    DECLARE @out VARCHAR(10), @ci DECIMAL(10,2), @exp DATE, @tv DECIMAL(10,2);
    SELECT @out=outcome, @ci=credit_issued, @exp=credit_expiry_date, @tv=total_value FROM #r1;
    DECLARE @st VARCHAR(12) = (SELECT status_code FROM dbo.TICKET WHERE ticket_id=@tid);
    DECLARE @issue DATE = CAST(@req_cancel AS DATE);
    IF @out='CREDIT' AND @ci=@tv AND @ci=@fare AND @exp=DATEADD(YEAR,1,@issue) AND @st='CANCELLED'
        PRINT CONCAT('PASS B_P01 cancel 25h CREDIT expected=CREDIT/',@fare,'/',DATEADD(YEAR,1,@issue),' actual=',@out,'/',@ci,'/',@exp);
    ELSE
        PRINT CONCAT('FAIL B_P01 cancel 25h CREDIT expected=CREDIT actual=',@out,' ci=',@ci,' exp=',@exp,' st=',@st);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P01 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P02 — exactly 24h → CREDIT
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = 'MDA');
    DECLARE @sf INT = (
        SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf
        JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
        WHERE f.airline_id=@mda AND sf.departure_dt >= DATEADD(HOUR,24,@REQ)
        ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    DECLARE @fare DECIMAL(10,2)=ISNULL((SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf AND class_code='E'),180.00);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P02','b.p02@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Bob','Exact','1988-02-02','BP02BBBBB2');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP02BBBBBB',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CONFIRMED',@dep,@fare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @req_cancel DATETIMEOFFSET(0)=DATEADD(HOUR,-24,@dep);
    CREATE TABLE #r2(ticket_id INT, outcome VARCHAR(10), total_value DECIMAL(10,2), credit_issued DECIMAL(10,2), forfeited_amount DECIMAL(10,2), credit_expiry_date DATE);
    INSERT INTO #r2 EXEC dbo.usp_CancelTicket @tid, @req_cancel;
    DECLARE @out VARCHAR(10)=(SELECT outcome FROM #r2);
    IF @out='CREDIT'
        PRINT CONCAT('PASS B_P02 exactly 24h CREDIT expected=CREDIT actual=',@out);
    ELSE
        PRINT CONCAT('FAIL B_P02 exactly 24h CREDIT expected=CREDIT actual=',@out);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P02 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P03 — 23h59m → FORFEITED; no CREDIT_ENTRY
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(HOUR,24,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    DECLARE @fare DECIMAL(10,2)=ISNULL((SELECT base_adult_fare FROM dbo.SCHEDULED_FLIGHT_FARE WHERE scheduled_flight_id=@sf AND class_code='E'),170.00);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P03','b.p03@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Cat','Forfeit','1991-03-03','BP03CCCCC3');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP03CCCCCC',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CONFIRMED',@dep,@fare);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @req_cancel DATETIMEOFFSET(0)=DATEADD(MINUTE,-1439,@dep); /* 23h59m */
    CREATE TABLE #r3(ticket_id INT, outcome VARCHAR(10), total_value DECIMAL(10,2), credit_issued DECIMAL(10,2), forfeited_amount DECIMAL(10,2), credit_expiry_date DATE);
    INSERT INTO #r3 EXEC dbo.usp_CancelTicket @tid, @req_cancel;
    DECLARE @out VARCHAR(10), @fi DECIMAL(10,2), @exp DATE;
    SELECT @out=outcome, @fi=forfeited_amount, @exp=credit_expiry_date FROM #r3;
    DECLARE @ce_cnt INT=(SELECT COUNT(*) FROM dbo.CREDIT_ENTRY ce JOIN dbo.CREDIT_ACCOUNT ca ON ca.credit_account_id=ce.credit_account_id WHERE ca.customer_id=@c);
    IF @out='FORFEITED' AND @fi=@fare AND @exp IS NULL AND @ce_cnt=0
        PRINT CONCAT('PASS B_P03 23h59m FORFEITED expected=FORFEITED/no entry actual=',@out,'/ce=',@ce_cnt);
    ELSE
        PRINT CONCAT('FAIL B_P03 23h59m FORFEITED expected=FORFEITED actual=',@out,' fi=',@fi,' exp=',@exp,' ce=',@ce_cnt);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P03 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P04 — second cancellation reuses same CREDIT_ACCOUNT
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf1 INT, @sf2 INT;
    SELECT TOP 1 @sf1=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,2,@REQ) ORDER BY sf.departure_dt;
    SELECT TOP 1 @sf2=sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id
    WHERE f.airline_id=@mda AND sf.scheduled_flight_id<>@sf1 AND sf.departure_dt>=DATEADD(DAY,5,@REQ) ORDER BY sf.departure_dt;
    DECLARE @dep1 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf1);
    DECLARE @dep2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf2);
    DECLARE @fare1 DECIMAL(10,2)=200.00, @fare2 DECIMAL(10,2)=210.00;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P04','b.p04@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Dan','Reuse','1987-04-04','BP04DDDDD4');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP04AAAAAA',@c,@mda,'OW',@REQ);
    DECLARE @b1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b1,@p,1,@sf1,'E','ADT','CONFIRMED',@dep1,@fare1);
    DECLARE @t1 INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP04BBBBBB',@c,@mda,'OW',@REQ);
    DECLARE @b2 INT=SCOPE_IDENTITY();
    /* Different passenger needed if same pax same flights, but different flights OK with same pax */
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b2,@p,1,@sf2,'E','ADT','CONFIRMED',@dep2,@fare2);
    DECLARE @t2 INT=SCOPE_IDENTITY();
    CREATE TABLE #r4a(ticket_id INT, outcome VARCHAR(10), total_value DECIMAL(10,2), credit_issued DECIMAL(10,2), forfeited_amount DECIMAL(10,2), credit_expiry_date DATE);
    CREATE TABLE #r4b(ticket_id INT, outcome VARCHAR(10), total_value DECIMAL(10,2), credit_issued DECIMAL(10,2), forfeited_amount DECIMAL(10,2), credit_expiry_date DATE);
    INSERT INTO #r4a EXEC dbo.usp_CancelTicket @t1, @REQ;
    INSERT INTO #r4b EXEC dbo.usp_CancelTicket @t2, @REQ;
    DECLARE @acct_cnt INT=(SELECT COUNT(*) FROM dbo.CREDIT_ACCOUNT WHERE customer_id=@c);
    DECLARE @entry_cnt INT=(SELECT COUNT(*) FROM dbo.CREDIT_ENTRY ce JOIN dbo.CREDIT_ACCOUNT ca ON ca.credit_account_id=ce.credit_account_id WHERE ca.customer_id=@c);
    IF @acct_cnt=1 AND @entry_cnt=2
        PRINT CONCAT('PASS B_P04 reuse CREDIT_ACCOUNT expected=1 acct/2 entries actual=',@acct_cnt,'/',@entry_cnt);
    ELSE
        PRINT CONCAT('FAIL B_P04 reuse CREDIT_ACCOUNT expected=1/2 actual=',@acct_cnt,'/',@entry_cnt);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P04 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P05 — total includes extras, UM fee, reschedule fees
  RESCHEDULE_LOG must satisfy trg_RESCHEDULE_LOG_validate (same route/airline,
  fare on new flight, request ≥24h before old dep, chain via original_departure_dt).
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @um_fee DECIMAL(8,2)=(SELECT um_fee FROM dbo.AIRLINE WHERE airline_id=@mda);
    DECLARE @sf_old INT, @sf INT, @orig_dep DATETIMEOFFSET(0), @dep DATETIMEOFFSET(0);
    SELECT TOP (1)
        @sf_old = sf_old.scheduled_flight_id,
        @sf = sf_new.scheduled_flight_id,
        @orig_dep = sf_old.departure_dt,
        @dep = sf_new.departure_dt
    FROM dbo.SCHEDULED_FLIGHT AS sf_old
    INNER JOIN dbo.FLIGHT AS f_old ON f_old.flight_id = sf_old.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf_new ON sf_new.scheduled_flight_id <> sf_old.scheduled_flight_id
    INNER JOIN dbo.FLIGHT AS f_new ON f_new.flight_id = sf_new.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare_new
        ON fare_new.scheduled_flight_id = sf_new.scheduled_flight_id AND fare_new.class_code = 'E'
    WHERE f_old.airline_id = @mda
      AND f_new.airline_id = @mda
      AND f_old.origin_airport_code = f_new.origin_airport_code
      AND f_old.destination_airport_code = f_new.destination_airport_code
      AND sf_old.departure_dt >= DATEADD(DAY, 1, @REQ)
      AND sf_new.departure_dt > sf_old.departure_dt
      AND sf_new.departure_dt <= DATEADD(YEAR, 1, sf_old.departure_dt)
      AND DATEADD(DAY, -10, @REQ) <= DATEADD(HOUR, -24, sf_old.departure_dt)
    ORDER BY sf_old.departure_dt, sf_new.departure_dt;
    DECLARE @fare DECIMAL(10,2)=100.00;
    DECLARE @bag DECIMAL(8,2)=40.00;
    DECLARE @rfee DECIMAL(8,2)=50.00;
    DECLARE @rdiff DECIMAL(10,2)=25.00;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P05','b.p05@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Eve','Extras','2016-05-05','BP05EEEEE5'); /* age ~10 */
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP05EEEEEE',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,
        status_code,original_departure_dt,fare_paid,um_service_booked,um_fee_charged,extra_baggage_kg,extra_baggage_charge)
    VALUES(@b,@p,1,@sf,'E','CHD','RESCHEDULED',@orig_dep,@fare,1,@um_fee,10.0,@bag);
    DECLARE @tid INT=SCOPE_IDENTITY();
    INSERT INTO dbo.RESCHEDULE_LOG(ticket_id,old_scheduled_flight_id,new_scheduled_flight_id,requested_datetime,reschedule_fee,fare_difference_charged)
    VALUES(@tid,@sf_old,@sf,DATEADD(DAY,-10,@REQ),@rfee,@rdiff);
    DECLARE @expected DECIMAL(10,2)=@fare+@um_fee+@bag+@rfee+@rdiff;
    CREATE TABLE #r5(ticket_id INT, outcome VARCHAR(10), total_value DECIMAL(10,2), credit_issued DECIMAL(10,2), forfeited_amount DECIMAL(10,2), credit_expiry_date DATE);
    INSERT INTO #r5 EXEC dbo.usp_CancelTicket @tid, @REQ;
    DECLARE @tv DECIMAL(10,2)=(SELECT total_value FROM #r5);
    IF @tv=@expected
        PRINT CONCAT('PASS B_P05 total extras+UM+reschedule expected=',@expected,' actual=',@tv);
    ELSE
        PRINT CONCAT('FAIL B_P05 total extras+UM+reschedule expected=',@expected,' actual=',@tv);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P05 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P06 — already cancelled → 50202
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,2,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P06','b.p06@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Fay','Cancel','1992-06-06','BP06FFFFFF6');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP06FFFFFF',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CANCELLED',@dep,150.00);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        EXEC dbo.usp_CancelTicket @tid, @REQ;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
    END CATCH;
    IF @err=50202
        PRINT CONCAT('PASS B_P06 already cancelled expected=50202 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL B_P06 already cancelled expected=50202 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P06 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P07 — past flight → 50203
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt < @REQ ORDER BY sf.departure_dt DESC);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P07','b.p07@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Gus','Past','1985-07-07','BP07GGGGG7');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP07GGGGGG',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CONFIRMED',@dep,160.00);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        EXEC dbo.usp_CancelTicket @tid, @REQ;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
    END CATCH;
    IF @err=50203
        PRINT CONCAT('PASS B_P07 past flight expected=50203 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL B_P07 past flight expected=50203 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P07 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P08 — unknown ticket → 50201
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @err INT=0;
    BEGIN TRY
        EXEC dbo.usp_CancelTicket -999999, @REQ;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
    END CATCH;
    IF @err=50201
        PRINT CONCAT('PASS B_P08 unknown ticket expected=50201 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL B_P08 unknown ticket expected=50201 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P08 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P09 — adult cancelled while child stays without adult/UM → 50204
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,4,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P09','b.p09@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Hal','Adult','1980-01-01','BP09AAAAA9');
    DECLARE @pa INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Ivy','Child','2018-01-01','BP09CCCCC9'); /* ~8yo */
    DECLARE @pc INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP09ABCDEF',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pa,1,@sf,'E','ADT','CONFIRMED',@dep,200.00);
    DECLARE @ta INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid,um_service_booked,um_fee_charged)
    VALUES(@b,@pc,1,@sf,'E','CHD','CONFIRMED',@dep,150.00,0,0);
    DECLARE @err INT=0;
    BEGIN TRY
        EXEC dbo.usp_CancelTicket @ta, @REQ;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
    END CATCH;
    IF @err=50204
        PRINT CONCAT('PASS B_P09 child left unaccompanied expected=50204 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL B_P09 child left unaccompanied expected=50204 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P09 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P10 — adult with active lap infant → 50205
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,4,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P10','b.p10@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Jed','Adult','1982-08-08','BP10AAAA10');
    DECLARE @pa INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Kit','Infant','2025-06-01','BP10IIII10');
    DECLARE @pi INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP10ABCDEF',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pa,1,@sf,'E','ADT','CONFIRMED',@dep,220.00);
    DECLARE @ta INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,infant_seating,lap_adult_ticket_id,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@pi,1,@sf,'E','INF','LAP',@ta,'CONFIRMED',@dep,20.00);
    DECLARE @err INT=0;
    BEGIN TRY
        EXEC dbo.usp_CancelTicket @ta, @REQ;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
    END CATCH;
    IF @err=50205
        PRINT CONCAT('PASS B_P10 lap infant orphan expected=50205 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL B_P10 lap infant orphan expected=50205 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P10 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_P11 — zero-value ticket → 50206
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @mda INT=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf INT=(SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=@mda AND sf.departure_dt>=DATEADD(DAY,2,@REQ) ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('B P11','b.p11@test.example',@REQ);
    DECLARE @c INT=SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Leo','Zero','1993-09-09','BP11ZZZZ11');
    DECLARE @p INT=SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('BP11ZZZZZZ',@c,@mda,'OW',@REQ);
    DECLARE @b INT=SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b,@p,1,@sf,'E','ADT','CONFIRMED',@dep,0.00);
    DECLARE @tid INT=SCOPE_IDENTITY();
    DECLARE @err INT=0;
    BEGIN TRY
        EXEC dbo.usp_CancelTicket @tid, @REQ;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
    END CATCH;
    IF @err=50206
        PRINT CONCAT('PASS B_P11 zero-value ticket expected=50206 actual=',@err);
    ELSE
        PRINT CONCAT('FAIL B_P11 zero-value ticket expected=50206 actual=',@err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P11 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
