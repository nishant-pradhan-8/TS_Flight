/*
  Member A — 04_optimization.sql
  Purpose:
    Covering index for availability counts and capacity checks used by
    usp_CreateBooking and trg_TICKET_guard:
    (scheduled_flight_id, class_code, status_code) INCLUDE (occupies_seat)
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

IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_TICKET_flight_class_status_cov'
      AND object_id = OBJECT_ID(N'dbo.TICKET')
)
    DROP INDEX IX_TICKET_flight_class_status_cov ON dbo.TICKET;
GO

/* Prefer INCLUDE (occupies_seat); fall back to infant_seating if rejected */
DECLARE @sql NVARCHAR(MAX);
DECLARE @ok BIT = 0;

BEGIN TRY
    SET @sql = N'
CREATE NONCLUSTERED INDEX IX_TICKET_flight_class_status_cov
    ON dbo.TICKET (scheduled_flight_id, class_code, status_code)
    INCLUDE (occupies_seat);';
    EXEC sys.sp_executesql @sql;
    SET @ok = 1;
    PRINT N'04_optimization.sql: created IX_TICKET_flight_class_status_cov INCLUDE (occupies_seat).';
END TRY
BEGIN CATCH
    PRINT N'04_optimization.sql: INCLUDE (occupies_seat) FAILED: ' + ERROR_MESSAGE();
    SET @sql = N'
CREATE NONCLUSTERED INDEX IX_TICKET_flight_class_status_cov
    ON dbo.TICKET (scheduled_flight_id, class_code, status_code)
    INCLUDE (infant_seating);';
    EXEC sys.sp_executesql @sql;
    PRINT N'04_optimization.sql: created IX_TICKET_flight_class_status_cov INCLUDE (infant_seating).';
END CATCH;
GO
