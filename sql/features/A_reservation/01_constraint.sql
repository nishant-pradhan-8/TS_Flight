/*
================================================================================
  Member A — 01_constraint.sql
  Object: UQ_TICKET_passenger_flight_active (filtered unique index on TICKET)

  Purpose:
    Prevent a passenger from holding two non-cancelled tickets on the same
    scheduled flight (double booking).

  Business rules enforced:
    - At most one TICKET row per (passenger_id, scheduled_flight_id) where
      status_code <> 'CANCELLED'.
    - After cancellation, the same passenger may be re-booked on that flight.

  Parameters: n/a (DDL)

  Error codes: enforced by SQL Server unique-index violation (2601/2627), not THROW.

  How to explain in a presentation:
    1. Active tickets exclude CANCELLED only (CONFIRMED and RESCHEDULED both count).
    2. A filtered unique index is cheaper than a trigger for this invariant.
    3. Baseline was proven empty of violations before CREATE INDEX.
    4. Re-booking after cancel works because CANCELLED rows fall outside the filter.
    5. Complements usp_CreateBooking and trg_TICKET_guard (defence in depth).

  Tests: sql/tests/A_constraint.sql (A_C01, A_C02)
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*------------------------------------------------------------------------------
  Baseline proof: must return 0 rows before creating the index.
  If this SELECT returns any rows, STOP — do not create the index; report instead.
------------------------------------------------------------------------------*/
SELECT
    t.passenger_id,
    t.scheduled_flight_id,
    COUNT(*) AS active_ticket_count
FROM dbo.TICKET AS t
WHERE t.status_code <> N'CANCELLED'
GROUP BY t.passenger_id, t.scheduled_flight_id
HAVING COUNT(*) > 1;

DECLARE @viol INT =
(
    SELECT COUNT(*)
    FROM (
        SELECT t.passenger_id, t.scheduled_flight_id
        FROM dbo.TICKET AS t
        WHERE t.status_code <> N'CANCELLED'
        GROUP BY t.passenger_id, t.scheduled_flight_id
        HAVING COUNT(*) > 1
    ) AS x
);

IF @viol > 0
BEGIN
    RAISERROR(
        N'01_constraint.sql ABORTED: baseline has %d (passenger, flight) groups with >1 non-cancelled ticket. Do not create UQ_TICKET_passenger_flight_active.',
        16, 1, @viol);
    RETURN;
END;

PRINT N'01_constraint.sql: baseline OK — 0 violating (passenger_id, scheduled_flight_id) groups.';
GO

IF EXISTS (
    SELECT 1
    FROM sys.indexes
    WHERE name = N'UQ_TICKET_passenger_flight_active'
      AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX UQ_TICKET_passenger_flight_active ON dbo.TICKET;
GO

CREATE UNIQUE NONCLUSTERED INDEX UQ_TICKET_passenger_flight_active
    ON dbo.TICKET (passenger_id, scheduled_flight_id)
    WHERE status_code <> CAST('CANCELLED' AS VARCHAR(12));
GO

IF EXISTS (
    SELECT 1
    FROM sys.indexes
    WHERE name = N'UQ_TICKET_passenger_flight_active'
      AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    PRINT N'01_constraint.sql: created UQ_TICKET_passenger_flight_active.';
ELSE
    RAISERROR(N'01_constraint.sql: FAILED to create UQ_TICKET_passenger_flight_active.', 16, 1);
GO
