# Member A optimization evidence summary

## INCLUDE column
Persisted computed column `occupies_seat` **can** be an INCLUDE column — `IX_TICKET_flight_class_status_cov` created with `INCLUDE (occupies_seat)`.

## Availability query (busiest flight) — STATISTICS IO
| Phase | Logical reads (TICKET) | Median elapsed ms (5 runs, cold cache) |
|-------|------------------------|----------------------------------------|
| BEFORE | 981 | 4 |
| AFTER | 4 | 0 |

## Capacity-shaped count (busy flight, class E)
| Phase | Median elapsed ms |
|-------|-------------------|
| BEFORE | 4 |
| AFTER | 0 |

## Write overhead (5,000 CANCELLED ticket inserts + rollback)
| Phase | Elapsed ms |
|-------|------------|
| BEFORE | 627 |
| AFTER | 679 |

Write cost rose ~8% (index maintenance), while read path dropped ~977 logical reads (key lookups eliminated / covering seek).

## Plans
- `avail_busy_BEFORE.sqlplan` — baseline index path (`IX_TICKET_scheduled_flight_id` + lookups)
- `avail_busy_AFTER.sqlplan` — covering index `IX_TICKET_flight_class_status_cov`, **no KeyLookup**

Index size: ~2384 KB for 78,379 rows.
