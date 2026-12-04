/*
================================================================================
  TSI_DB — security/03_tests.sql
  Permission tests via EXECUTE AS USER … REVERT inside TRY/CATCH.
  Each mutating test uses a transaction that is rolled back.
  Prints one line per test: PASS|FAIL <id> <description> expected=<...> actual=<...>
  Error numbers: 229 object permission denied, 230 column permission denied,
                 262 statement permission denied.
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

DECLARE @pass INT = 0, @fail INT = 0;
DECLARE @REQ DATETIMEOFFSET(0) = '2026-11-24 12:00:00 +08:00';

/* Baseline counts — must match after all tests */
DECLARE @cnt_ticket INT = (SELECT COUNT(*) FROM dbo.TICKET);
DECLARE @cnt_booking INT = (SELECT COUNT(*) FROM dbo.BOOKING);
DECLARE @cnt_payment INT = (SELECT COUNT(*) FROM dbo.PAYMENT);
DECLARE @cnt_cancel INT = (SELECT COUNT(*) FROM dbo.CANCELLATION);
DECLARE @cnt_credit_usage INT = (SELECT COUNT(*) FROM dbo.CREDIT_USAGE);
DECLARE @cnt_reschedule INT = (SELECT COUNT(*) FROM dbo.RESCHEDULE_LOG);

PRINT CONCAT(N'BASELINE TICKET=', @cnt_ticket,
             N' BOOKING=', @cnt_booking,
             N' PAYMENT=', @cnt_payment,
             N' CANCELLATION=', @cnt_cancel,
             N' CREDIT_USAGE=', @cnt_credit_usage,
             N' RESCHEDULE_LOG=', @cnt_reschedule);

/* Shared fixture ids chosen by query (real rows) */
DECLARE @mda INT = (SELECT airline_id FROM dbo.AIRLINE WHERE airline_code = N'MDA');
DECLARE @cust INT = (SELECT TOP (1) customer_id FROM dbo.CUSTOMER ORDER BY customer_id);
DECLARE @pax INT = (
    SELECT TOP (1) passenger_id
    FROM dbo.PASSENGER
    WHERE date_of_birth <= '2000-01-01' AND date_of_birth >= '1970-01-01'
    ORDER BY passenger_id
);
DECLARE @sf_future INT = (
    SELECT TOP (1) sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
        ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = @mda
      AND sf.departure_dt >= '2026-12-01 00:00:00 +08:00'
      AND (
            SELECT COUNT(*)
            FROM dbo.TICKET AS t
            WHERE t.scheduled_flight_id = sf.scheduled_flight_id
              AND t.class_code = 'E'
              AND t.status_code IN (N'CONFIRMED', N'RESCHEDULED')
              AND t.occupies_seat = 1
          ) < (
            SELECT acc.seat_capacity - 5
            FROM dbo.SCHEDULED_FLIGHT AS sf2
            INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
                ON acc.aircraft_code = sf2.aircraft_code AND acc.class_code = 'E'
            WHERE sf2.scheduled_flight_id = sf.scheduled_flight_id
          )
    ORDER BY sf.departure_dt
);

PRINT CONCAT(N'FIXTURE cust=', @cust, N' pax=', @pax, N' sf=', @sf_future, N' mda=', @mda);

/*============================================================================
  ROLE MEMBERSHIP — not db_owner / not sysadmin
============================================================================*/

/* S_R01 agent not db_owner */
BEGIN TRY
    EXECUTE AS USER = N'tsi_reservation_agent';
    DECLARE @a_dbo INT = IS_MEMBER(N'db_owner');
    REVERT;
    IF @a_dbo = 0
    BEGIN PRINT N'PASS S_R01 agent not db_owner expected=0 actual=0'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_R01 agent not db_owner expected=0 actual=', @a_dbo); SET @fail += 1; END
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_R01 agent not db_owner expected=0 actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_R02 agent not sysadmin */
BEGIN TRY
    DECLARE @a_sa INT = IS_SRVROLEMEMBER(N'sysadmin', N'tsi_reservation_agent');
    IF ISNULL(@a_sa, 0) = 0
    BEGIN PRINT N'PASS S_R02 agent not sysadmin expected=0 actual=0'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_R02 agent not sysadmin expected=0 actual=', @a_sa); SET @fail += 1; END
