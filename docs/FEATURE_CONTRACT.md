# FEATURE CONTRACT (binding for Members A, B, C)

Applies to the TSI_DB database (SQL Server 2022, already built and loaded; baseline tag data-baseline-v2; 08_verification.sql passes). Read /sql/02_tables.sql and /docs/DATA_DICTIONARY.md for exact table/column names; they are the source of truth. If anything here conflicts with the schema, stop and record it in /docs/FEATURE_ISSUES.md instead of guessing.

## 1. Ground rules
- Add ONLY the objects listed in your member prompt. Do not alter other tables, other members' objects, or any data. Do not remove or change existing baseline indexes or constraints.
- Feature scripts contain `USE TSI_DB; GO` right after the header comment (so they run in the right database from SSMS no matter which database is selected) and NO `CREATE DATABASE`. All scripts are re-runnable (CREATE OR ALTER for procs/triggers/views; DROP IF EXISTS then CREATE for types, indexes, constraints).
- Every script starts with SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON. Sessions that run DML on tables with indexed views or computed-column indexes need ARITHABORT ON, ANSI_WARNINGS ON, ANSI_PADDING ON, CONCAT_NULL_YIELDS_NULL ON, NUMERIC_ROUNDABORT OFF (sqlcmd needs -I).
- Folders: /sql/features/<A_reservation|B_cancellation_credit|C_rescheduling>/ with 01_constraint.sql, 02_procedure.sql, 03_trigger.sql, 04_optimization.sql; tests in /sql/tests/<member>_*.sql; evidence (plans, outputs) in /sql/evidence/<member>/.
- Test data is never committed: all tests run inside transactions that are ROLLED BACK. The only permanent changes are the objects you create.
- Never claim something was executed or passed unless you ran it. If you cannot execute SQL, say so and mark it NOT EXECUTED.

## 2. Naming, errors, style
- Procedures usp_*, triggers trg_*, functions fn_*, views vw_*, indexes IX_*/UQ_*, constraints CK_*; sequences seq_*.
- Error ranges: A = 50100-50199, B = 50200-50299, C = 50300-50399. Raise with THROW <number>, 'CODE: readable message including key values', 1. Triggers also use THROW.
- Procedures: SET NOCOUNT ON; SET XACT_ABORT ON; BEGIN TRY/CATCH; open a transaction ONLY if @@TRANCOUNT = 0 and roll back only if you opened it; always rethrow with THROW. Set-based logic; no cursors or row loops unless unavoidable (and then justify in a comment).
- Date/time parameter: every procedure takes @RequestDateTime DATETIMEOFFSET(0) = NULL, treated as ISNULL(@RequestDateTime, SYSDATETIMEOFFSET()). Tests and demos always pass fixed values (project as-of date 2026-11-24, offset +08:00). Never call GETDATE()/SYSDATETIMEOFFSET() anywhere except that default.
- Triggers: AFTER INSERT/UPDATE, set-based over inserted/deleted, first lines `IF @@ROWCOUNT = 0 RETURN; SET NOCOUNT ON;`, use UPDATE(col) to skip irrelevant column changes, never UPDATE the same table inside its own trigger (no recursion).
- Concurrency: when a procedure checks capacity or credit balance, lock the relevant rows first (UPDLOCK, HOLDLOCK on the SCHEDULED_FLIGHT_FARE row for (flight, class), or on the CREDIT_ENTRY rows), acquiring locks in ascending key order to avoid deadlocks.
- Every object has a header comment: purpose, business rules enforced, parameters, error codes, 3-5 lines "how to explain this in a presentation", and the list of tests that cover it. Readable T-SQL a student can explain line by line.

## 3. Binding business definitions
- Age on a date d = DATEDIFF(YEAR, dob, d) - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, dob, d), dob) > d THEN 1 ELSE 0 END, where d = CAST(flight departure_dt AS DATE) of the ticket's flight. Age category = row of AGE_CATEGORY whose min_age/max_age contains the age.
- Active ticket = status_code IN ('CONFIRMED','RESCHEDULED'). Seat-occupying = active AND occupies_seat = 1 (in-lap infants occupy no seat).
- One airline per booking: every ticket's flight must belong to BOOKING.airline_id.
- Passenger cap: DISTINCT passengers of a booking (infants included, any ticket status) <= AIRLINE.max_pax_per_booking when not NULL.
- Accompanying adult for a ticket = a DIFFERENT passenger aged >= 18 (on the departure date) with an active ticket on the same booking and same segment_no.
- Unaccompanied rules (passenger with no accompanying adult): age 0-6 rejected; age 7-12 allowed only if the airline offers UM and um_service_booked = 1 (mandatory, fee = AIRLINE.um_fee); age 13-16 may book UM only if the airline offers it; age >= 17 needs none. UM may be booked only for ages 7-16 and only when unaccompanied. If the airline has no UM service, anyone aged <= 12 must have an accompanying adult.
- Wheelchair only if AIRLINE.offers_wheelchair = 1. A ticket's meal must exist in FLIGHT_MEAL for the ticket's flight; child meals (MEAL.is_child_meal = 1) only for ages 2-11; infants (age < 2) take no meal.
- Fare: base = SCHEDULED_FLIGHT_FARE.base_adult_fare for (flight, class). Percentage: ADT 100; CHD AIRLINE.child_fare_pct; SNR AIRLINE.senior_fare_pct; INF with infant_seating = 'SEAT' uses the child percentage; INF 'LAP' uses AIRLINE.infant_lap_fare_pct. fare_paid = ROUND(base * pct / 100, 2) (snapshot). Extra baggage charge = extra_baggage_kg * AIRLINE.extra_baggage_price_per_kg. UM fee charged = AIRLINE.um_fee when um_service_booked = 1 else 0. Total ticket value = fare_paid + um_fee_charged + extra_baggage_charge + SUM(RESCHEDULE_LOG.reschedule_fee + fare_difference_charged) for that ticket.
- Lap infants: each lap infant ticket links (lap_adult_ticket_id) to an ADULT (age >= 18) ticket on the same booking and same segment_no; one lap infant per adult.
- Trip types: OW = 1 segment; RT = 2 segments, segment 2 reverses segment 1 (origin/destination swapped); MC = 2 or more segments forming a connected chain. Every passenger has a ticket for every segment, in the same class.
- Gap rule (matches data check R19): for any two active tickets of the same passenger, the later flight must depart at least 2 hours after the earlier flight arrives. This applies across all of a passenger's bookings, and to every booking and reschedule operation.
- 24-hour rule: let hours = departure of the ticket's CURRENT flight minus request time. hours >= 24 -> credit; hours < 24 -> whole ticket value forfeited. Exactly 24:00:00 counts as credit. Never any cash refund.
- Credit: stored as CREDIT_ENTRY (expiry_date = issue_date + 1 year, persisted). Credit may be used only by the SAME customer, on or after issue_date and within validity, never beyond amount_issued. For the exact validity predicate, COPY the predicates of checks R17_credit_before_issue, R17_credit_after_expiry and R17_credit_overdraw from /sql/08_verification.sql and use them everywhere. Credit is applied earliest-expiry-first (procedure logic, not a trigger rule).
- Reschedule: same airline, same origin and destination airports, same class, seat available, new departure within 1 year after TICKET.original_departure_dt (copy predicate of check R16_reschedule_route_or_window), fee = AIRLINE_CLASS_POLICY.reschedule_fee for (airline, class) plus fare difference = ROUND((new_base − old_base) × booking fare pct, 2) when new_base > old_base else 0 (same ADT/CHD/SNR/INF LAP|SEAT percentages as fare_paid; 07b Phase 9 used 100% for INF — corrected in usp_RescheduleTicket). original_departure_dt and fare_paid never change on a reschedule.

## 4. Interfaces between members
- A owns table type dbo.TicketLineType and procedure usp_CreateBooking. A's booking procedure may pay with credit by inserting a PAYMENT (method CREDIT_ACCOUNT) plus CREDIT_USAGE rows; B's trigger must accept exactly those inserts.
- B owns usp_CancelTicket(@ticket_id INT, @RequestDateTime DATETIMEOFFSET(0) = NULL), returning one result row: ticket_id, outcome ('CREDIT' or 'FORFEITED'), total_value, credit_issued, forfeited_amount, credit_expiry_date (NULL when forfeited).
- C's usp_RescheduleTicket calls dbo.usp_CancelTicket when the request is < 24 hours before departure. If it does not exist yet, tests for that branch print SKIPPED (not FAIL).
- A's trigger trg_TICKET_guard fires on every TICKET insert/update, including B's cancellation updates and C's reschedule updates. C's procedure must therefore change scheduled_flight_id, status_code and meal_id in ONE UPDATE statement so the trigger sees a consistent final row.
- Deployment order: A, then B, then C.

## 5. Testing standard (each member)
- Files /sql/tests/<member>_constraint.sql, _procedure.sql, _trigger.sql. Each test: its own BEGIN TRAN ... ROLLBACK inside TRY/CATCH; prints one line `PASS|FAIL <test id> <description> expected=<...> actual=<...>`. Negative tests assert the specific error NUMBER.
- Create temporary customers/passengers inside the test transaction; pick flights by query (future flights from 2026-12-01, same airline/route as needed); do not hard-code identity values.
- Trigger tests bypass the procedure with raw INSERT/UPDATE to prove the trigger alone enforces the rule.
- Before the first test, snapshot COUNT(*) and CHECKSUM_AGG(BINARY_CHECKSUM(*)) of TICKET, BOOKING, PAYMENT, CANCELLATION, CREDIT_ENTRY, CREDIT_USAGE, RESCHEDULE_LOG, PASSENGER; after all tests, compare: they must be identical. Then run /sql/08_verification.sql: no FAIL lines.
- Prove each trigger is consistent with the existing data: express each trigger check as a plain SELECT over the whole table; it must return 0 rows on the baseline. If a sub-check returns rows, do NOT alter data; report it and exclude or relax that sub-check with a comment.
- Concurrency scripts (two-session, manual) are written but marked NOT EXECUTED unless you can really run two sessions.

## 6. Optimization evidence standard
- Pick the measured queries (named in the member prompt) and record BEFORE, create the optimization, record AFTER. Use SET STATISTICS IO, TIME ON; on this dev instance run DBCC DROPCLEANBUFFERS and DBCC FREEPROCCACHE before each timed run; run 5 times, report the median elapsed ms; report logical reads per table, and plan shape (seek/scan, key lookups, row vs batch mode). Save before/after actual plans as .sqlplan in /sql/evidence/<member>/.
- Also measure the write overhead (e.g. insert/update/rollback of N rows) and index/object size (sys.dm_db_partition_stats).
- If the improvement at baseline volume is within noise (< 20% or < ~100 logical reads), ALSO repeat the test on a scratch copy of the table(s) in schema `perf` loaded deterministically to a larger size (1-5 million rows), clearly labelled as a synthetic scale test; drop schema `perf` when finished. Never modify dbo data for this.
- Report honestly, including when an optimization gives little benefit; explain the trade-offs.

## 7. Final report (print at the end of your work)
Per deliverable (constraint, procedure, trigger, optimization): object names, file paths, number of tests PASS/FAIL/SKIPPED/NOT EXECUTED, assumptions you had to make, deviations from the prompt, and open issues. For the optimization: the before/after table. Close with a DONE / PARTIAL / NOT DONE list.