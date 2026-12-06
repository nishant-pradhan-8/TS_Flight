/*
================================================================================
  Member B — 03_trigger.sql
  Objects:
    - dbo.trg_CREDIT_USAGE_validate (AFTER INSERT, UPDATE ON CREDIT_USAGE)
    - dbo.trg_CANCELLATION_validate (AFTER INSERT, UPDATE ON CANCELLATION)

  Purpose:
    Primary: reject invalid CREDIT_USAGE rows (wrong method, wrong customer,
    outside validity window, overdraw, payment overrun).
    Secondary: reject inconsistent CANCELLATION rows (after departure, wrong
    24h credit/forfeit split, total ≠ ticket value).

  Error codes:
    CREDIT_USAGE 50250-50255:
      50250 CREDIT_USAGE_NOT_CREDIT_METHOD
      50251 CREDIT_USAGE_CUSTOMER_MISMATCH
      50252 CREDIT_USAGE_BEFORE_ISSUE
      50253 CREDIT_USAGE_AFTER_EXPIRY   (same predicate as R17_credit_after_expiry)
      50254 CREDIT_USAGE_OVERDRAW      (same aggregate as R17_credit_overdraw)
      50255 CREDIT_USAGE_PAYMENT_OVERRUN
    CANCELLATION 50260-50262:
      50260 CANCELLATION_AFTER_DEPARTURE
      50261 CANCELLATION_24H_INCONSISTENT
      50262 CANCELLATION_TOTAL_MISMATCH

  Baseline notes:
    - CANCELLATION sub-checks all return 0 rows → all included.
    - CREDIT_USAGE before-issue / after-expiry / overdraw / customer / method
      all return 0 rows after SC-058 date fix in 07a_scenarios.sql
      (was: pay_date before issue_date on credit_entry_id=4 / payment_id=37).
    - 08_verification.sql asserts R17_credit_before_issue alongside after_expiry.

  How to explain in a presentation:
    1. Set-based over inserted; UPDATE(col) skips irrelevant column changes.
    2. Validity copies R17 predicates; overdraw is a grouped SUM check.
    3. Earliest-expiry-first is procedure logic — not a trigger rule.
    4. CANCELLATION 24h uses DATEADD(HOUR,24) identical to usp_CancelTicket.
    5. Never UPDATE CREDIT_USAGE / CANCELLATION inside their own triggers.

  Tests: sql/tests/B_trigger.sql
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*==============================================================================
  Baseline consistency proofs (expect 0 unless noted)
==============================================================================*/

PRINT N'03_trigger.sql: baseline — CREDIT_USAGE non-CREDIT_ACCOUNT method (expect 0)';
SELECT cu.credit_entry_id, cu.payment_id, p.payment_method_code
FROM dbo.CREDIT_USAGE AS cu
INNER JOIN dbo.PAYMENT AS p ON p.payment_id = cu.payment_id
WHERE p.payment_method_code <> 'CREDIT_ACCOUNT';

PRINT N'03_trigger.sql: baseline — CREDIT_USAGE customer mismatch (expect 0)';
SELECT cu.credit_entry_id, cu.payment_id, b.customer_id, ca.customer_id AS account_customer_id
FROM dbo.CREDIT_USAGE AS cu
INNER JOIN dbo.PAYMENT AS p ON p.payment_id = cu.payment_id
INNER JOIN dbo.BOOKING AS b ON b.booking_id = p.booking_id
INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.CREDIT_ACCOUNT AS ca ON ca.credit_account_id = ce.credit_account_id
WHERE b.customer_id <> ca.customer_id;

PRINT N'03_trigger.sql: baseline — CREDIT_USAGE before issue_date (expect 0)';
SELECT cu.credit_entry_id, cu.payment_id, ce.issue_date, CAST(p.payment_datetime AS DATE) AS pay_date
FROM dbo.CREDIT_USAGE AS cu
INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.PAYMENT AS p ON p.payment_id = cu.payment_id
WHERE CAST(p.payment_datetime AS DATE) < ce.issue_date;

PRINT N'03_trigger.sql: baseline — CREDIT_USAGE after expiry (R17 predicate, expect 0)';
SELECT cu.credit_entry_id, cu.payment_id, ce.expiry_date, CAST(p.payment_datetime AS DATE) AS pay_date
FROM dbo.CREDIT_USAGE AS cu
INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.PAYMENT AS p ON p.payment_id = cu.payment_id
WHERE CAST(p.payment_datetime AS DATE) > ce.expiry_date;

