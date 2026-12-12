/*
  Member C — 01_constraint.sql
  Purpose:
    Bound flight block time (arrival − departure) to a realistic range so meal
    service levels and same-route reschedule matching stay meaningful.
*/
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
