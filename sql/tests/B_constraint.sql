/*
================================================================================
  Member B — B_constraint.sql
  Tests for CK_PASSENGER_passport_format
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
  B_C01 — valid alphanumeric 9-char accepted
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES ('Valid', 'Nine', '1990-01-01', 'P123456SG');
    PRINT 'PASS B_C01 valid 9-char alnum expected=accepted actual=accepted';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_C01 valid 9-char alnum expected=accepted actual=', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_C02 — valid with hyphen (scenario-like) accepted
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
    VALUES ('Valid', 'Hyphen', '1990-01-01', 'SCEN-TST-01');
    PRINT 'PASS B_C02 valid hyphen 11-char expected=accepted actual=accepted';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_C02 valid hyphen expected=accepted actual=', ERROR_NUMBER(), ' ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_C03 — too short rejected
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @err INT = 0;
    BEGIN TRY
        INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
        VALUES ('Short', 'Pass', '1990-01-01', 'SHORT1');
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
    END CATCH;
    IF @err = 547
        PRINT CONCAT('PASS B_C03 too short rejected expected=547 actual=', @err);
    ELSE
        PRINT CONCAT('FAIL B_C03 too short rejected expected=547 actual=', @err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_C03 unexpected ', ERROR_NUMBER(), ': ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_C04 — too long rejected
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @err INT = 0;
    BEGIN TRY
        INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
        VALUES ('Long', 'Pass', '1990-01-01', 'TOOLONGPASSNO1'); /* 14 chars */
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
    END CATCH;
    IF @err = 547
        PRINT CONCAT('PASS B_C04 too long rejected expected=547 actual=', @err);
    ELSE
        PRINT CONCAT('FAIL B_C04 too long rejected expected=547 actual=', @err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_C04 unexpected ', ERROR_NUMBER(), ': ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_C05 — lowercase rejected (binary collation)
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @err INT = 0;
    BEGIN TRY
        INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
        VALUES ('Lower', 'Case', '1990-01-01', 'p123456sg');
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
    END CATCH;
    IF @err = 547
        PRINT CONCAT('PASS B_C05 lowercase rejected expected=547 actual=', @err);
    ELSE
        PRINT CONCAT('FAIL B_C05 lowercase rejected expected=547 actual=', @err);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_C05 unexpected ', ERROR_NUMBER(), ': ', ERROR_MESSAGE());
END CATCH;
GO

/*--------------------------------------------------------------------------
  B_C06 — symbols / blank rejected
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @err1 INT = 0, @err2 INT = 0;
    BEGIN TRY
        INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
        VALUES ('Sym', 'Bol', '1990-01-01', 'P12345@SG');
    END TRY
    BEGIN CATCH
        SET @err1 = ERROR_NUMBER();
    END CATCH;
    BEGIN TRY
        INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
        VALUES ('Blank', 'Ish', '1990-01-01', '         '); /* 9 spaces */
    END TRY
    BEGIN CATCH
        SET @err2 = ERROR_NUMBER();
    END CATCH;
    IF @err1 = 547 AND @err2 = 547
        PRINT CONCAT('PASS B_C06 symbols/blank rejected expected=547/547 actual=', @err1, '/', @err2);
    ELSE
        PRINT CONCAT('FAIL B_C06 symbols/blank rejected expected=547/547 actual=', @err1, '/', @err2);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_C06 unexpected ', ERROR_NUMBER(), ': ', ERROR_MESSAGE());
END CATCH;
GO
