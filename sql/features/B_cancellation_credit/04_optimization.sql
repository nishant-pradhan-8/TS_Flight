/*
  Member B — 04_optimization.sql
  Purpose:
    Pre-aggregate CREDIT_USAGE so remaining-credit lookups (booking FIFO and
    Student 3 Q3.5 liability) avoid scanning/grouping the usage table per entry.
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
    WHERE name = N'IX_CREDIT_ENTRY_account_expiry'
      AND object_id = OBJECT_ID(N'dbo.CREDIT_ENTRY')
)
    DROP INDEX IX_CREDIT_ENTRY_account_expiry ON dbo.CREDIT_ENTRY;
GO

IF OBJECT_ID(N'dbo.vw_CreditEntryUsage', N'V') IS NOT NULL
BEGIN
    IF EXISTS (
        SELECT 1 FROM sys.indexes
        WHERE name = N'IX_vw_CreditEntryUsage'
          AND object_id = OBJECT_ID(N'dbo.vw_CreditEntryUsage')
    )
        DROP INDEX IX_vw_CreditEntryUsage ON dbo.vw_CreditEntryUsage;
    DROP VIEW dbo.vw_CreditEntryUsage;
END;
GO

CREATE VIEW dbo.vw_CreditEntryUsage
WITH SCHEMABINDING
AS
SELECT
    cu.credit_entry_id,
    SUM(cu.amount_applied) AS total_applied,
    COUNT_BIG(*) AS usage_rows
FROM dbo.CREDIT_USAGE AS cu
GROUP BY cu.credit_entry_id;
GO

CREATE UNIQUE CLUSTERED INDEX IX_vw_CreditEntryUsage
    ON dbo.vw_CreditEntryUsage (credit_entry_id);
GO

PRINT N'04_optimization.sql: created dbo.vw_CreditEntryUsage + IX_vw_CreditEntryUsage.';
GO

CREATE NONCLUSTERED INDEX IX_CREDIT_ENTRY_account_expiry
    ON dbo.CREDIT_ENTRY (credit_account_id, expiry_date)
    INCLUDE (amount_issued, issue_date);
GO

PRINT N'04_optimization.sql: created IX_CREDIT_ENTRY_account_expiry.';
GO

