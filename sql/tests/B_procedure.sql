/*
================================================================================
  Member B — B_procedure.sql (demo)
  usp_CancelTicket: one success (CREDIT) + one reject (unknown ticket 50201).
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
  B_P01 — cancel 25h before → CREDIT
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
  B_P08 — unknown ticket rejected (50201)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @REQ DATETIMEOFFSET(0)='2026-11-24 12:00:00 +08:00';
    DECLARE @err INT=0;
    DECLARE @emsg NVARCHAR(4000)=N'';
    BEGIN TRY
        EXEC dbo.usp_CancelTicket -999999, @REQ;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER();
        SET @emsg=ERROR_MESSAGE();
    END CATCH;
    IF @err=50201
        PRINT CONCAT('PASS B_P08 unknown ticket expected=50201 actual=',@err,' ',@emsg);
    ELSE
        PRINT CONCAT('FAIL B_P08 unknown ticket expected=50201 actual=',@err,' ',@emsg);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_P08 unexpected ',ERROR_NUMBER(),' ',ERROR_MESSAGE());
END CATCH;
GO
