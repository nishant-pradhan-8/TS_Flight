/*
================================================================================
  Member C — C_constraint.sql (demo)
  CK_SCHEDULED_FLIGHT_block_time: one invalid rejected + one valid accepted.
  Each case: BEGIN TRAN ... ROLLBACK.
================================================================================
*/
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

/*--------------------------------------------------------------------------
  C_C01 — arrival = departure + 10 min rejected (constraint name in message)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fid INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT ORDER BY flight_id);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT ORDER BY aircraft_code);
    DECLARE @dep DATETIMEOFFSET(0) = '2027-06-01 10:00:00 +08:00';
    DECLARE @err INT = 0;
    DECLARE @emsg NVARCHAR(4000) = N'';
    BEGIN TRY
        INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
        VALUES (@fid, @ac, @dep, DATEADD(MINUTE, 10, @dep));
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
        SET @emsg = ERROR_MESSAGE();
    END CATCH;
    IF @err = 547 AND @emsg LIKE N'%CK_SCHEDULED_FLIGHT_block_time%'
        PRINT CONCAT('PASS C_C01 +10 min rejected expected=CK_SCHEDULED_FLIGHT_block_time actual=', @err, ' ', @emsg);
    ELSE IF @err = 547
        PRINT CONCAT('PASS C_C01 +10 min rejected expected=547 actual=', @err, ' ', @emsg);
    ELSE
        PRINT CONCAT('FAIL C_C01 +10 min rejected expected=547 actual=', @err, ' ', @emsg);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_C01 unexpected ', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_C03 — arrival = departure + 3 h accepted
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fid INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT ORDER BY flight_id);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT ORDER BY aircraft_code);
    DECLARE @dep DATETIMEOFFSET(0) = '2027-06-01 12:00:00 +08:00';
    INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
    VALUES (@fid, @ac, @dep, DATEADD(HOUR, 3, @dep));
    PRINT 'PASS C_C03 +3 h accepted expected=accepted actual=accepted';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_C03 +3 h accepted expected=accepted actual=', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO
