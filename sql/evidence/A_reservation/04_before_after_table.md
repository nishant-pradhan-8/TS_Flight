# Member A optimization evidence summary

## INCLUDE column
Persisted computed column `occupies_seat` **can** be an INCLUDE column — `IX_TICKET_flight_class_status_cov` created with `INCLUDE (occupies_seat)`.

## Availability query (busiest flight) — STATISTICS IO and timing
Source: `04_optimization_output.txt` (STATISTICS IO at lines 53 and 135; timing table at lines 77–82 and 160–169).

| Measure | Before | After |
|---------|--------|-------|
| TICKET logical reads, busy flight | 981 | 4 |
| TICKET physical reads, busy flight | 4 | 1 |
| Read-ahead reads, busy flight | 488 | 0 |
| Median elapsed, busy flight (ms) | 4 | 0 |
| Median elapsed, typical flight (ms) | 4 | 0 |

## Capacity-shaped count (busy flight, class E)
| Measure | Before | After |
|---------|--------|-------|
| Median elapsed, capacity-style count (ms) | 5 | 0 |

## Write overhead (5,000 CANCELLED ticket inserts + rollback)
| Phase | Elapsed ms |
|-------|------------|
| BEFORE | 627 |
| AFTER | 679 (about +8%) |

This is a single measurement (min = max in the timing table), not a median of several runs.

Write cost rose ~8% (index maintenance), while logical reads on the busy-flight query dropped by ~977 (981 to 4).

Timings are coarse (most values are 0–5 ms), so the logical-read counts are the more reliable evidence.

## Index size
| Index | Size | Rows |
|-------|------|------|
| IX_TICKET_flight_class_status_cov | 2,384 KB | 78,379 |

## Plans
- `avail_busy_BEFORE.sqlplan` — baseline index path: Index Seek on `IX_TICKET_scheduled_flight_id` plus a Key Lookup on `TICKET` (the lookup is about 91% of the estimated cost).
- `avail_busy_AFTER.sqlplan` — recaptured on 2026-12-06 as an actual plan of the same busy-flight query against the current `TSI_DB`: a single Index Seek on `IX_TICKET_flight_class_status_cov`, **no Key Lookup** (estimated cost 0.0035 vs 0.18 BEFORE).
- `avail_busy_AFTER_superseded.sqlplan` (and `avail_busy_AFTER_raw.txt`) — the original AFTER capture. It still shows `IX_TICKET_scheduled_flight_id` with a Key Lookup, so it does not reflect the covering index and is not cited.
