/*
================================================================================
  Member B — 01_constraint.sql
  Object: CK_PASSENGER_passport_format (CHECK on dbo.PASSENGER.passport_number)

  Purpose:
    Enforce a passport-number format that matches every existing baseline row
    and rejects blank, lowercase, symbol-laden, too-short, and too-long values.

  DESIGN ASSUMPTION (case study gives no format):
    The case study does not define passport format. We chose the STRICTEST rule
    that ALL current PASSENGER rows satisfy, after profiling TSI_DB:
      - LEN 9..13 (bulk rows are 9-char P######SG; scenario rows SCEN-* are 11-13)
      - Characters: uppercase A-Z, digits 0-9, and hyphen '-' only
      - Binary collation (Latin1_General_BIN) so [A-Z] is case-sensitive
    Rejected stricter A-Z0-9-only / 6-9 length because 9 scenario passports
    contain hyphens and exceed 9 characters (e.g. SCEN-INF-SEAT). All 25,009
    rows are already uppercase; none are blank or contain other symbols.

  Business rules enforced:
    - passport_number length BETWEEN 9 AND 13
    - Only [A-Z0-9-] under Latin1_General_BIN (lowercase rejected)

  Parameters: n/a (DDL)

  Error codes: enforced by SQL Server CHECK violation (547), not THROW.

  How to explain in a presentation:
    1. Profile first — never invent a format that breaks seeded data.
    2. Binary collation makes the CHECK truly case-sensitive.
    3. Hyphen is allowed only because scenario passports need it.
    4. Length 9-13 is the intersection of bulk and scenario patterns.
    5. WITH CHECK validates every existing row at create time.

  Tests: sql/tests/B_constraint.sql (B_C01..B_C06)
================================================================================
*/
USE TSI_DB;
GO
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
