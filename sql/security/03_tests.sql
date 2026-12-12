/*
================================================================================
  TSI_DB — security/03_tests.sql
  Lean least-privilege checks via EXECUTE AS USER … REVERT.
  Mutating tests run inside a transaction that is rolled back.

  Cases kept (report / demo story):
    S_R01  agent not db_owner
    S_A01  agent EXEC usp_CreateBooking allowed
    S_A05  agent INSERT TICKET denied (229)
    S_A08  agent CREATE TABLE denied (262)
    S_O01  ops UPDATE SCHEDULED_FLIGHT_FARE allowed
    S_O03  ops UPDATE TICKET denied (229)
    S_N04  analyst SELECT CUSTOMER.email denied (230)
    S_N06  analyst EXEC usp_CancelTicket denied (229)
    S_N08  analyst SELECT vw_CreditEntryUsage allowed
    S_Z01  row counts unchanged after rollbacks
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
  ROLE — not elevated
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

/*============================================================================
  AGENT — allowed via procedure; denied table DML / DDL
============================================================================*/

/* S_A01 usp_CreateBooking; rolled back */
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

/*============================================================================
  OPS MANAGER — fare DML allowed; ticket DML denied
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

/*============================================================================
  ANALYST — column deny, no EXEC, can read indexed view
============================================================================*/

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
