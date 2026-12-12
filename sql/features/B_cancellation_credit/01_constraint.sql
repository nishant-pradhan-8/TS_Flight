/*
  Member B — 01_constraint.sql
  Purpose:
    Enforce a passport-number format that matches every existing baseline row
    and rejects blank, lowercase, symbol-laden, too-short, and too-long values.
*/
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*------------------------------------------------------------------------------
  Baseline proof — must return 0 rows before creating the CHECK.
------------------------------------------------------------------------------*/
PRINT N'01_constraint.sql: baseline passport format violations (expect 0)';
SELECT
    p.passenger_id,
    p.passport_number,
    LEN(p.passport_number) AS passport_len
FROM dbo.PASSENGER AS p
WHERE LEN(p.passport_number) < 9
   OR LEN(p.passport_number) > 13
   OR p.passport_number COLLATE Latin1_General_BIN LIKE N'%[^A-Z0-9-]%';

DECLARE @viol INT =
(
    SELECT COUNT(*)
    FROM dbo.PASSENGER AS p
    WHERE LEN(p.passport_number) < 9
       OR LEN(p.passport_number) > 13
       OR p.passport_number COLLATE Latin1_General_BIN LIKE N'%[^A-Z0-9-]%'
);

IF @viol > 0
BEGIN
    RAISERROR(
        N'01_constraint.sql ABORTED: baseline has %d passport_number rows outside 9-13 / [A-Z0-9-]. Do not create CK_PASSENGER_passport_format.',
        16, 1, @viol);
    RETURN;
END;

PRINT N'01_constraint.sql: baseline OK — 0 violating passport_number rows.';
GO

IF EXISTS (
    SELECT 1
    FROM sys.check_constraints
    WHERE name = N'CK_PASSENGER_passport_format'
      AND parent_object_id = OBJECT_ID(N'dbo.PASSENGER')
)
    ALTER TABLE dbo.PASSENGER DROP CONSTRAINT CK_PASSENGER_passport_format;
GO

ALTER TABLE dbo.PASSENGER WITH CHECK
ADD CONSTRAINT CK_PASSENGER_passport_format
CHECK (
    LEN(passport_number) BETWEEN 9 AND 13
    AND passport_number COLLATE Latin1_General_BIN NOT LIKE '%[^A-Z0-9-]%'
);
GO

PRINT N'01_constraint.sql: created CK_PASSENGER_passport_format WITH CHECK.';
GO
