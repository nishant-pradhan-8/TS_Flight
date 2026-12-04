# Test Data Summary

Measured on SQL Server 2022 Docker after full drop + `01–08` rebuild (as-of 2026-11-24).

## Row counts (final verified load)

| Table | Rows |
|-------|------|
| COUNTRY | 10 |
| CITY | 14 |
| AIRPORT | 15 |
| TRAVEL_CLASS / AGE_CATEGORY / TRIP_TYPE / RESERVATION_STATUS / PAYMENT_METHOD / MEAL_SERVICE_LEVEL | 3 / 4 / 3 / 3 / 3 / 3 |
| MEAL | 14 |
| AIRLINE | 5 fictional |
| AIRLINE_CLASS_POLICY | 15 |
| AIRCRAFT / AIRCRAFT_CLASS_CAPACITY | 18 / 39 |
| FLIGHT | 62 |
| SCHEDULED_FLIGHT | 3,173 |
| SCHEDULED_FLIGHT_FARE | 7,049 |
| CUSTOMER / PASSENGER | 200 / **25,009** |
| BOOKING / TICKET | **24,509** / **78,379** |
| PAYMENT | 26,341 |
| CANCELLATION / RESCHEDULE_LOG | 4,297 / 1,776 |
| CREDIT_ENTRY / CREDIT_USAGE | 3,435 / 143 |
| CREDIT_ACCOUNT / FLIGHT_MEAL | 199 / 450 |

Exact counts: section (a) of `sql/08_verification_output.txt` (re-run 2026-12-04; all checks PASS).

## Date ranges

| Window | Purpose |
|--------|---------|
| 2025-01-01 … 2025-12-31 | Past completed schedule (assignment/ROLLUP queries) |
| 2026-01-01 … 2026-11-24 | Near-past realism |
| 2026-12-01 … 2027-12-31 | Future live cancel/reschedule demos |

## Distribution highlights (post-regeneration)

- **Trip types (bookings):** OW ≈65%, RT ≈28%, MC ≈7% (1,639 MC ≥ 1,500 target).
- **Passengers/booking:** ~52% solo; ≥40% have 2+ passengers; family parties up to airline caps.
- **2025 age mix:** ADT ≈78%, SNR ≈8%, CHD ≈12%, INF ≈2.5%; all four categories in every month; ≥300 flights carry all four ages.
- **R19:** 0 overlapping active tickets; 0 connections &lt; 2 hours.
- **Credit:** ≥100 used entries; ≥50 valid unused as-of 2026-11-24; expired unused remain but are not ~97% of the pool.
- **Passenger pool:** original 2,000 ids preserved; appended to 25,009 (~2–4 tickets/passenger on average).

## Generation method

1. **Reference (04):** static INSERTs for lookups/meals.
2. **Master (05):** geography, airlines, aircraft, flights, 200 customers, 2,000 base passengers + deterministic append to 25,009.
3. **Schedule (06):** weekday + airline interval pattern; fares from derived duration (A6).
4. **Scenarios (07a):** hand-written SC-* bookings (unchanged).
5. **Bulk (07b):** set-based plans with trip-type / pax / age mix, R19 passenger assignment, family all-4 flights, cancellations, credit usage (R17 FIFO), reschedules, Phase 11 age rebalance, Phase 12 credit integrity.
6. **Meal requests (07c):** patch ticket meal choices so coverage still has ≥1 unused meal (`COV_unused_meal` = 2 after patch).
7. **Verify (08):** orphan/R1–R19, coverage, rolled-back negative DDL, distribution FAIL checks, printed distribution tables.

Bulk script runtime on tested Docker host: roughly **6–7 minutes**.