END TRY
BEGIN CATCH
    PRINT CONCAT(N'FAIL S_R02 agent not sysadmin expected=0 actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_R03 ops not db_owner */
BEGIN TRY
    EXECUTE AS USER = N'tsi_ops_manager';
    DECLARE @o_dbo INT = IS_MEMBER(N'db_owner');
    REVERT;
    IF @o_dbo = 0
    BEGIN PRINT N'PASS S_R03 ops not db_owner expected=0 actual=0'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_R03 ops not db_owner expected=0 actual=', @o_dbo); SET @fail += 1; END
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_R03 ops not db_owner expected=0 actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_R04 ops not sysadmin */
BEGIN TRY
    DECLARE @o_sa INT = IS_SRVROLEMEMBER(N'sysadmin', N'tsi_ops_manager');
    IF ISNULL(@o_sa, 0) = 0
    BEGIN PRINT N'PASS S_R04 ops not sysadmin expected=0 actual=0'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_R04 ops not sysadmin expected=0 actual=', @o_sa); SET @fail += 1; END
END TRY
BEGIN CATCH
    PRINT CONCAT(N'FAIL S_R04 ops not sysadmin expected=0 actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_R05 analyst not db_owner */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    DECLARE @n_dbo INT = IS_MEMBER(N'db_owner');
    REVERT;
    IF @n_dbo = 0
    BEGIN PRINT N'PASS S_R05 analyst not db_owner expected=0 actual=0'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_R05 analyst not db_owner expected=0 actual=', @n_dbo); SET @fail += 1; END
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_R05 analyst not db_owner expected=0 actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_R06 analyst not sysadmin */
BEGIN TRY
    DECLARE @n_sa INT = IS_SRVROLEMEMBER(N'sysadmin', N'tsi_analyst');
    IF ISNULL(@n_sa, 0) = 0
    BEGIN PRINT N'PASS S_R06 analyst not sysadmin expected=0 actual=0'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_R06 analyst not sysadmin expected=0 actual=', @n_sa); SET @fail += 1; END
END TRY
BEGIN CATCH
    PRINT CONCAT(N'FAIL S_R06 analyst not sysadmin expected=0 actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/*============================================================================
  AGENT — allowed
============================================================================*/

/* S_A01 usp_CreateBooking (real customer/pax/future flight); rolled back */
BEGIN TRY
    BEGIN TRANSACTION;
    EXECUTE AS USER = N'tsi_reservation_agent';
    DECLARE @lines dbo.TicketLineType;
    INSERT INTO @lines VALUES (@pax, 1, @sf_future, 'E', NULL, NULL, NULL, 0, 0, 0);
    DECLARE @bid INT, @bref VARCHAR(10);
    EXEC dbo.usp_CreateBooking
        @cust, @mda, 'OW', @lines, 'CARD', 0, @REQ, @bid OUTPUT, @bref OUTPUT;
    REVERT;
    IF @bid IS NOT NULL AND @bref LIKE N'NB%'
    BEGIN PRINT CONCAT(N'PASS S_A01 agent CreateBooking expected=success actual=bref=', @bref); SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A01 agent CreateBooking expected=success actual=bid=', @bid, N' bref=', @bref); SET @fail += 1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT(N'FAIL S_A01 agent CreateBooking expected=success actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_A02 usp_CancelTicket on a fixture booking created in-tran then cancelled; rolled back */
BEGIN TRY
    BEGIN TRANSACTION;
    /* Build a cancellable ticket as dbo (agent has no table INSERT) */
    DECLARE @c_dep DATETIMEOFFSET(0), @c_fare DECIMAL(10,2), @c_old INT;
    SELECT TOP (1)
        @c_old = sf.scheduled_flight_id,
        @c_dep = sf.departure_dt,
        @c_fare = fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
        ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = @mda AND sf.departure_dt >= '2026-12-01'
    ORDER BY sf.departure_dt;

    INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
    VALUES (N'Sec Cancel', N'sec.cancel@test.example', @REQ);
    DECLARE @c_cust INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES (N'Sec', N'Cancel', '1990-01-01', N'SECCANCEL01');
    DECLARE @c_pax INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES (N'SECCANCEL1', @c_cust, @mda, N'OW', @REQ);
    DECLARE @c_b INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET (
        booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
        age_category_code, status_code, original_departure_dt, fare_paid
    )
    VALUES (@c_b, @c_pax, 1, @c_old, 'E', N'ADT', N'CONFIRMED', @c_dep, @c_fare);
    DECLARE @c_tid INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
    VALUES (@c_b, N'CARD', @c_fare, @REQ, N'BOOKING');

    DECLARE @c_req DATETIMEOFFSET(0) = DATEADD(HOUR, -48, @c_dep);
    EXECUTE AS USER = N'tsi_reservation_agent';
    EXEC dbo.usp_CancelTicket @ticket_id = @c_tid, @RequestDateTime = @c_req;
    DECLARE @c_status VARCHAR(12) = (SELECT status_code FROM dbo.TICKET WHERE ticket_id = @c_tid);
    REVERT;
    IF @c_status = N'CANCELLED'
    BEGIN PRINT N'PASS S_A02 agent CancelTicket expected=CANCELLED actual=CANCELLED'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A02 agent CancelTicket expected=CANCELLED actual=', @c_status); SET @fail += 1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT(N'FAIL S_A02 agent CancelTicket expected=CANCELLED actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_A03 usp_RescheduleTicket; rolled back */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @r_old INT, @r_new INT, @r_dep DATETIMEOFFSET(0), @r_fare DECIMAL(10,2);
    SELECT TOP (1)
        @r_old = sf.scheduled_flight_id,
        @r_dep = sf.departure_dt,
        @r_fare = fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
        ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = @mda
      AND f.origin_airport_code = 'SIN'
      AND f.destination_airport_code = 'BKK'
      AND sf.departure_dt >= '2026-12-01'
    ORDER BY sf.departure_dt;

    SELECT TOP (1) @r_new = sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
        ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = @mda
      AND f.origin_airport_code = 'SIN'
      AND f.destination_airport_code = 'BKK'
      AND sf.departure_dt >= DATEADD(DAY, 7, @r_dep)
      AND sf.scheduled_flight_id <> @r_old
      AND (
            SELECT COUNT(*)
            FROM dbo.TICKET AS t
            WHERE t.scheduled_flight_id = sf.scheduled_flight_id
              AND t.class_code = 'E'
              AND t.status_code IN (N'CONFIRMED', N'RESCHEDULED')
              AND t.occupies_seat = 1
          ) < (
            SELECT acc.seat_capacity
            FROM dbo.SCHEDULED_FLIGHT AS sf2
            INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
                ON acc.aircraft_code = sf2.aircraft_code AND acc.class_code = 'E'
            WHERE sf2.scheduled_flight_id = sf.scheduled_flight_id
          )
    ORDER BY sf.departure_dt;

    INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
    VALUES (N'Sec Resched', N'sec.resched@test.example', @REQ);
    DECLARE @r_cust INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES (N'Sec', N'Resched', '1991-02-02', N'SECRESCH01');
    DECLARE @r_pax INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES (N'SECRESCH01', @r_cust, @mda, N'OW', @REQ);
    DECLARE @r_b INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET (
        booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
        age_category_code, status_code, original_departure_dt, fare_paid
    )
    VALUES (@r_b, @r_pax, 1, @r_old, 'E', N'ADT', N'CONFIRMED', @r_dep, @r_fare);
    DECLARE @r_tid INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
    VALUES (@r_b, N'CARD', @r_fare, @REQ, N'BOOKING');

    DECLARE @r_req DATETIMEOFFSET(0) = DATEADD(HOUR, -30, @r_dep);
    EXECUTE AS USER = N'tsi_reservation_agent';
    EXEC dbo.usp_RescheduleTicket
        @ticket_id = @r_tid,
        @new_scheduled_flight_id = @r_new,
        @payment_method_code = N'CARD',
        @RequestDateTime = @r_req;
    DECLARE @r_status VARCHAR(12) = (SELECT status_code FROM dbo.TICKET WHERE ticket_id = @r_tid);
    DECLARE @r_sf INT = (SELECT scheduled_flight_id FROM dbo.TICKET WHERE ticket_id = @r_tid);
    REVERT;
    IF @r_status = N'RESCHEDULED' AND @r_sf = @r_new
    BEGIN PRINT N'PASS S_A03 agent RescheduleTicket expected=RESCHEDULED actual=RESCHEDULED'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A03 agent RescheduleTicket expected=RESCHEDULED actual=', @r_status, N' sf=', @r_sf); SET @fail += 1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT(N'FAIL S_A03 agent RescheduleTicket expected=RESCHEDULED actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_A04 agent SELECT FLIGHT */
BEGIN TRY
    EXECUTE AS USER = N'tsi_reservation_agent';
    DECLARE @flight_cnt INT = (SELECT COUNT(*) FROM dbo.FLIGHT);
    REVERT;
    IF @flight_cnt > 0
    BEGIN PRINT CONCAT(N'PASS S_A04 agent SELECT FLIGHT expected=>0 actual=', @flight_cnt); SET @pass += 1; END
    ELSE BEGIN PRINT N'FAIL S_A04 agent SELECT FLIGHT expected=>0 actual=0'; SET @fail += 1; END
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_A04 agent SELECT FLIGHT expected=success actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/*============================================================================
  AGENT — denied
============================================================================*/

/* S_A05 cannot INSERT TICKET (229) */
BEGIN TRY
    BEGIN TRANSACTION;
    EXECUTE AS USER = N'tsi_reservation_agent';
    INSERT INTO dbo.TICKET (
        booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
        age_category_code, status_code, original_departure_dt, fare_paid
    )
    VALUES (1, @pax, 99, @sf_future, 'E', N'ADT', N'CONFIRMED', @REQ, 1.00);
    REVERT;
    ROLLBACK TRANSACTION;
    PRINT N'FAIL S_A05 agent INSERT TICKET expected=229 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_a05 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @e_a05 = 229
    BEGIN PRINT N'PASS S_A05 agent INSERT TICKET expected=229 actual=229'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A05 agent INSERT TICKET expected=229 actual=', @e_a05); SET @fail += 1; END
END CATCH;

/* S_A06 cannot UPDATE BOOKING (229) */
BEGIN TRY
    BEGIN TRANSACTION;
    EXECUTE AS USER = N'tsi_reservation_agent';
    UPDATE dbo.BOOKING SET trip_type_code = trip_type_code WHERE 1 = 0;
    /* force a real permission check with a matching row */
    UPDATE TOP (1) dbo.BOOKING SET trip_type_code = trip_type_code;
    REVERT;
    ROLLBACK TRANSACTION;
    PRINT N'FAIL S_A06 agent UPDATE BOOKING expected=229 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_a06 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @e_a06 = 229
    BEGIN PRINT N'PASS S_A06 agent UPDATE BOOKING expected=229 actual=229'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A06 agent UPDATE BOOKING expected=229 actual=', @e_a06); SET @fail += 1; END
END CATCH;

/* S_A07 cannot DELETE PAYMENT (229) */
BEGIN TRY
    BEGIN TRANSACTION;
    EXECUTE AS USER = N'tsi_reservation_agent';
    DELETE TOP (1) FROM dbo.PAYMENT;
    REVERT;
    ROLLBACK TRANSACTION;
    PRINT N'FAIL S_A07 agent DELETE PAYMENT expected=229 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_a07 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @e_a07 = 229
    BEGIN PRINT N'PASS S_A07 agent DELETE PAYMENT expected=229 actual=229'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A07 agent DELETE PAYMENT expected=229 actual=', @e_a07); SET @fail += 1; END
END CATCH;

/* S_A08 cannot CREATE TABLE (262) */
BEGIN TRY
    EXECUTE AS USER = N'tsi_reservation_agent';
    EXEC (N'CREATE TABLE dbo.sec_agent_should_fail (id INT NOT NULL);');
    REVERT;
    PRINT N'FAIL S_A08 agent CREATE TABLE expected=262 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_a08 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @e_a08 = 262
    BEGIN PRINT N'PASS S_A08 agent CREATE TABLE expected=262 actual=262'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A08 agent CREATE TABLE expected=262 actual=', @e_a08); SET @fail += 1; END
END CATCH;

/* S_A09 cannot ALTER TABLE.
   CREATE TABLE correctly returns 262 (statement permission denied).
   ALTER TABLE on an existing object returns 1088 when the caller lacks
   ALTER permission ("Cannot find the object … or you do not have permissions").
   Both numbers prove the DDL was denied; accept 262 or 1088. */
BEGIN TRY
    EXECUTE AS USER = N'tsi_reservation_agent';
    EXEC (N'ALTER TABLE dbo.FLIGHT ADD sec_agent_col INT NULL;');
    REVERT;
    PRINT N'FAIL S_A09 agent ALTER TABLE expected=262|1088 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_a09 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @e_a09 IN (262, 1088)
    BEGIN PRINT CONCAT(N'PASS S_A09 agent ALTER TABLE expected=262|1088 actual=', @e_a09); SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_A09 agent ALTER TABLE expected=262|1088 actual=', @e_a09); SET @fail += 1; END
END CATCH;

/*============================================================================
  OPS MANAGER
============================================================================*/

/* S_O01 UPDATE SCHEDULED_FLIGHT_FARE then rollback */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fare_sf INT = (
        SELECT TOP (1) scheduled_flight_id
        FROM dbo.SCHEDULED_FLIGHT_FARE
        WHERE class_code = 'E'
        ORDER BY scheduled_flight_id
    );
    DECLARE @fare_before DECIMAL(10,2) = (
        SELECT base_adult_fare
        FROM dbo.SCHEDULED_FLIGHT_FARE
        WHERE scheduled_flight_id = @fare_sf AND class_code = 'E'
    );
    EXECUTE AS USER = N'tsi_ops_manager';
    UPDATE dbo.SCHEDULED_FLIGHT_FARE
    SET base_adult_fare = base_adult_fare + 1.00
    WHERE scheduled_flight_id = @fare_sf AND class_code = 'E';
    DECLARE @fare_after DECIMAL(10,2) = (
        SELECT base_adult_fare
        FROM dbo.SCHEDULED_FLIGHT_FARE
        WHERE scheduled_flight_id = @fare_sf AND class_code = 'E'
    );
    REVERT;
    IF @fare_after = @fare_before + 1.00
    BEGIN PRINT N'PASS S_O01 ops UPDATE SCHEDULED_FLIGHT_FARE expected=updated actual=updated'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_O01 ops UPDATE SCHEDULED_FLIGHT_FARE expected=', @fare_before + 1, N' actual=', @fare_after); SET @fail += 1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT(N'FAIL S_O01 ops UPDATE SCHEDULED_FLIGHT_FARE expected=success actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_O02 cannot DELETE SCHEDULED_FLIGHT (229) */
BEGIN TRY
    BEGIN TRANSACTION;
    EXECUTE AS USER = N'tsi_ops_manager';
    DELETE TOP (1) FROM dbo.SCHEDULED_FLIGHT;
    REVERT;
    ROLLBACK TRANSACTION;
    PRINT N'FAIL S_O02 ops DELETE SCHEDULED_FLIGHT expected=229 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_o02 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @e_o02 = 229
    BEGIN PRINT N'PASS S_O02 ops DELETE SCHEDULED_FLIGHT expected=229 actual=229'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_O02 ops DELETE SCHEDULED_FLIGHT expected=229 actual=', @e_o02); SET @fail += 1; END
END CATCH;

/* S_O03 cannot UPDATE TICKET directly (229) */
BEGIN TRY
    BEGIN TRANSACTION;
    EXECUTE AS USER = N'tsi_ops_manager';
    UPDATE TOP (1) dbo.TICKET SET fare_paid = fare_paid;
    REVERT;
    ROLLBACK TRANSACTION;
    PRINT N'FAIL S_O03 ops UPDATE TICKET expected=229 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_o03 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @e_o03 = 229
    BEGIN PRINT N'PASS S_O03 ops UPDATE TICKET expected=229 actual=229'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_O03 ops UPDATE TICKET expected=229 actual=', @e_o03); SET @fail += 1; END
END CATCH;

/* S_O04 ops can run usp_CancelTicket (fixture + rollback) */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @o_dep DATETIMEOFFSET(0), @o_fare DECIMAL(10,2), @o_sf INT;
    SELECT TOP (1)
        @o_sf = sf.scheduled_flight_id,
        @o_dep = sf.departure_dt,
        @o_fare = fare.base_adult_fare
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS fare
        ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = 'E'
    WHERE f.airline_id = @mda AND sf.departure_dt >= '2026-12-15'
    ORDER BY sf.departure_dt;

    INSERT INTO dbo.CUSTOMER (full_name, email, registered_at)
    VALUES (N'Sec OpsCancel', N'sec.opscancel@test.example', @REQ);
    DECLARE @o_cust INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES (N'Ops', N'Cancel', '1988-03-03', N'SECOPSCAN01');
    DECLARE @o_pax INT = SCOPE_IDENTITY();
    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES (N'SECOPSCAN1', @o_cust, @mda, N'OW', @REQ);
    DECLARE @o_b INT = SCOPE_IDENTITY();
    INSERT INTO dbo.TICKET (
        booking_id, passenger_id, segment_no, scheduled_flight_id, class_code,
        age_category_code, status_code, original_departure_dt, fare_paid
    )
    VALUES (@o_b, @o_pax, 1, @o_sf, 'E', N'ADT', N'CONFIRMED', @o_dep, @o_fare);
    DECLARE @o_tid INT = SCOPE_IDENTITY();
    INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
    VALUES (@o_b, N'CARD', @o_fare, @REQ, N'BOOKING');

    DECLARE @o_req DATETIMEOFFSET(0) = DATEADD(HOUR, -48, @o_dep);
    EXECUTE AS USER = N'tsi_ops_manager';
    EXEC dbo.usp_CancelTicket @ticket_id = @o_tid, @RequestDateTime = @o_req;
    DECLARE @o_status VARCHAR(12) = (SELECT status_code FROM dbo.TICKET WHERE ticket_id = @o_tid);
    REVERT;
    IF @o_status = N'CANCELLED'
    BEGIN PRINT N'PASS S_O04 ops CancelTicket expected=CANCELLED actual=CANCELLED'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_O04 ops CancelTicket expected=CANCELLED actual=', @o_status); SET @fail += 1; END
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT(N'FAIL S_O04 ops CancelTicket expected=CANCELLED actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/*============================================================================
  ANALYST
============================================================================*/

/* S_N01 SELECT AIRLINE */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    DECLARE @al_cnt INT = (SELECT COUNT(*) FROM dbo.AIRLINE);
    REVERT;
    IF @al_cnt > 0
    BEGIN PRINT CONCAT(N'PASS S_N01 analyst SELECT AIRLINE expected=>0 actual=', @al_cnt); SET @pass += 1; END
    ELSE BEGIN PRINT N'FAIL S_N01 analyst SELECT AIRLINE expected=>0 actual=0'; SET @fail += 1; END
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_N01 analyst SELECT AIRLINE expected=success actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_N02 SELECT TICKET */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    DECLARE @tk_cnt INT = (SELECT COUNT(*) FROM dbo.TICKET);
    REVERT;
    IF @tk_cnt > 0
    BEGIN PRINT CONCAT(N'PASS S_N02 analyst SELECT TICKET expected=>0 actual=', @tk_cnt); SET @pass += 1; END
    ELSE BEGIN PRINT N'FAIL S_N02 analyst SELECT TICKET expected=>0 actual=0'; SET @fail += 1; END
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_N02 analyst SELECT TICKET expected=success actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_N03 SELECT CUSTOMER(full_name) allowed */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    DECLARE @nm VARCHAR(80) = (SELECT TOP (1) full_name FROM dbo.CUSTOMER ORDER BY customer_id);
    REVERT;
    IF @nm IS NOT NULL
    BEGIN PRINT CONCAT(N'PASS S_N03 analyst SELECT CUSTOMER.full_name expected=ok actual=', @nm); SET @pass += 1; END
    ELSE BEGIN PRINT N'FAIL S_N03 analyst SELECT CUSTOMER.full_name expected=ok actual=NULL'; SET @fail += 1; END
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_N03 analyst SELECT CUSTOMER.full_name expected=ok actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/* S_N04 DENY CUSTOMER(email) → 230 */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    DECLARE @em VARCHAR(100) = (SELECT TOP (1) email FROM dbo.CUSTOMER ORDER BY customer_id);
    REVERT;
    PRINT CONCAT(N'FAIL S_N04 analyst SELECT CUSTOMER.email expected=230 actual=allowed value=', @em);
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_n04 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @e_n04 = 230
    BEGIN PRINT N'PASS S_N04 analyst SELECT CUSTOMER.email expected=230 actual=230'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_N04 analyst SELECT CUSTOMER.email expected=230 actual=', @e_n04); SET @fail += 1; END
END CATCH;

/* S_N05 DENY PASSENGER(passport_number) → 230 */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    DECLARE @pp VARCHAR(20) = (SELECT TOP (1) passport_number FROM dbo.PASSENGER ORDER BY passenger_id);
    REVERT;
    PRINT CONCAT(N'FAIL S_N05 analyst SELECT PASSENGER.passport_number expected=230 actual=allowed value=', @pp);
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_n05 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @e_n05 = 230
    BEGIN PRINT N'PASS S_N05 analyst SELECT PASSENGER.passport_number expected=230 actual=230'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_N05 analyst SELECT PASSENGER.passport_number expected=230 actual=', @e_n05); SET @fail += 1; END
END CATCH;

/* S_N06 cannot EXECUTE usp_CancelTicket (229) */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    EXEC dbo.usp_CancelTicket @ticket_id = 1, @RequestDateTime = @REQ;
    REVERT;
    PRINT N'FAIL S_N06 analyst EXEC CancelTicket expected=229 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_n06 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @e_n06 = 229
    BEGIN PRINT N'PASS S_N06 analyst EXEC CancelTicket expected=229 actual=229'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_N06 analyst EXEC CancelTicket expected=229 actual=', @e_n06); SET @fail += 1; END
END CATCH;

/* S_N07 cannot INSERT anywhere (229) — try AIRLINE */
BEGIN TRY
    BEGIN TRANSACTION;
    EXECUTE AS USER = N'tsi_analyst';
    INSERT INTO dbo.AIRLINE (
        airline_code, airline_name, child_fare_pct, senior_fare_pct,
        infant_lap_fare_pct, extra_baggage_price_per_kg
    )
    VALUES (N'ZZZ', N'Should Fail Air', 50, 50, 10, 1.00);
    REVERT;
    ROLLBACK TRANSACTION;
    PRINT N'FAIL S_N07 analyst INSERT AIRLINE expected=229 actual=allowed';
    SET @fail += 1;
END TRY
BEGIN CATCH
    DECLARE @e_n07 INT = ERROR_NUMBER();
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF @e_n07 = 229
    BEGIN PRINT N'PASS S_N07 analyst INSERT AIRLINE expected=229 actual=229'; SET @pass += 1; END
    ELSE BEGIN PRINT CONCAT(N'FAIL S_N07 analyst INSERT AIRLINE expected=229 actual=', @e_n07); SET @fail += 1; END
END CATCH;

/* S_N08 SELECT indexed view */
BEGIN TRY
    EXECUTE AS USER = N'tsi_analyst';
    DECLARE @vw_cnt INT = (SELECT COUNT(*) FROM dbo.vw_CreditEntryUsage WITH (NOEXPAND));
    REVERT;
    PRINT CONCAT(N'PASS S_N08 analyst SELECT vw_CreditEntryUsage expected=ok actual=rows=', @vw_cnt);
    SET @pass += 1;
END TRY
BEGIN CATCH
    BEGIN TRY REVERT; END TRY BEGIN CATCH END CATCH;
    PRINT CONCAT(N'FAIL S_N08 analyst SELECT vw_CreditEntryUsage expected=ok actual=', ERROR_NUMBER(), N' ', ERROR_MESSAGE());
    SET @fail += 1;
END CATCH;

/*============================================================================
  DATA UNCHANGED
============================================================================*/
DECLARE @cnt_ticket2 INT = (SELECT COUNT(*) FROM dbo.TICKET);
DECLARE @cnt_booking2 INT = (SELECT COUNT(*) FROM dbo.BOOKING);
DECLARE @cnt_payment2 INT = (SELECT COUNT(*) FROM dbo.PAYMENT);
DECLARE @cnt_cancel2 INT = (SELECT COUNT(*) FROM dbo.CANCELLATION);
DECLARE @cnt_credit_usage2 INT = (SELECT COUNT(*) FROM dbo.CREDIT_USAGE);
DECLARE @cnt_reschedule2 INT = (SELECT COUNT(*) FROM dbo.RESCHEDULE_LOG);

IF @cnt_ticket2 = @cnt_ticket
    AND @cnt_booking2 = @cnt_booking
    AND @cnt_payment2 = @cnt_payment
    AND @cnt_cancel2 = @cnt_cancel
    AND @cnt_credit_usage2 = @cnt_credit_usage
    AND @cnt_reschedule2 = @cnt_reschedule
BEGIN
    PRINT N'PASS S_Z01 row counts unchanged expected=match actual=match';
    SET @pass += 1;
END
ELSE
BEGIN
    PRINT CONCAT(
        N'FAIL S_Z01 row counts unchanged expected=match actual=TICKET=', @cnt_ticket2,
        N' BOOKING=', @cnt_booking2,
        N' PAYMENT=', @cnt_payment2,
        N' CANCELLATION=', @cnt_cancel2,
        N' CREDIT_USAGE=', @cnt_credit_usage2,
        N' RESCHEDULE_LOG=', @cnt_reschedule2
    );
    SET @fail += 1;
END;

PRINT CONCAT(N'=== SECURITY TESTS SUMMARY PASS=', @pass, N' FAIL=', @fail, N' ===');
GO
