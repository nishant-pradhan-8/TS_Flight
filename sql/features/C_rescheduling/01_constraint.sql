/*
================================================================================
  Member C — 01_constraint.sql
  Object: CK_SCHEDULED_FLIGHT_block_time WITH CHECK on SCHEDULED_FLIGHT

  Purpose:
    Bound flight block time (arrival − departure) to a realistic range so meal
    service levels and same-route reschedule matching stay meaningful.

  DESIGN ASSUMPTION (case study gives no limits):
    Profiled DATEDIFF(MINUTE, departure_dt, arrival_dt) over SCHEDULED_FLIGHT:
      min = 70, max = 780, avg ≈ 279 minutes (baseline data-baseline-v2).
    We chose CHECK (block_minutes BETWEEN 30 AND 1200):
      - Lower 30: below any loaded flight and below sensible commercial block;
        rejects accidental 10-minute “hops” that would break meal-service bands
        (REFRESHMENT 0–120, SINGLE_MEAL 120–300, MULTI_MEAL 300+).
      - Upper 1200 (20 h): above the longest loaded flight (780) with margin;
        rejects 25 h blocks that cannot be same-route reschedule peers of a
        normal sector and would distort duration-based meal offering.

  Business rules enforced:
    - Every SCHEDULED_FLIGHT row must satisfy 30 ≤ block minutes ≤ 1200.

  Parameters: n/a (DDL)

  Error codes: enforced by SQL Server check violation (547), not THROW.

  How to explain in a presentation:
    1. Case study never states min/max block time — these are OUR bounds.
    2. Profiled the table first; every baseline row fits 30–1200 with margin.
    3. Meal service level bands depend on duration; nonsense blocks break them.
    4. Same-route reschedule assumes comparable sectors, not 10 min or 25 h.
    5. WITH CHECK validates existing rows at CREATE time.

  Tests: sql/tests/C_constraint.sql (C_C01–C_C04)
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*------------------------------------------------------------------------------
  Profile (informational) — expect min>=70, max<=780 on baseline.
------------------------------------------------------------------------------*/
SELECT
    MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt)) AS min_block_min,
    MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt)) AS max_block_min,
    AVG(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) * 1.0) AS avg_block_min,
    COUNT(*) AS scheduled_flight_rows
FROM dbo.SCHEDULED_FLIGHT AS sf;

DECLARE @viol INT =
(
    SELECT COUNT(*)
    FROM dbo.SCHEDULED_FLIGHT AS sf
    WHERE DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) < 30
       OR DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) > 1200
);

IF @viol > 0
BEGIN
    RAISERROR(
        N'01_constraint.sql ABORTED: %d SCHEDULED_FLIGHT rows outside 30–1200 minute block time. Do not create CK_SCHEDULED_FLIGHT_block_time.',
        16, 1, @viol);
    RETURN;
END;

PRINT N'01_constraint.sql: baseline OK — all rows within 30–1200 minute block time.';
GO

IF EXISTS (
    SELECT 1
    FROM sys.check_constraints
    WHERE name = N'CK_SCHEDULED_FLIGHT_block_time'
      AND parent_object_id = OBJECT_ID(N'dbo.SCHEDULED_FLIGHT')
)
    ALTER TABLE dbo.SCHEDULED_FLIGHT DROP CONSTRAINT CK_SCHEDULED_FLIGHT_block_time;
GO

ALTER TABLE dbo.SCHEDULED_FLIGHT WITH CHECK
ADD CONSTRAINT CK_SCHEDULED_FLIGHT_block_time
CHECK (
    DATEDIFF(MINUTE, departure_dt, arrival_dt) BETWEEN 30 AND 1200
);
GO

PRINT N'01_constraint.sql: created CK_SCHEDULED_FLIGHT_block_time (30–1200 minutes).';
GO