PRINT N'03_trigger.sql: baseline — CREDIT_USAGE overdraw (R17, expect 0)';
SELECT ce.credit_entry_id, ce.amount_issued, ISNULL(SUM(cu.amount_applied), 0) AS used
FROM dbo.CREDIT_ENTRY AS ce
LEFT JOIN dbo.CREDIT_USAGE AS cu ON cu.credit_entry_id = ce.credit_entry_id
GROUP BY ce.credit_entry_id, ce.amount_issued
HAVING ISNULL(SUM(cu.amount_applied), 0) > ce.amount_issued;

PRINT N'03_trigger.sql: baseline — CREDIT_USAGE payment overrun (expect 0)';
SELECT p.payment_id, p.amount, SUM(cu.amount_applied) AS applied
FROM dbo.PAYMENT AS p
INNER JOIN dbo.CREDIT_USAGE AS cu ON cu.payment_id = p.payment_id
GROUP BY p.payment_id, p.amount
HAVING SUM(cu.amount_applied) > p.amount;

PRINT N'03_trigger.sql: baseline — CANCELLATION after departure (expect 0)';
SELECT c.cancellation_id, c.cancelled_datetime, sf.departure_dt
FROM dbo.CANCELLATION AS c
INNER JOIN dbo.TICKET AS t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE c.cancelled_datetime >= sf.departure_dt;

PRINT N'03_trigger.sql: baseline — CANCELLATION 24h credit/forfeit (expect 0)';
SELECT c.cancellation_id, c.credit_issued, c.forfeited_amount, c.cancelled_datetime, sf.departure_dt
FROM dbo.CANCELLATION AS c
INNER JOIN dbo.TICKET AS t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE NOT (
        (sf.departure_dt >= DATEADD(HOUR, 24, c.cancelled_datetime)
         AND c.credit_issued > 0 AND c.forfeited_amount = 0)
     OR (sf.departure_dt < DATEADD(HOUR, 24, c.cancelled_datetime)
         AND c.forfeited_amount > 0 AND c.credit_issued = 0)
);

PRINT N'03_trigger.sql: baseline — CANCELLATION total = ticket value (expect 0)';
SELECT c.cancellation_id,
       c.credit_issued + c.forfeited_amount AS recorded,
       t.fare_paid + t.um_fee_charged + t.extra_baggage_charge
           + ISNULL(rs.reschedule_total, 0) AS ticket_total
FROM dbo.CANCELLATION AS c
INNER JOIN dbo.TICKET AS t ON t.ticket_id = c.ticket_id
OUTER APPLY (
    SELECT SUM(r.reschedule_fee + r.fare_difference_charged) AS reschedule_total
    FROM dbo.RESCHEDULE_LOG AS r
    WHERE r.ticket_id = t.ticket_id
) AS rs
WHERE c.credit_issued + c.forfeited_amount
      <> t.fare_paid + t.um_fee_charged + t.extra_baggage_charge + ISNULL(rs.reschedule_total, 0);
GO

