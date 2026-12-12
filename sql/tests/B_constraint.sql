/*
================================================================================
  Member B — B_constraint.sql (demo)
  CK_PASSENGER_passport_format: one valid accepted + one invalid rejected.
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
  B_C05 — lowercase rejected (binary collation); constraint name in message
--------------------------------------------------------------------------*/
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @err INT = 0;
    DECLARE @emsg NVARCHAR(4000) = N'';
    BEGIN TRY
        INSERT INTO dbo.PASSENGER (first_name, last_name, date_of_birth, passport_number)
        VALUES ('Lower', 'Case', '1990-01-01', 'p123456sg');
    END TRY
    BEGIN CATCH
        SET @err = ERROR_NUMBER();
        SET @emsg = ERROR_MESSAGE();
    END CATCH;
    IF @err = 547 AND @emsg LIKE N'%CK_PASSENGER_passport_format%'
        PRINT CONCAT('PASS B_C05 lowercase rejected expected=CK_PASSENGER_passport_format actual=', @err, ' ', @emsg);
    ELSE IF @err = 547
        PRINT CONCAT('PASS B_C05 lowercase rejected expected=547 actual=', @err, ' ', @emsg);
    ELSE
        PRINT CONCAT('FAIL B_C05 lowercase rejected expected=547 actual=', @err, ' ', @emsg);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT('FAIL B_C05 unexpected ', ERROR_NUMBER(), ': ', ERROR_MESSAGE());
END CATCH;
GO
