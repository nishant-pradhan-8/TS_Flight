# Member B — Optimization before/after

## Baseline volume (dbo; CREDIT_USAGE ≈ 143 rows)

| Metric | BEFORE | AFTER | Notes |
|--------|--------|-------|-------|
| avail_credit_fifo median ms | ~0 | ~0 | Within noise at baseline |
| avail_credit_fifo logical reads | CREDIT_ENTRY 18 | CREDIT_ENTRY 2 (+ covering index) | CREDIT_USAGE scan eliminated from FIFO path |
| q35_liability median ms | 5 | 10 | Within noise / colder cache; no clear win |
| write_5k CREDIT_USAGE insert ms | 23525 | 23200 | Indexed-view maintenance ≈ neutral here |

**Verdict at baseline:** improvement is within noise for elapsed time (<20% / tiny absolute ms). Synthetic scale test required (prompt expectation).

## Synthetic scale — schema `perf` (labelled SYNTHETIC)

| Metric | PERF_BEFORE | PERF_AFTER | Notes |
|--------|-------------|------------|-------|
| CREDIT_USAGE rows | 1,000,000 | 1,000,000 | Deterministic grow from dbo seed |
| avail_credit_fifo median ms | ~0 | ~0 | Account-scoped; still tiny |
| q35_liability median ms | **84** | **8** | ~10× faster |
| q35 logical reads | CREDIT_USAGE **4281**, CREDIT_ENTRY 40 | vw_CreditEntryUsage **19**, CREDIT_ENTRY 16 | NOEXPAND materialised aggregate |

Schema `perf` dropped after the run.

## Objects

- `dbo.vw_CreditEntryUsage` + `IX_vw_CreditEntryUsage` (unique clustered)
- `IX_CREDIT_ENTRY_account_expiry` on `CREDIT_ENTRY (credit_account_id, expiry_date) INCLUDE (amount_issued, issue_date)`
- `usp_CreateBooking` remaining-credit lookups rewritten to `vw_CreditEntryUsage WITH (NOEXPAND)`

## SET options

DML on tables with indexed views needs: `QUOTED_IDENTIFIER ON`, `ANSI_NULLS ON`, `ARITHABORT ON`, `ANSI_WARNINGS ON`, `ANSI_PADDING ON`, `CONCAT_NULL_YIELDS_NULL ON`, `NUMERIC_ROUNDABORT OFF`; sqlcmd `-I`. Member A/B feature and test scripts already set these. Historical loaders `07a`/`07b` that insert `CREDIT_USAGE` without the full session option set would fail if re-run after this view exists — use sqlcmd `-I` and the listed SETs.