/*==============================================================================
  Primary trigger: CREDIT_USAGE
==============================================================================*/
CREATE OR ALTER TRIGGER dbo.trg_CREDIT_USAGE_validate
ON dbo.CREDIT_USAGE
AFTER INSERT, UPDATE
AS
BEGIN
    IF @@ROWCOUNT = 0 RETURN;
    SET NOCOUNT ON;

    IF UPDATE(credit_entry_id) OR UPDATE(payment_id) OR UPDATE(amount_applied)
       OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.PAYMENT AS p ON p.payment_id = i.payment_id
            WHERE p.payment_method_code <> 'CREDIT_ACCOUNT'
        )
            THROW 50250, 'CREDIT_USAGE_NOT_CREDIT_METHOD: payment method must be CREDIT_ACCOUNT', 1;

        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.PAYMENT AS p ON p.payment_id = i.payment_id
            INNER JOIN dbo.BOOKING AS b ON b.booking_id = p.booking_id
            INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_entry_id = i.credit_entry_id
            INNER JOIN dbo.CREDIT_ACCOUNT AS ca ON ca.credit_account_id = ce.credit_account_id
            WHERE b.customer_id <> ca.customer_id
        )
            THROW 50251, 'CREDIT_USAGE_CUSTOMER_MISMATCH: payment booking customer must own the credit account', 1;

        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_entry_id = i.credit_entry_id
            INNER JOIN dbo.PAYMENT AS p ON p.payment_id = i.payment_id
            WHERE CAST(p.payment_datetime AS DATE) < ce.issue_date
        )
            THROW 50252, 'CREDIT_USAGE_BEFORE_ISSUE: payment date is before credit issue_date', 1;

        /* R17_credit_after_expiry predicate */
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_entry_id = i.credit_entry_id
            INNER JOIN dbo.PAYMENT AS p ON p.payment_id = i.payment_id
            WHERE CAST(p.payment_datetime AS DATE) > ce.expiry_date
        )
            THROW 50253, 'CREDIT_USAGE_AFTER_EXPIRY: payment date is after credit expiry_date', 1;

        /* R17_credit_overdraw aggregate — whole entry including inserted rows.
           DISTINCT keys from inserted avoid fan-out when one statement inserts
           multiple CREDIT_USAGE rows for the same entry/payment. */
        IF EXISTS (
            SELECT 1
            FROM (
                SELECT ce.credit_entry_id, ce.amount_issued, ISNULL(SUM(cu.amount_applied), 0) AS used
                FROM (
                    SELECT DISTINCT credit_entry_id FROM inserted
                ) AS i
                INNER JOIN dbo.CREDIT_ENTRY AS ce ON ce.credit_entry_id = i.credit_entry_id
                LEFT JOIN dbo.CREDIT_USAGE AS cu ON cu.credit_entry_id = ce.credit_entry_id
                GROUP BY ce.credit_entry_id, ce.amount_issued
                HAVING ISNULL(SUM(cu.amount_applied), 0) > ce.amount_issued
            ) AS x
        )
            THROW 50254, 'CREDIT_USAGE_OVERDRAW: SUM(amount_applied) exceeds amount_issued for a credit entry', 1;

        IF EXISTS (
            SELECT 1
            FROM (
                SELECT p.payment_id, p.amount, SUM(cu.amount_applied) AS applied
                FROM (
                    SELECT DISTINCT payment_id FROM inserted
                ) AS i
                INNER JOIN dbo.PAYMENT AS p ON p.payment_id = i.payment_id
                INNER JOIN dbo.CREDIT_USAGE AS cu ON cu.payment_id = p.payment_id
                GROUP BY p.payment_id, p.amount
                HAVING SUM(cu.amount_applied) > p.amount
            ) AS x
        )
            THROW 50255, 'CREDIT_USAGE_PAYMENT_OVERRUN: SUM(amount_applied) exceeds payment.amount', 1;
    END
END;
GO

PRINT N'03_trigger.sql: created dbo.trg_CREDIT_USAGE_validate.';
GO

/*==============================================================================
  Secondary trigger: CANCELLATION
==============================================================================*/
CREATE OR ALTER TRIGGER dbo.trg_CANCELLATION_validate
ON dbo.CANCELLATION
AFTER INSERT, UPDATE
AS
BEGIN
    IF @@ROWCOUNT = 0 RETURN;
    SET NOCOUNT ON;

    IF UPDATE(ticket_id) OR UPDATE(cancelled_datetime)
       OR UPDATE(credit_issued) OR UPDATE(forfeited_amount)
       OR NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.TICKET AS t ON t.ticket_id = i.ticket_id
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
            WHERE i.cancelled_datetime >= sf.departure_dt
        )
            THROW 50260, 'CANCELLATION_AFTER_DEPARTURE: cancelled_datetime must be before current flight departure', 1;

        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.TICKET AS t ON t.ticket_id = i.ticket_id
            INNER JOIN dbo.SCHEDULED_FLIGHT AS sf ON sf.scheduled_flight_id = t.scheduled_flight_id
            WHERE NOT (
                    (sf.departure_dt >= DATEADD(HOUR, 24, i.cancelled_datetime)
                     AND i.credit_issued > 0 AND i.forfeited_amount = 0)
                 OR (sf.departure_dt < DATEADD(HOUR, 24, i.cancelled_datetime)
                     AND i.forfeited_amount > 0 AND i.credit_issued = 0)
            )
        )
            THROW 50261, 'CANCELLATION_24H_INCONSISTENT: credit vs forfeiture does not match the 24-hour rule', 1;

        IF EXISTS (
            SELECT 1
            FROM inserted AS i
            INNER JOIN dbo.TICKET AS t ON t.ticket_id = i.ticket_id
            OUTER APPLY (
                SELECT SUM(r.reschedule_fee + r.fare_difference_charged) AS reschedule_total
                FROM dbo.RESCHEDULE_LOG AS r
                WHERE r.ticket_id = t.ticket_id
            ) AS rs
            WHERE i.credit_issued + i.forfeited_amount
                  <> t.fare_paid + t.um_fee_charged + t.extra_baggage_charge
                     + ISNULL(rs.reschedule_total, 0)
        )
            THROW 50262, 'CANCELLATION_TOTAL_MISMATCH: credit_issued + forfeited_amount must equal total ticket value', 1;
    END
END;
GO

PRINT N'03_trigger.sql: created dbo.trg_CANCELLATION_validate.';
GO
