/*
  Member C — 04_optimization.sql
  Purpose:
    Speed wide TICKET analytics (revenue by airline/class/age, Q1.5-style
    monthly revenue/load, Q3.4-style UM rollup) with a covering rowstore index.
    Not for narrow lookups (Member A's IX_TICKET_flight_class_status_cov).
*/
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO
SET NOCOUNT ON;
SET ARITHABORT ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

/* Drop any prior reporting indexes (NCCI was measured and rejected) */
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'NCCI_TICKET_reporting'
      AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX NCCI_TICKET_reporting ON dbo.TICKET;

IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_TICKET_reporting_row'
      AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX IX_TICKET_reporting_row ON dbo.TICKET;
GO

/* Prefer INCLUDE (occupies_seat); fall back to infant_seating if rejected */
BEGIN TRY
    EXEC sys.sp_executesql N'
CREATE NONCLUSTERED INDEX IX_TICKET_reporting_row
    ON dbo.TICKET (status_code, scheduled_flight_id, class_code, age_category_code)
    INCLUDE (
        booking_id, passenger_id, um_service_booked, fare_paid,
        um_fee_charged, extra_baggage_charge, original_departure_dt, occupies_seat
    );';
    PRINT N'04_optimization.sql: created IX_TICKET_reporting_row INCLUDE (occupies_seat).';
END TRY
BEGIN CATCH
    PRINT N'04_optimization.sql: INCLUDE (occupies_seat) FAILED: ' + ERROR_MESSAGE();
    EXEC sys.sp_executesql N'
CREATE NONCLUSTERED INDEX IX_TICKET_reporting_row
    ON dbo.TICKET (status_code, scheduled_flight_id, class_code, age_category_code)
    INCLUDE (
        booking_id, passenger_id, um_service_booked, fare_paid,
        um_fee_charged, extra_baggage_charge, original_departure_dt, infant_seating
    );';
    PRINT N'04_optimization.sql: created IX_TICKET_reporting_row INCLUDE (infant_seating).';
END CATCH;
GO
