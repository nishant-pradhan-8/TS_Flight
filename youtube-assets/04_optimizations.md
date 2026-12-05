# Feature optimization strategies (Members A, B, C)

Source scripts live under `sql/features/*/04_optimization.sql`.  
Evidence summaries: `sql/evidence/*/04_before_after_table.md`. Performance only — no business-rule enforcement.

<!-- ========================================================================
     MEMBER A — OPTIMIZATION
     ======================================================================== -->

## Member A — `IX_TICKET_flight_class_status_cov`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/A_reservation/04_optimization.sql` |
| **Object** | Covering nonclustered index on `dbo.TICKET` |
| **Definition** | `(scheduled_flight_id, class_code, status_code) INCLUDE (occupies_seat)` |
| **Evidence** | `sql/evidence/A_reservation/04_before_after_table.md`, `04_optimization_output.txt` |

### Purpose
Speed availability counts and capacity checks used by `usp_CreateBooking` and `trg_TICKET_guard`. Without a covering index, SQL Server does key lookups for `occupies_seat`.

### Notes
- Persisted computed column `occupies_seat` **can** be an INCLUDE column (verified).
- Measure BEFORE → create index → measure AFTER (median of 5 cold runs; `STATISTICS IO/TIME`; clean buffers).
- Also measure write overhead (5,000 CANCELLED inserts + rollback) and index size.

### Before / after (measured)

| Metric | BEFORE | AFTER |
|--------|--------|-------|
| Availability (busy flight) — TICKET logical reads | 981 | 4 |
| Availability — median elapsed ms (cold, 5 runs) | 4 | 0 |
| Capacity-shaped count (busy, class E) — median ms | 4 | 0 |
| Write overhead 5k CANCELLED insert/rollback — ms | 627 | 679 (~+8%) |
| Index size | — | ~2384 KB (78,379 rows) |

**Verdict:** Read path drops ~977 logical reads (covering seek, no KeyLookup). Write cost rises ~8% for index maintenance.

### How to explain
1. Hot path filters flight + class + status and needs `occupies_seat`.
2. BEFORE/AFTER with median of 5 cold runs.
3. Write overhead and size are part of the trade-off.
4. Plans: baseline used `IX_TICKET_scheduled_flight_id` + lookups; after uses the covering index.

<!-- ========================================================================
     MEMBER B — OPTIMIZATION
     ======================================================================== -->

## Member B — indexed view + covering credit index

| Field | Value |
|-------|--------|
| **Script** | `sql/features/B_cancellation_credit/04_optimization.sql` |
| **Objects** | `dbo.vw_CreditEntryUsage` (schemabound indexed view) + unique clustered IX on `credit_entry_id`; `IX_CREDIT_ENTRY_account_expiry` on `CREDIT_ENTRY (credit_account_id, expiry_date) INCLUDE (amount_issued, issue_date)`; rewrite of remaining-credit lookups in `usp_CreateBooking` to use `vw_CreditEntryUsage WITH (NOEXPAND)` |
| **Evidence** | `sql/evidence/B_cancellation_credit/04_before_after_table.md`, `04_perf_scale_only.sql` |

### Purpose
Pre-aggregate `CREDIT_USAGE` so remaining-credit lookups (booking FIFO and Student 3 Q3.5 liability) avoid scanning/grouping usage per entry.

### SET options (indexed views)
DML needs: `QUOTED_IDENTIFIER ON`, `ANSI_NULLS ON`, `ARITHABORT ON`, `ANSI_WARNINGS ON`, `ANSI_PADDING ON`, `CONCAT_NULL_YIELDS_NULL ON`, `NUMERIC_ROUNDABORT OFF`; sqlcmd `-I`.

### Before / after — baseline (dbo; ~143 CREDIT_USAGE rows)

| Metric | BEFORE | AFTER | Notes |
|--------|--------|-------|-------|
| avail_credit_fifo median ms | ~0 | ~0 | Within noise |
| avail_credit_fifo logical reads | CREDIT_ENTRY 18 | CREDIT_ENTRY 2 | USAGE scan eliminated from FIFO path |
| q35_liability median ms | 5 | 10 | Within noise / colder cache |
| write_5k CREDIT_USAGE insert ms | 23525 | 23200 | Indexed-view maintenance ≈ neutral |

**Baseline verdict:** elapsed improvement within noise → synthetic scale required.

### Before / after — synthetic scale (`perf`, 1,000,000 CREDIT_USAGE rows)

