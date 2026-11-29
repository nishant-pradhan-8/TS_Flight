# ISSUES / Assumptions

| ID | Topic | Resolution |
|----|-------|------------|
| I01 | SQL Server version placeholder in DDL.md | Filled as SQL Server 2022 CU28 Developer Edition (Linux Docker). Scripts avoid post-2022-only features. |
| I02 | Timezone per airport city | Chose **+08:00 consistently** for all DATETIMEOFFSET values for reproducibility. Documented in README. |
| I03 | PASSENGER DOB vs GETDATE() | CK uses fixed as-of date `2026-11-24` (deterministic). |
| I04 | Helper table `_FLIGHT_DURATION` | **Resolved — dropped.** Planned block minutes exist only as script-local `@Flights` / `@FlightDur` while generating meals and `arrival_dt`. After load, duration is always `DATEDIFF(MINUTE, departure_dt, arrival_dt)` (A6). `05` drops `_FLIGHT_DURATION` if an older build left it behind. |
| I05 | R5 original flight after reschedule | Verified: `08_verification.sql` checks `R5_wrong_fare_paid_rescheduled` (fare vs first `RESCHEDULE_LOG.old_scheduled_flight_id`) and `R5_reschedule_orig_sf_ambiguous` (rescheduled tickets whose `original_departure_dt`+airline matches >1 SF). Both PASS with 0 bad rows on the loaded DB — the timestamp-collision risk does not occur in this dataset. |
| I06 | Bulk generator vs hand scenarios | Bulk uses set-based generation + Phase 10–12 fixups (age, fare, capacity, UM, payment/cancel, R19, credit clamp). Scenarios remain hand-labelled in `07a` (unchanged this regeneration). |
| I07 | CREDIT_USAGE after payment realignment | Scenario SC-052 (partial) and SC-057/SC-058 (fully used) are seeded in `07a`. Bulk BK% credit payments are rebuilt in Phases 8/10/12 without overdrawing (R17). `R17_credit_situations_coverage` asserts all four R17 situations exist. |
| I12 | SC-058 payment before credit issue | **Fixed.** Next equal-fare flight after SC-057 was only ~1 day later, so `DATEADD(DAY,-14,dep)` landed before SC-057 `issue_date`. `07a` now clamps SC-058 booking/payment to on/after issue. Live row patched. `08` adds `R17_credit_before_issue`. |
| I08 | sqlcmd QUOTED_IDENTIFIER | Persisted computed columns require `sqlcmd -I` / `SET QUOTED_IDENTIFIER ON`. Documented in README. |
| I09 | Bulk data uniformity (pre-regen) | **Resolved.** Regenerated passenger pool (05 append → 25,009) and `07b` for trip-type / multi-pax / age / R19 / credit-usage mix. Schema (02/03), reference (04), and `07a` left unchanged. |
| I10 | 2027 INF/CHD thinner than 2025 | **Accepted.** DIST checks enforce 2025 monthly age mix and ≥300 all-four flights. 2026 is close to targets; 2027 future demo inventory stays adult-heavy. Not failing verification. |
| I11 | SC-052 / SC-058 not live-future | Credit-usage demos are on **2025** flights (CONFIRMED historically). Live cancel/reschedule demos use SC-001…021 and SC-040…047. |

## Regeneration checklist (data-quality pass)

| Item | Status |
|------|--------|
| Passenger pool 20k–30k; keep ids 1–2000; append synthetic | **DONE** (25,009) |
| Trip mix ~60–70% OW / 25–30% RT / 5–8% MC (≥1,500 MC) | **DONE** |
| Multi-pax bookings (≥40% with 2+) + family compositions | **DONE** |
| 2025 age mix + all four ages every month | **DONE** |
| ≥300 flights in 2025 with all four ages | **DONE** (510) |
| R19 no overlaps / ≥2h connections | **DONE** (0 bad rows) |
| Credit ≥100 used + ≥50 valid unused; R17 FIFO | **DONE** |
| Tickets 60k–100k; deterministic; R1–R18 kept | **DONE** (78,379) |
| Verification R19 + DIST_* FAIL checks + printed tables | **DONE** |
| SC gap docs + live cancel/reschedule lists | **DONE** (see TEST_SCENARIOS.md) |
| Update README / TEST_DATA_SUMMARY / ISSUES | **DONE** |
| Full drop + 01–08 rebuild; all checks PASS | **DONE** |
| Tighten 2027 INF/CHD to 2025-like ranges | **NOT DONE** (see I10) |
| Change schema 02/03, reference 04, or rewrite 07a | **NOT DONE** (intentionally untouched) |
