/*
================================================================================
  Member C — C_constraint.sql
  Tests for CK_SCHEDULED_FLIGHT_block_time (30–1200 minutes).
  Each test: BEGIN TRAN ... ROLLBACK.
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

/*--------------------------------------------------------------------------
  C_C01 — arrival = departure + 10 min rejected
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fid INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT ORDER BY flight_id);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT ORDER BY aircraft_code);
    DECLARE @dep DATETIMEOFFSET(0) = '2027-06-01 10:00:00 +08:00';
    DECLARE @err INT = 0;
    BEGIN TRY
        INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
        VALUES (@fid, @ac, @dep, DATEADD(MINUTE, 10, @dep));
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
    END CATCH;
    IF @err = 547
        PRINT CONCAT('PASS C_C01 +10 min rejected expected=547 actual=', @err);
    ELSE
        PRINT CONCAT('FAIL C_C01 +10 min rejected expected=547 actual=', @err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_C01 unexpected ', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_C02 — arrival = departure + 25 h rejected
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fid INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT ORDER BY flight_id);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT ORDER BY aircraft_code);
    DECLARE @dep DATETIMEOFFSET(0) = '2027-06-01 11:00:00 +08:00';
    DECLARE @err INT = 0;
    BEGIN TRY
        INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
        VALUES (@fid, @ac, @dep, DATEADD(HOUR, 25, @dep));
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
    END CATCH;
    IF @err = 547
        PRINT CONCAT('PASS C_C02 +25 h rejected expected=547 actual=', @err);
    ELSE
        PRINT CONCAT('FAIL C_C02 +25 h rejected expected=547 actual=', @err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_C02 unexpected ', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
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

/*--------------------------------------------------------------------------
  C_C04 — exact lower boundary 30 min accepted
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fid INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT ORDER BY flight_id);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT ORDER BY aircraft_code);
    DECLARE @dep DATETIMEOFFSET(0) = '2027-06-01 13:00:00 +08:00';
    INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
    VALUES (@fid, @ac, @dep, DATEADD(MINUTE, 30, @dep));
    PRINT 'PASS C_C04 boundary 30 min accepted expected=accepted actual=accepted';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_C04 boundary 30 expected=accepted actual=', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_C05 — exact upper boundary 1200 min accepted
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fid INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT ORDER BY flight_id);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT ORDER BY aircraft_code);
    DECLARE @dep DATETIMEOFFSET(0) = '2027-06-01 14:00:00 +08:00';
    INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
    VALUES (@fid, @ac, @dep, DATEADD(MINUTE, 1200, @dep));
    PRINT 'PASS C_C05 boundary 1200 min accepted expected=accepted actual=accepted';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_C05 boundary 1200 expected=accepted actual=', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  C_C06 — 29 min rejected; 1201 min rejected
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @fid INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT ORDER BY flight_id);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT ORDER BY aircraft_code);
    DECLARE @dep DATETIMEOFFSET(0) = '2027-06-01 15:00:00 +08:00';
    DECLARE @err29 INT = 0, @err1201 INT = 0;
    BEGIN TRY
        INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
        VALUES (@fid, @ac, @dep, DATEADD(MINUTE, 29, @dep));
    END TRY
    BEGIN CATCH SET @err29 = ERROR_NUMBER(); END CATCH;
    BEGIN TRY
        INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
        VALUES (@fid, @ac, DATEADD(DAY, 1, @dep), DATEADD(MINUTE, 1201, DATEADD(DAY, 1, @dep)));
    END TRY
    BEGIN CATCH SET @err1201 = ERROR_NUMBER(); END CATCH;
    IF @err29 = 547 AND @err1201 = 547
        PRINT CONCAT('PASS C_C06 outside boundaries rejected expected=547/547 actual=', @err29, '/', @err1201);
    ELSE
        PRINT CONCAT('FAIL C_C06 outside boundaries expected=547/547 actual=', @err29, '/', @err1201);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL C_C06 unexpected ', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO
