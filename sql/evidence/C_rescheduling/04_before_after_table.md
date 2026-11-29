# Member C — reporting index revisit (perf scale + dbo recommendation)

## Setup (schema `perf` only; dbo data untouched during measure)

- `perf.TICKET`: clustered PK, baseline NCIs (`booking_id`, `passenger_id`, `scheduled_flight_id`), Member A `IX_perf_TICKET_flight_class_status_cov` INCLUDE (`occupies_seat`).
- Unique business indexes omitted (copies reuse booking/pax/flight keys so dbo dim joins still work).
- Load: **2,037,854** rows (26× dbo 78,379).
- Phases on the **same** table: **BASE** → **NCCI** → **ROW** (NCCI dropped before ROW).
- Median of 5; **COLD** = `DROPCLEANBUFFERS`+`FREEPROCCACHE`; **WARM** = after one discard run.

`occupies_seat`: not allowed in columnstore (35307); included in rowstore cover.

## Median elapsed ms

| Metric | Cache | BASE | NCCI | ROW | Winner |
|--------|-------|------|------|-----|--------|
| custom_rev (airline/class/age) | COLD | 273 | 531 | **225** | ROW |
| custom_rev | WARM | 421 | 500 | **326** | ROW |
| q15_revenue (2025 monthly) | COLD | **428** | 469 | 431 | BASE ≈ ROW |
| q15_revenue | WARM | 409 | 457 | **405** | ROW ≈ BASE |
| q34_um (UM rollup 2025) | COLD | 94 | **33** | 91 | **NCCI** |
| q34_um | WARM | 72 | **15** | 70 | **NCCI** |
| narrow_seats (one busy flight) | COLD | 5 | 5 | 5 | tie |
| narrow_seats | WARM | 4 | ~0 | 5 | (noise) |

**Cold wide-sum** (custom + q15 + q34): BASE **795** / NCCI **1033** / ROW **747** → **PICK = ROW**.

## Logical reads (custom_rev sample on perf ~2M)

| Phase | TICKET access | Mode |
|-------|---------------|------|
| BASE | logical reads **22,636** (rowstore scan) | **Row** |
| NCCI | logical reads 0 + lob **1,587**; **Segment reads 3** | **Batch/columnstore** |
| ROW | logical reads **17,504** (covering NCI scan) | **Row** |

NCCI used fewer LOB/segment pages but higher elapsed on this join+aggregate shape. ROW cut logical reads vs BASE (~23%) and won wall-clock on custom_rev.

Index size on perf: NCCI ≈ **18 MB**; ROW cover ≈ **135 MB**.  
Index size on dbo (78,379 rows): `IX_TICKET_reporting_row` ≈ **5.3 MB** (5,320 KB).

## Write overhead (dbo.TICKET — required by FEATURE_CONTRACT)

### Invalid prior probe (do not use)

Earlier numbers (**BASE 22 / NCCI 38 = +73% / ROW 22 ≈ 0%**) used `SET fare_paid = fare_paid`. That is a no-op: rowstore NCI maintenance is skipped when key/INCLUDE values do not change, so ROW looked free while NCCI still paid columnstore cost. Wall-clock was also far below the earlier single-shot NCCI figure (~140 ms baseline). **Those figures are withdrawn.**

### Corrected probe (`04_write_overhead.sql`)

Protocol (same for BASE / NCCI / ROW; warm cache; **1 discard + median of 5**):

1. **UPDATE** — one statement sets `scheduled_flight_id`, `status_code`, `meal_id` on **5,000** tickets to values that **differ** from current (assert verified changed = 5,000). `trg_TICKET_guard` disabled only around the timed UPDATE (bulk SF moves would fail seat capacity); re-enabled every run. **ROLLBACK** each run. dbo row data unchanged.
2. **INSERT** — **5,000** `CANCELLED` tickets (Member A write-probe shape) + **ROLLBACK**.
3. Report **elapsed ms**, **CPU ms**, **logical reads** (`sys.dm_exec_requests` deltas), and reporting-index **leaf_insert/delete/update** deltas (`sys.dm_db_index_operational_stats`).

#### UPDATE 5k (reschedule-shaped) — median

| Phase | Elapsed ms | vs BASE | CPU ms | vs BASE | Logical reads | vs BASE | Reporting leaf Δ (ins / del / upd) |
|-------|------------|---------|--------|---------|---------------|---------|--------------------------------------|
| BASE | **249** | — | **507** | — | **180,372** | — | n/a |
| NCCI | **503** | **+102%** | **698** | **+38%** | **250,284** | **+39%** | **5000 / 4956 / 0** |
| ROW | **356** | **+43%** | **1069** | **+111%** | **294,389** | **+63%** | **10000 / 7397 / 0** |

#### INSERT 5k — median elapsed

| Phase | Elapsed ms | vs BASE | Reporting leaf inserts |
|-------|------------|---------|------------------------|
| BASE | **1100** | — | n/a |
| NCCI | **1636** | **+49%** | **5000** |
| ROW | **1830** | **+66%** | **5000** |

Notes:
- Leaf counters prove both reporting indexes are maintained (key changes show as delete+insert, not `leaf_update_count`).
- On this key-changing UPDATE, **ROW costs real write work** (elapsed +43%, CPU +111%, reads +63%) — not ~0%. NCCI is worse on elapsed (+102%) but cheaper than ROW on CPU/reads for this shape; INSERT elapsed favors NCCI slightly over ROW.
- Index size on dbo after apply: `IX_TICKET_reporting_row` ≈ **5.3–5.5 MB** (run-to-run page count varies after create).

## dbo recommendation (applied)

**Keep `IX_TICKET_reporting_row`** (covering rowstore). **Do not keep NCCI** on dbo.

- Wins overall cold wide score at ~2M on a clustered mirror (not a heap).
- NCCI still wins **Q3.4 UM** alone — not enough to outweigh custom_rev/q15 regressions.
- Narrow lookups stay on Member A’s cov index; reporting cover is for analytics scans.
- Trade-off (honest): rowstore is larger on disk and **does** add OLTP write cost on reschedule-shaped updates/inserts (UPDATE elapsed **+43%**, INSERT **+66%** vs BASE). NCCI is worse still on UPDATE elapsed (**+102%**) and brings unpredictable cold-cache / mixed-join cost. Prefer ROW for the analytic read win; do not claim write overhead is free.

## Evidence files

- `04_optimization_output.txt` — full run (medians, IO, scores)
- `04_perf_scale_output.txt` — short synthetic summary
- `04_write_overhead.sql` / `04_write_overhead_out.txt` — corrected dbo BASE / NCCI / ROW 5k UPDATE+INSERT probe
- `custom_rev_BASE.sqlplan` / `custom_rev_NCCI.sqlplan` — pointers to IO proof (sqlcmd truncated full XML)
- `custom_rev_ROW.sqlplan` / `custom_rev_AFTER.sqlplan` — complete dbo plan using `IX_TICKET_reporting_row` (row mode, index scan)
