/*
================================================================================
  Member A — A_trigger.sql
  Raw INSERT/UPDATE tests for dbo.trg_TICKET_guard (bypass procedure).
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

/* A_T01 airline mismatch */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @csk_sf INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id WHERE f.airline_id=(SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK') AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    DECLARE @dep DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@csk_sf);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T01','a.t01@test.example',@REQ);
    DECLARE @c INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T','01','1990-01-01','AT01-P1XX');
    DECLARE @p INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT01BOOKX',@c,@mda,'OW',@REQ);
    DECLARE @b INT = SCOPE_IDENTITY();
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
        VALUES(@b,@p,1,@csk_sf,'E','ADT','CONFIRMED',@dep,100);
        PRINT 'FAIL A_T01 airline mismatch expected=50150 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50150 BEGIN PRINT 'PASS A_T01 airline mismatch expected=50150 actual=50150'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T01 expected=50150 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T01 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T02 seat capacity exceeded */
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
    IF @sf_full IS NULL
        THROW 50000, 'A_T02 setup: no sold-out CSK flight found', 1;
    DECLARE @dep2 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf_full);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T02','a.t02@test.example',@REQ);
    DECLARE @c2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('T','02','1990-01-01','AT02-P1XX');
    DECLARE @p2 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT02BOOKX',@c2,@csk,'OW',@REQ);
    DECLARE @b2 INT = SCOPE_IDENTITY();
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
        VALUES(@b2,@p2,1,@sf_full,'E','ADT','CONFIRMED',@dep2,100);
        PRINT 'FAIL A_T02 capacity expected=50151 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50151 BEGIN PRINT 'PASS A_T02 seat capacity expected=50151 actual=50151'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T02 expected=50151 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T02 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T03 passenger cap exceeded */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda3 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf3 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda3 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1) < (SELECT acc.seat_capacity-15 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id) ORDER BY sf.departure_dt);
    DECLARE @dep3 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf3);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T03','a.t03@test.example',@REQ);
    DECLARE @c3 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT03BOOKX',@c3,@mda3,'OW',@REQ);
    DECLARE @b3 INT = SCOPE_IDENTITY();
    DECLARE @i INT = 1;
    WHILE @i <= 10
    BEGIN
        INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Cap',CAST(@i AS VARCHAR(4)),'1990-01-01',CONCAT('AT03-PXXX',@i));
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
        VALUES(@b3,SCOPE_IDENTITY(),1,@sf3,'E','ADT','CONFIRMED',@dep3,100);
        SET @i += 1;
    END
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Cap','11','1990-01-01','AT03-P11X');
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
        VALUES(@b3,SCOPE_IDENTITY(),1,@sf3,'E','ADT','CONFIRMED',@dep3,100);
        PRINT 'FAIL A_T03 pax cap expected=50152 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50152 BEGIN PRINT 'PASS A_T03 passenger cap expected=50152 actual=50152'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T03 expected=50152 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T03 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T04 UM on airline without UM */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @eqw INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='EQW');
    DECLARE @sf4 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@eqw AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt);
    DECLARE @dep4 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf4);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T04','a.t04@test.example',@REQ);
    DECLARE @c4 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('UM','EQW','2018-06-01','AT04-P1XX');
    DECLARE @p4 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT04BOOKX',@c4,@eqw,'OW',@REQ);
    DECLARE @b4 INT = SCOPE_IDENTITY();
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid,um_service_booked,um_fee_charged)
        VALUES(@b4,@p4,1,@sf4,'E','CHD','CONFIRMED',@dep4,100,1,50);
        PRINT 'FAIL A_T04 UM not offered expected=50153 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50153 BEGIN PRINT 'PASS A_T04 UM not offered expected=50153 actual=50153'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T04 expected=50153 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T04 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T05 wheelchair not offered */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @csk5 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK');
    DECLARE @sf5 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@csk5 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1) < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id) ORDER BY sf.departure_dt);
    DECLARE @dep5 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf5);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T05','a.t05@test.example',@REQ);
    DECLARE @c5 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('WC','CSK','1990-01-01','AT05-P1XX');
    DECLARE @p5 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT05BOOKX',@c5,@csk5,'OW',@REQ);
    DECLARE @b5 INT = SCOPE_IDENTITY();
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid,wheelchair_requested)
        VALUES(@b5,@p5,1,@sf5,'E','ADT','CONFIRMED',@dep5,100,1);
        PRINT 'FAIL A_T05 wheelchair expected=50154 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50154 BEGIN PRINT 'PASS A_T05 wheelchair not offered expected=50154 actual=50154'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T05 expected=50154 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T05 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T06 meal not offered */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda6 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf6 INT, @fid6 INT;
    SELECT TOP 1 @sf6=sf.scheduled_flight_id, @fid6=f.flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda6 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' ORDER BY sf.departure_dt;
    DECLARE @dep6 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf6);
    DECLARE @bad_meal INT = (SELECT TOP 1 m.meal_id FROM dbo.MEAL m WHERE NOT EXISTS(SELECT 1 FROM dbo.FLIGHT_MEAL fm WHERE fm.flight_id=@fid6 AND fm.meal_id=m.meal_id));
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T06','a.t06@test.example',@REQ);
    DECLARE @c6 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Meal','Bad','1990-01-01','AT06-P1XX');
    DECLARE @p6 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT06BOOKX',@c6,@mda6,'OW',@REQ);
    DECLARE @b6 INT = SCOPE_IDENTITY();
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid,meal_id)
        VALUES(@b6,@p6,1,@sf6,'E','ADT','CONFIRMED',@dep6,100,@bad_meal);
        PRINT 'FAIL A_T06 meal expected=50155 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50155 BEGIN PRINT 'PASS A_T06 meal not offered expected=50155 actual=50155'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T06 expected=50155 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T06 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T07 child meal wrong age */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda7 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf7 INT, @fid7 INT, @cmeal INT;
    SELECT TOP 1 @sf7=sf.scheduled_flight_id, @fid7=f.flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda7 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND EXISTS(SELECT 1 FROM dbo.FLIGHT_MEAL fm JOIN dbo.MEAL m ON m.meal_id=fm.meal_id WHERE fm.flight_id=f.flight_id AND m.is_child_meal=1) ORDER BY sf.departure_dt;
    DECLARE @dep7 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf7);
    SELECT TOP 1 @cmeal=fm.meal_id FROM dbo.FLIGHT_MEAL fm JOIN dbo.MEAL m ON m.meal_id=fm.meal_id WHERE fm.flight_id=@fid7 AND m.is_child_meal=1;
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T07','a.t07@test.example',@REQ);
    DECLARE @c7 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Twelve','Meal','2014-06-01','AT07-P1XX');
    DECLARE @p7 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT07BOOKX',@c7,@mda7,'OW',@REQ);
    DECLARE @b7 INT = SCOPE_IDENTITY();
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid,meal_id,um_service_booked,um_fee_charged)
        VALUES(@b7,@p7,1,@sf7,'E','CHD','CONFIRMED',@dep7,100,@cmeal,1,85);
        PRINT 'FAIL A_T07 child meal age expected=50156 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50156 BEGIN PRINT 'PASS A_T07 child meal age expected=50156 actual=50156'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T07 expected=50156 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T07 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T08 lap adult link invalid (points to wrong segment / child) */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @mda8 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='MDA');
    DECLARE @sf8 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@mda8 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1) < (SELECT acc.seat_capacity-4 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id) ORDER BY sf.departure_dt);
    DECLARE @dep8 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf8);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T08','a.t08@test.example',@REQ);
    DECLARE @c8 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES
        ('Child','Link','2018-01-01','AT08-CHXX'),('Inf','Link','2026-01-01','AT08-INXX');
    DECLARE @ch8 INT=(SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AT08-CHXX');
    DECLARE @in8 INT=(SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number='AT08-INXX');
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT08BOOKX',@c8,@mda8,'OW',@REQ);
    DECLARE @b8 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid,um_service_booked,um_fee_charged)
    VALUES(@b8,@ch8,1,@sf8,'E','CHD','CONFIRMED',@dep8,100,1,85);
    DECLARE @ch_tix INT = SCOPE_IDENTITY();
    BEGIN TRY
        INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,infant_seating,lap_adult_ticket_id,status_code,original_departure_dt,fare_paid)
        VALUES(@b8,@in8,1,@sf8,'E','INF','LAP',@ch_tix,'CONFIRMED',@dep8,10);
        PRINT 'FAIL A_T08 lap link expected=50157 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50157 BEGIN PRINT 'PASS A_T08 lap adult link expected=50157 actual=50157'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T08 expected=50157 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T08 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