| Metric | PERF_BEFORE | PERF_AFTER |
|--------|-------------|------------|
| q35_liability median ms | 84 | **8** (~10×) |
| q35 logical reads | CREDIT_USAGE **4281**, CREDIT_ENTRY 40 | `vw_CreditEntryUsage` **19**, CREDIT_ENTRY 16 |

Schema `perf` dropped after the run.

### How to explain
1. Indexed view materialises `SUM(amount_applied)` per `credit_entry_id`.
2. `NOEXPAND` forces use of the materialised aggregate.
3. Covering index on `CREDIT_ENTRY` supports account+expiry FIFO seeks.
4. Writes pay to maintain the view on every `CREDIT_USAGE` DML.
5. At ~143 rows, gains need the synthetic scale test to show clearly.

<!-- ========================================================================
     MEMBER C — OPTIMIZATION
     ======================================================================== -->

## Member C — `IX_TICKET_reporting_row` (NCCI measured and rejected)

| Field | Value |
|-------|--------|
| **Script** | `sql/features/C_rescheduling/04_optimization.sql` |
| **Applied object** | `IX_TICKET_reporting_row` — covering nonclustered **rowstore** on analytic columns |
| **Rejected** | `NCCI_TICKET_reporting` (columnstore) — slower overall on wide cold aggregates at ~2M rows |
| **Evidence** | `sql/evidence/C_rescheduling/04_before_after_table.md`, `04_optimization_output.txt`, `04_perf_scale_output.txt`, `04_write_overhead_out.txt`, `custom_rev_*.sqlplan` |

### Purpose
Speed wide `TICKET` analytics (revenue by airline/class/age, Q1.5-style monthly revenue/load, Q3.4-style UM rollup). **Not** for narrow lookups (those use Member A’s `IX_TICKET_flight_class_status_cov`).

### Covering columns
`booking_id`, `passenger_id`, `scheduled_flight_id`, `class_code`, `age_category_code`, `status_code`, `um_service_booked`, `fare_paid`, `um_fee_charged`, `extra_baggage_charge`, `original_departure_dt` (+ `occupies_seat` / `infant_seating` on rowstore for load factor).  
`occupies_seat` is not allowed in columnstore (35307); allowed as rowstore INCLUDE.

### Scale protocol
Build `perf.TICKET` (~2.04M rows), measure **BASE → NCCI → ROW** on the same table (cold/warm, median of 5), then recommend one strategy for dbo and drop `perf`.

### Perf scale — median elapsed ms (~2M rows)

| Metric | Cache | BASE | NCCI | ROW | Winner |
|--------|-------|------|------|-----|--------|
| custom_rev | COLD | 273 | 531 | **225** | ROW |
| custom_rev | WARM | 421 | 500 | **326** | ROW |
| q15_revenue | COLD | **428** | 469 | 431 | BASE ≈ ROW |
| q34_um | COLD | 94 | **33** | 91 | NCCI |
| narrow_seats | COLD | 5 | 5 | 5 | tie |

Cold wide-sum (custom + q15 + q34): BASE **795** / NCCI **1033** / ROW **747** → **PICK = ROW**.

custom_rev logical reads (~2M): BASE 22,636 (row) → NCCI lob/segment (batch) → ROW 17,504 (covering NCI scan).

### dbo write overhead (corrected probe — key-changing UPDATE / INSERT 5k)

| Phase | UPDATE 5k elapsed | vs BASE | INSERT 5k elapsed | vs BASE |
|-------|-------------------|---------|-------------------|---------|
| BASE | 249 ms | — | 1100 ms | — |
| NCCI | 503 ms | +102% | 1636 ms | +49% |
| ROW | 356 ms | **+43%** | 1830 ms | **+66%** |

Index size on dbo: `IX_TICKET_reporting_row` ≈ **5.3 MB**.

### Recommendation applied
Keep **`IX_TICKET_reporting_row`**. Do not keep NCCI on dbo. NCCI wins Q3.4 UM alone but loses overall cold wide score. Honest trade-off: analytic read win vs real OLTP write cost (UPDATE +43%, INSERT +66%). Do not claim write overhead is free.

### How to explain
1. Wide reporting scans vs A’s narrow capacity index.
2. Measured BASE / NCCI / ROW at ~2M before choosing.
3. ROW won overall cold wide score; NCCI rejected for dbo.
4. Write probe used real key changes, not no-op updates.
5. Cite evidence md + write overhead output for numbers.
