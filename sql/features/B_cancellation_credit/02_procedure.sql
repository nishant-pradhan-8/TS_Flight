/*
================================================================================
  Member B — 02_procedure.sql
  Object: dbo.usp_CancelTicket

  Purpose:
    Cancel one active ticket under the 24-hour rule. Issue travel credit or
    forfeit the full ticket value. Never cash-refund. Create CREDIT_ACCOUNT /
    CREDIT_ENTRY when credit is issued.

  Business rules enforced:
    - Ticket must exist and be active (CONFIRMED/RESCHEDULED)
    - Current flight departure must be AFTER request time
    - Refuse if cancel would leave age<=12 on same booking+segment with no
      accompanying adult and no UM
    - Refuse if an active lap infant is linked to this adult ticket
      (message: cancel the infant first)
    - 24-hour rule: departure - request >= 24:00:00 → CREDIT; else FORFEITED
    - Total value = fare_paid + um_fee_charged + extra_baggage_charge
      + SUM(reschedule_fee + fare_difference_charged)
    - Reject total_value = 0
    - Effects in one transaction; UPDLOCK/HOLDLOCK on ticket then credit rows
      in ascending key order

  Parameters:
    @ticket_id INT
    @RequestDateTime DATETIMEOFFSET(0) = NULL  -- ISNULL(..., SYSDATETIMEOFFSET())

  Result set (one row):
    ticket_id, outcome ('CREDIT'|'FORFEITED'), total_value, credit_issued,
    forfeited_amount, credit_expiry_date (NULL when forfeited)

  Error codes (50201+):
    50201 TICKET_NOT_FOUND
    50202 TICKET_NOT_ACTIVE
    50203 DEPARTURE_NOT_AFTER_REQUEST
    50204 CHILD_LEFT_UNACCOMPANIED
    50205 LAP_INFANT_MUST_CANCEL_FIRST
    50206 ZERO_VALUE_TICKET

  How to explain in a presentation:
    1. Lock the ticket first, compute total + 24h outcome, then write cancel.
    2. Child / lap-infant guards run before any permanent write.
    3. Credit account insert is race-safe via UQ_CREDIT_ACCOUNT_customer_id.
    4. Exactly 24 hours uses DATEADD(HOUR,24) and counts as CREDIT.
    5. No PAYMENT rows — credit only, never cash refund.

  Tests: sql/tests/B_procedure.sql
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CancelTicket
    @ticket_id        INT,
    @RequestDateTime  DATETIMEOFFSET(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ARITHABORT ON;
    SET ANSI_WARNINGS ON;
    SET ANSI_PADDING ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;

    DECLARE @req DATETIMEOFFSET(0) = ISNULL(@RequestDateTime, SYSDATETIMEOFFSET());
    DECLARE @req_date DATE = CAST(@req AS DATE);
    DECLARE @opened_tran BIT = 0;

    DECLARE @booking_id INT;
    DECLARE @customer_id INT;
    DECLARE @passenger_id INT;
    DECLARE @segment_no TINYINT;
    DECLARE @status_code VARCHAR(12);
    DECLARE @scheduled_flight_id INT;
    DECLARE @departure_dt DATETIMEOFFSET(0);
    DECLARE @fare_paid DECIMAL(10,2);
    DECLARE @um_fee_charged DECIMAL(8,2);
    DECLARE @extra_baggage_charge DECIMAL(8,2);
    DECLARE @reschedule_total DECIMAL(12,2);
    DECLARE @total_value DECIMAL(12,2);
    DECLARE @outcome VARCHAR(10);
    DECLARE @credit_issued DECIMAL(10,2);
    DECLARE @forfeited_amount DECIMAL(10,2);
    DECLARE @credit_expiry_date DATE = NULL;
    DECLARE @cancellation_id INT;
    DECLARE @credit_account_id INT;
    DECLARE @credit_entry_id INT;
    DECLARE @airline_offers_um BIT;

    BEGIN TRY
        IF @@TRANCOUNT = 0
        BEGIN
            BEGIN TRANSACTION;
            SET @opened_tran = 1;
        END;

        /* Lock ticket row first (ascending key = ticket_id) */
        SELECT
            @booking_id = t.booking_id,
            @passenger_id = t.passenger_id,
            @segment_no = t.segment_no,
            @status_code = t.status_code,
            @scheduled_flight_id = t.scheduled_flight_id,
            @fare_paid = t.fare_paid,
            @um_fee_charged = t.um_fee_charged,
            @extra_baggage_charge = t.extra_baggage_charge,
            @departure_dt = sf.departure_dt,
            @customer_id = b.customer_id,
            @airline_offers_um = al.offers_um_service
        FROM dbo.TICKET AS t WITH (UPDLOCK, HOLDLOCK)
        INNER JOIN dbo.SCHEDULED_FLIGHT AS sf WITH (UPDLOCK, HOLDLOCK)
            ON sf.scheduled_flight_id = t.scheduled_flight_id
        INNER JOIN dbo.BOOKING AS b WITH (UPDLOCK, HOLDLOCK)
            ON b.booking_id = t.booking_id
        INNER JOIN dbo.AIRLINE AS al
            ON al.airline_id = b.airline_id
        WHERE t.ticket_id = @ticket_id;

        IF @booking_id IS NULL
            THROW 50201, 'TICKET_NOT_FOUND: ticket_id not found', 1;

        IF @status_code NOT IN ('CONFIRMED', 'RESCHEDULED')
            THROW 50202, 'TICKET_NOT_ACTIVE: only CONFIRMED/RESCHEDULED tickets can be cancelled', 1;

        IF @departure_dt <= @req
            THROW 50203, 'DEPARTURE_NOT_AFTER_REQUEST: current flight has already departed (or departs at request time)', 1;

        /* Lap infant linked to this adult ticket — cancel infant first */
        IF EXISTS (
            SELECT 1
            FROM dbo.TICKET AS infant WITH (UPDLOCK, HOLDLOCK)
            WHERE infant.lap_adult_ticket_id = @ticket_id
              AND infant.status_code IN ('CONFIRMED', 'RESCHEDULED')
        )
            THROW 50205, 'LAP_INFANT_MUST_CANCEL_FIRST: cancel the linked lap infant ticket before cancelling this adult ticket', 1;

        /*
          After this cancel, any remaining active passenger aged <= 12 on the
          same booking + segment must still have an accompanying adult
          (different passenger, age >= 18, active) OR UM booked (and airline
          offers UM). Age uses contract formula on this segment's departure date.
        */
        IF EXISTS (
            SELECT 1
            FROM dbo.TICKET AS child_t WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN dbo.PASSENGER AS child_p
                ON child_p.passenger_id = child_t.passenger_id
            CROSS APPLY (
                SELECT
                    DATEDIFF(YEAR, child_p.date_of_birth, CAST(@departure_dt AS DATE))
                    - CASE
                          WHEN DATEADD(
                                   YEAR,
                                   DATEDIFF(YEAR, child_p.date_of_birth, CAST(@departure_dt AS DATE)),
                                   child_p.date_of_birth
                               ) > CAST(@departure_dt AS DATE)
                          THEN 1 ELSE 0
                      END AS age
            ) AS child_age
            WHERE child_t.booking_id = @booking_id
              AND child_t.segment_no = @segment_no
              AND child_t.ticket_id <> @ticket_id
              AND child_t.status_code IN ('CONFIRMED', 'RESCHEDULED')
              AND child_age.age <= 12
              AND NOT (
                    child_t.um_service_booked = 1
                    AND @airline_offers_um = 1
                  )
              AND NOT EXISTS (
                    SELECT 1
                    FROM dbo.TICKET AS adult_t
                    INNER JOIN dbo.PASSENGER AS adult_p
                        ON adult_p.passenger_id = adult_t.passenger_id
                    CROSS APPLY (
                        SELECT
                            DATEDIFF(YEAR, adult_p.date_of_birth, CAST(@departure_dt AS DATE))
                            - CASE
                                  WHEN DATEADD(
                                           YEAR,
                                           DATEDIFF(YEAR, adult_p.date_of_birth, CAST(@departure_dt AS DATE)),
                                           adult_p.date_of_birth
                                       ) > CAST(@departure_dt AS DATE)
                                  THEN 1 ELSE 0
                              END AS age
                    ) AS adult_age
                    WHERE adult_t.booking_id = @booking_id
                      AND adult_t.segment_no = @segment_no
                      AND adult_t.ticket_id <> @ticket_id
                      AND adult_t.passenger_id <> child_t.passenger_id
                      AND adult_t.status_code IN ('CONFIRMED', 'RESCHEDULED')
                      AND adult_age.age >= 18
                )
        )
            THROW 50204, 'CHILD_LEFT_UNACCOMPANIED: cancellation would leave a passenger aged <= 12 without accompanying adult or UM', 1;

        SELECT
            @reschedule_total = ISNULL(SUM(r.reschedule_fee + r.fare_difference_charged), 0)
        FROM dbo.RESCHEDULE_LOG AS r
        WHERE r.ticket_id = @ticket_id;

        SET @total_value =
            CAST(@fare_paid AS DECIMAL(12,2))
            + CAST(@um_fee_charged AS DECIMAL(12,2))
            + CAST(@extra_baggage_charge AS DECIMAL(12,2))
            + CAST(@reschedule_total AS DECIMAL(12,2));

        IF @total_value = 0
            THROW 50206, 'ZERO_VALUE_TICKET: ticket total value is 0; cannot cancel', 1;

        /* Exactly 24:00:00 = credit (departure >= request + 24 hours) */
        IF @departure_dt >= DATEADD(HOUR, 24, @req)
        BEGIN
            SET @outcome = 'CREDIT';
            SET @credit_issued = CAST(@total_value AS DECIMAL(10,2));
            SET @forfeited_amount = 0;
        END
        ELSE
        BEGIN
            SET @outcome = 'FORFEITED';
            SET @credit_issued = 0;
            SET @forfeited_amount = CAST(@total_value AS DECIMAL(10,2));
        END;

        INSERT INTO dbo.CANCELLATION
            (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
        VALUES
            (@ticket_id, @req, @credit_issued, @forfeited_amount);

        SET @cancellation_id = SCOPE_IDENTITY();

        UPDATE dbo.TICKET
        SET status_code = 'CANCELLED'
        WHERE ticket_id = @ticket_id;

        IF @outcome = 'CREDIT'
        BEGIN
            /* Race-safe account create via unique key on customer_id */
            SELECT @credit_account_id = credit_account_id
            FROM dbo.CREDIT_ACCOUNT WITH (UPDLOCK, HOLDLOCK)
            WHERE customer_id = @customer_id;

            IF @credit_account_id IS NULL
            BEGIN
                BEGIN TRY
                    INSERT INTO dbo.CREDIT_ACCOUNT (customer_id, opened_date)
                    VALUES (@customer_id, @req_date);
                    SET @credit_account_id = SCOPE_IDENTITY();
                END TRY
                BEGIN CATCH
                    IF ERROR_NUMBER() NOT IN (2601, 2627)
                        THROW;
                    SELECT @credit_account_id = credit_account_id
                    FROM dbo.CREDIT_ACCOUNT WITH (UPDLOCK, HOLDLOCK)
                    WHERE customer_id = @customer_id;
                END CATCH
            END;

            /* Lock credit entries for this account ascending by credit_entry_id */
            SELECT @credit_entry_id = MIN(ce.credit_entry_id)
            FROM dbo.CREDIT_ENTRY AS ce WITH (UPDLOCK, HOLDLOCK)
            WHERE ce.credit_account_id = @credit_account_id;

            INSERT INTO dbo.CREDIT_ENTRY
                (credit_account_id, cancellation_id, amount_issued, issue_date)
            VALUES
                (@credit_account_id, @cancellation_id, @credit_issued, @req_date);

            SET @credit_entry_id = SCOPE_IDENTITY();
            SET @credit_expiry_date =
            (
                SELECT expiry_date
                FROM dbo.CREDIT_ENTRY
                WHERE credit_entry_id = @credit_entry_id
            );
        END;

        SELECT
            @ticket_id AS ticket_id,
            @outcome AS outcome,
            CAST(@total_value AS DECIMAL(10,2)) AS total_value,
            @credit_issued AS credit_issued,
            @forfeited_amount AS forfeited_amount,
            @credit_expiry_date AS credit_expiry_date;

        IF @opened_tran = 1
            COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @opened_tran = 1 AND @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

PRINT N'02_procedure.sql: created dbo.usp_CancelTicket.';
GO