/* A_T09 UPDATE path: set wheelchair on CSK ticket */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @csk9 INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code='CSK');
    DECLARE @sf9 INT = (SELECT TOP 1 sf.scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT sf JOIN dbo.FLIGHT f ON f.flight_id=sf.flight_id JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id=sf.scheduled_flight_id AND fare.class_code='E' WHERE f.airline_id=@csk9 AND sf.departure_dt>='2026-12-01 00:00:00 +08:00' AND (SELECT COUNT(*) FROM dbo.TICKET t WHERE t.scheduled_flight_id=sf.scheduled_flight_id AND t.class_code='E' AND t.status_code IN ('CONFIRMED','RESCHEDULED') AND t.occupies_seat=1) < (SELECT acc.seat_capacity-2 FROM dbo.SCHEDULED_FLIGHT sf2 JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc ON acc.aircraft_code=sf2.aircraft_code AND acc.class_code='E' WHERE sf2.scheduled_flight_id=sf.scheduled_flight_id) ORDER BY sf.departure_dt);
    DECLARE @dep9 DATETIMEOFFSET(0)=(SELECT departure_dt FROM dbo.SCHEDULED_FLIGHT WHERE scheduled_flight_id=@sf9);
    INSERT INTO dbo.CUSTOMER(full_name,email,registered_at) VALUES('A T09','a.t09@test.example',@REQ);
    DECLARE @c9 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER(first_name,last_name,date_of_birth,passport_number) VALUES('Upd','WC','1990-01-01','AT09-P1XX');
    DECLARE @p9 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING(booking_ref,customer_id,airline_id,trip_type_code,booking_datetime) VALUES('AT09BOOKX',@c9,@csk9,'OW',@REQ);
    DECLARE @b9 INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET(booking_id,passenger_id,segment_no,scheduled_flight_id,class_code,age_category_code,status_code,original_departure_dt,fare_paid)
    VALUES(@b9,@p9,1,@sf9,'E','ADT','CONFIRMED',@dep9,100);
    DECLARE @tid9 INT = SCOPE_IDENTITY();
    BEGIN TRY
        UPDATE dbo.TICKET SET wheelchair_requested = 1 WHERE ticket_id = @tid9;
        PRINT 'FAIL A_T09 update wheelchair expected=50154 actual=success'; SET @fail+=1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()=50154 BEGIN PRINT 'PASS A_T09 UPDATE wheelchair expected=50154 actual=50154'; SET @pass+=1; END
        ELSE BEGIN PRINT CONCAT('FAIL A_T09 expected=50154 actual=',ERROR_NUMBER(),' ',ERROR_MESSAGE()); SET @fail+=1; END
    END CATCH
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; PRINT CONCAT('FAIL A_T09 setup ',ERROR_MESSAGE()); SET @fail+=1; END CATCH;

PRINT CONCAT('--- A_trigger summary pass=',@pass,' fail=',@fail,' ---');
GO
