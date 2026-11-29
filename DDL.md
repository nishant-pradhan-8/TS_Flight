# ROLE
You are a senior SQL Server database engineer. Build the complete database layer (DDL, constraints, indexes, reference data, master data, test data, verification) for a university group assignment (Advanced Database Systems, distinction target). Follow this specification exactly. Quality, correctness and explainability matter more than speed.

# TARGET ENVIRONMENT
- Microsoft SQL Server, T-SQL only. Version/edition: [FILL IN: output of SELECT @@VERSION]. Do not use features unavailable in that version.
- If you can execute SQL against a SQL Server instance (e.g. Docker mcr.microsoft.com/mssql/server), run every script and fix errors. If you cannot, say so clearly at the end and do a careful manual syntax/dependency review instead. Never claim a script was tested if it was not.

# SCOPE BOUNDARY
IN SCOPE: database creation, 28 tables, constraints, indexes, lookup data, master data, scenario test data, bulk test data, verification scripts, documentation files listed below.
OUT OF SCOPE (do NOT create): triggers, stored procedures, functions that enforce rules, the assignment queries, database users/roles, optimization experiments. These are done later by team members. Cross-table business rules therefore are NOT enforced in the DB yet, so the test data you generate MUST already satisfy every rule listed in section 6 by construction.
If you find a conflict or gap in this spec, do NOT silently change the design. Record it in `docs/ISSUES.md` with your proposed resolution and continue with the most conservative interpretation.

# GENERAL CONVENTIONS
- Database name: TSI_DB. Schema: dbo. Tables UPPER_SNAKE_CASE singular; columns snake_case.
- Name EVERY constraint explicitly: PK_<table>, FK_<table>_<reftable>[_role], UQ_<table>_<cols>, CK_<table>_<rule>, DF_<table>_<col>. No system-generated names.
- All FKs: NO ACTION (avoid multiple cascade paths). No cascade deletes.
- Money: DECIMAL(10,2) unless stated; single currency SGD (no currency column).
- Timestamps: DATETIMEOFFSET(0). Dates: DATE.
- Scripts must be re-runnable (drop-if-exists in reverse dependency order, then create). Use GO batch separators, SET NOCOUNT ON, and comment headers explaining each section.
- Test data must be DETERMINISTIC (identical on every run): no NEWID() or unseeded RAND(). Use fixed seeds or arithmetic/hash expressions (e.g. ABS(CHECKSUM(n * 7919)) % k) over a numbers CTE.
- Fixed "as-of" date for the project: 2026-11-24. Never use GETDATE()/SYSDATETIMEOFFSET() in data scripts to place flights or bookings; use fixed literals so results are reproducible. Defaults like registered_at may use SYSDATETIMEOFFSET().
- Singapore time zone offset is +08:00; use the correct offset per airport city where it matters, or use +00:00 consistently and document the choice in the README. Arrival must always be after departure.

# BUSINESS CONTEXT (so you understand the model)
Travel Safe International (TSI), Singapore, is a global distribution company selling tickets for multiple airlines. Classes: First, Business, Economy. Trip types: One-way, Round-trip, Multi-city. Fares depend on passenger age category. Unaccompanied minor (UM) service exists on some airlines. Cancellation gives NO cash refund: the amount goes to a credit account valid 1 year; cancelling or rescheduling less than 24 hours before departure forfeits the whole ticket value. Rescheduling (same origin/destination) is allowed with extra charges, within 1 year of the original date.

# 1. TABLES (create all 28, in dependency order)
Format: column TYPE [NN = NOT NULL] [constraints]. PK/FK/UK/CK noted.

## Reference / lookup
COUNTRY: country_id INT IDENTITY PK; country_name VARCHAR(60) NN UK.
TRAVEL_CLASS: class_code CHAR(1) PK; class_name VARCHAR(20) NN UK. (F=First, B=Business, E=Economy)
AGE_CATEGORY: age_category_code CHAR(3) PK; category_name VARCHAR(10) NN UK; min_age TINYINT NN; max_age TINYINT NULL. Rows: INF(0-1) Infant, CHD(2-12) Child, ADT(13-64) Adult, SNR(65-NULL) Senior. CK max_age IS NULL OR max_age >= min_age.
TRIP_TYPE: trip_type_code CHAR(2) PK; trip_type_name VARCHAR(20) NN UK. (OW One-way, RT Round-trip, MC Multi-city)
RESERVATION_STATUS: status_code VARCHAR(12) PK; status_description VARCHAR(100) NN. Rows: CONFIRMED, CANCELLED, RESCHEDULED, each with a meaningful description.
PAYMENT_METHOD: payment_method_code VARCHAR(15) PK; method_name VARCHAR(30) NN UK. Rows: CARD, CASH, CREDIT_ACCOUNT.
MEAL_SERVICE_LEVEL: service_level_code VARCHAR(12) PK; level_name VARCHAR(30) NN; min_duration_min SMALLINT NN (inclusive); max_duration_min SMALLINT NULL (exclusive, NULL=open-ended). Rows: REFRESHMENT 0-120, SINGLE_MEAL 120-300, MULTI_MEAL 300-NULL. CK max > min when not null. (Logical lookup only: NO FK to flights; applied via derived duration.)
MEAL: meal_id INT IDENTITY PK; meal_name VARCHAR(60) NN UK; meal_category VARCHAR(15) NN CK IN ('Vegetarian','Non-Vegetarian'); is_child_meal BIT NN DEFAULT 0.

## Geography
CITY: city_code CHAR(3) PK; city_name VARCHAR(60) NN; country_id INT NN FK->COUNTRY.
AIRPORT: airport_code CHAR(3) PK; airport_name VARCHAR(80) NN UK; city_code CHAR(3) NN FK->CITY.

## Airline, aircraft
AIRLINE: airline_id INT IDENTITY PK; airline_code VARCHAR(3) NN UK; airline_name VARCHAR(60) NN UK; max_pax_per_booking TINYINT NULL (NULL = no cap; CK > 0 when not null); child_fare_pct DECIMAL(5,2) NN CK BETWEEN 0 AND 100; senior_fare_pct DECIMAL(5,2) NN CK BETWEEN 0 AND 100; infant_lap_fare_pct DECIMAL(5,2) NN CK BETWEEN 10 AND 15; offers_um_service BIT NN DEFAULT 0; um_fee DECIMAL(8,2) NULL CK (um_fee >= 0); offers_wheelchair BIT NN DEFAULT 0; extra_baggage_price_per_kg DECIMAL(6,2) NN CK >= 0.
  Table-level CK: offers_um_service = 0 OR um_fee IS NOT NULL.
AIRLINE_CLASS_POLICY: airline_id INT FK->AIRLINE, class_code CHAR(1) FK->TRAVEL_CLASS, composite PK (airline_id, class_code); free_baggage_kg DECIMAL(5,1) NN CK >= 0; reschedule_fee DECIMAL(8,2) NN CK >= 0.
AIRCRAFT: aircraft_code VARCHAR(10) PK; airline_id INT NN FK->AIRLINE; model_name VARCHAR(40) NN.
AIRCRAFT_CLASS_CAPACITY: aircraft_code FK->AIRCRAFT, class_code FK->TRAVEL_CLASS, composite PK; seat_capacity SMALLINT NN CK > 0.

## Flights, fares, meals on flights
FLIGHT: flight_id INT IDENTITY PK; airline_id INT NN FK->AIRLINE; flight_number VARCHAR(8) NN; origin_airport_code CHAR(3) NN FK->AIRPORT; destination_airport_code CHAR(3) NN FK->AIRPORT; UQ (airline_id, flight_number); CK origin <> destination.
SCHEDULED_FLIGHT: scheduled_flight_id INT IDENTITY PK; flight_id INT NN FK->FLIGHT; aircraft_code VARCHAR(10) NN FK->AIRCRAFT; departure_dt DATETIMEOFFSET(0) NN; arrival_dt DATETIMEOFFSET(0) NN; UQ (flight_id, departure_dt); CK arrival_dt > departure_dt. Duration is NOT stored (derived via DATEDIFF).
SCHEDULED_FLIGHT_FARE: scheduled_flight_id FK->SCHEDULED_FLIGHT, class_code FK->TRAVEL_CLASS, composite PK; base_adult_fare DECIMAL(10,2) NN CK > 0.
FLIGHT_MEAL: flight_id FK->FLIGHT, meal_id FK->MEAL, composite PK.

## People
CUSTOMER: customer_id INT IDENTITY PK; full_name VARCHAR(80) NN; email VARCHAR(100) NN UK; phone VARCHAR(20) NULL; registered_at DATETIMEOFFSET(0) NN DEFAULT SYSDATETIMEOFFSET().
PASSENGER: passenger_id INT IDENTITY PK; first_name VARCHAR(40) NN; last_name VARCHAR(40) NN; date_of_birth DATE NN; passport_number VARCHAR(20) NN UK. (A CK that DOB <= today is not possible deterministically; enforce DOB <= '2026-11-24' via CK or note in ISSUES.)

## Reservation
BOOKING: booking_id INT IDENTITY PK; booking_ref VARCHAR(10) NN UK; customer_id INT NN FK->CUSTOMER; airline_id INT NN FK->AIRLINE (one airline per booking); trip_type_code CHAR(2) NN FK->TRIP_TYPE; booking_datetime DATETIMEOFFSET(0) NN.
TICKET (one passenger on one segment): ticket_id INT IDENTITY PK; booking_id INT NN FK->BOOKING; passenger_id INT NN FK->PASSENGER; segment_no TINYINT NN CK >= 1; scheduled_flight_id INT NN FK->SCHEDULED_FLIGHT (current flight; changes on reschedule); class_code CHAR(1) NN FK->TRAVEL_CLASS; age_category_code CHAR(3) NN FK->AGE_CATEGORY (SNAPSHOT at booking, computed from DOB on the segment departure date at booking time; deliberate denormalization); infant_seating VARCHAR(4) NULL CK IN ('LAP','SEAT'); lap_adult_ticket_id INT NULL FK->TICKET (self-reference); status_code VARCHAR(12) NN FK->RESERVATION_STATUS; original_departure_dt DATETIMEOFFSET(0) NN (departure of the originally booked flight; never changes); fare_paid DECIMAL(10,2) NN CK >= 0 (snapshot of the base ticket fare after age/infant pricing); meal_id INT NULL FK->MEAL; wheelchair_requested BIT NN DEFAULT 0; um_service_booked BIT NN DEFAULT 0; um_fee_charged DECIMAL(8,2) NN DEFAULT 0 CK >= 0; extra_baggage_kg DECIMAL(5,1) NN DEFAULT 0 CK >= 0; extra_baggage_charge DECIMAL(8,2) NN DEFAULT 0 CK >= 0; occupies_seat AS (CASE WHEN infant_seating='LAP' THEN 0 ELSE 1 END) PERSISTED.
  Constraints: UQ (booking_id, passenger_id, segment_no).
  Same-row CKs (each separately named):
   - infant_seating NOT NULL iff age_category_code = 'INF'.
   - lap_adult_ticket_id NOT NULL iff infant_seating = 'LAP'.
   - um_service_booked = 0 implies um_fee_charged = 0.
   - extra_baggage_kg = 0 implies extra_baggage_charge = 0.
   - lap_adult_ticket_id <> ticket_id.
  Filtered unique index: UQ on lap_adult_ticket_id WHERE lap_adult_ticket_id IS NOT NULL (each adult carries at most one lap infant).
RESCHEDULE_LOG: reschedule_id INT IDENTITY PK; ticket_id INT NN FK->TICKET; old_scheduled_flight_id INT NN FK->SCHEDULED_FLIGHT; new_scheduled_flight_id INT NN FK->SCHEDULED_FLIGHT; requested_datetime DATETIMEOFFSET(0) NN; reschedule_fee DECIMAL(8,2) NN CK >= 0; fare_difference_charged DECIMAL(10,2) NN CK >= 0; CK old <> new.

## Payment, cancellation, credit
PAYMENT: payment_id INT IDENTITY PK; booking_id INT NN FK->BOOKING; payment_method_code VARCHAR(15) NN FK->PAYMENT_METHOD; amount DECIMAL(10,2) NN CK > 0; payment_datetime DATETIMEOFFSET(0) NN; payment_purpose VARCHAR(10) NN CK IN ('BOOKING','RESCHEDULE').
CANCELLATION: cancellation_id INT IDENTITY PK; ticket_id INT NN FK->TICKET UQ (cancelled at most once); cancelled_datetime DATETIMEOFFSET(0) NN; credit_issued DECIMAL(10,2) NN CK >= 0; forfeited_amount DECIMAL(10,2) NN CK >= 0. Table CKs: credit_issued = 0 OR forfeited_amount = 0; credit_issued + forfeited_amount > 0.
CREDIT_ACCOUNT: credit_account_id INT IDENTITY PK; customer_id INT NN FK->CUSTOMER UQ (one account per customer); opened_date DATE NN.
CREDIT_ENTRY: credit_entry_id INT IDENTITY PK; credit_account_id INT NN FK->CREDIT_ACCOUNT; cancellation_id INT NN FK->CANCELLATION UQ; amount_issued DECIMAL(10,2) NN CK > 0; issue_date DATE NN; expiry_date AS DATEADD(YEAR,1,issue_date) PERSISTED.
CREDIT_USAGE: credit_entry_id FK->CREDIT_ENTRY, payment_id FK->PAYMENT, composite PK; amount_applied DECIMAL(10,2) NN CK > 0. (Remaining credit is derived, not stored.)

# 2. INDEXES (script 03)
Create non-clustered indexes on foreign-key columns that are used for joins (TICKET.booking_id, passenger_id, scheduled_flight_id; SCHEDULED_FLIGHT.flight_id, aircraft_code; FLIGHT origin/destination; BOOKING.customer_id, airline_id; CITY.country_id; AIRPORT.city_code; etc.) plus the filtered unique index on TICKET.lap_adult_ticket_id. Do NOT create performance-optimization indexes aimed at specific queries or "optimization strategy" demos; the team will design those later and needs a clean baseline. Add a comment in 03_indexes.sql saying so and listing baseline indexes only.

# 3. REFERENCE DATA (script 04)
Fully populate: TRAVEL_CLASS, AGE_CATEGORY, TRIP_TYPE, RESERVATION_STATUS, PAYMENT_METHOD, MEAL_SERVICE_LEVEL, MEAL.
MEAL: at least 12 meals; at least 5 Vegetarian and 5 Non-Vegetarian (e.g. chicken, beef, fish/seafood, lamb-style dishes), at least 2 child meals (is_child_meal=1), and AT LEAST 2 MEALS THAT NO TICKET EVER REQUESTS AND (ideally) are not offered on any flight beyond the minimum, so the "meals not requested by any passenger" query has results.

# 4. MASTER DATA (script 05)
- GEOGRAPHY: 12-15 cities in 8-10 countries including Singapore. Use ONLY accurate, real IATA codes for airports and cities and correct country mappings. If you are not certain a code is correct, do not use it. Some countries must have more than one city/airport so that "distinct countries" differs from "count of flights". Document any metropolitan-code usage.
- AIRLINES: 5 FICTIONAL airlines (do NOT use real airline brands or imply real airline policies; label them fictional in the README). All parameters are illustrative and must vary: at least one with max_pax_per_booking = 10, one with a different cap, one NULL (no cap); at least 3 offering UM service (with fees) and at least 1 not offering it; mixed wheelchair availability; infant_lap_fare_pct values between 10 and 15 that differ by airline; different child/senior percentages.
- AIRLINE_CLASS_POLICY: a row for every airline x class (3 classes), with sensible free baggage (First > Business > Economy) and reschedule fees (First > Business > Economy).
- AIRCRAFT: 3-4 per airline, with realistic-looking illustrative model names (no need to be exact specs). AIRCRAFT_CLASS_CAPACITY: some aircraft have all 3 classes, some only Business+Economy or Economy only. Capacities modest (e.g. First 8-12, Business 20-40, Economy 80-180) so that "sold out" scenarios are achievable.
- FLIGHTS: 40-60 recurring flights across the 5 airlines. Ensure: several routes served by 2+ airlines (needed for the "most frequently travelled airline for a route" query); at least one route with a flight under 2h, several 2-5h, several over 5h (so all meal service levels occur); several flights to the same destination city code with different durations (needed for "sorted by least duration").
- FLIGHT_MEAL: each flight offers meals consistent with its duration band (refreshment-only flights offer few/light options; multi-meal flights offer more). Include child meals on some flights.
- CUSTOMERS: 150-250 (deterministic names/emails). PASSENGERS: 1,500-3,000 with DOBs spread so every age category is well represented, including edge ages: exactly 1, 2, 7, 11, 12, 13, 16, 17, 18, 64, 65 relative to flight dates. Passport numbers unique.
Use plausible but clearly synthetic personal data. No real people.

# 5. SCHEDULED FLIGHTS AND FARES (script 06)
- Generate scheduled flights for all flights across TWO windows: (a) all of calendar year 2025 (past, completed; required by the 2025-based assignment queries; every airline must have a healthy number of 2025 flights, with unequal counts per airline and per month so ROLLUP output is interesting), and (b) 2026-12-01 to 2027-12-31 (future; needed for live cancellation/reschedule demos). Also include some flights between 2026-01-01 and 2026-11-24 (past) for realism.
- departure/arrival must be consistent with a plausible duration for the route and the meal-service band.
- Assign aircraft belonging to the SAME airline as the flight. An aircraft must not be double-booked at overlapping times.
- SCHEDULED_FLIGHT_FARE: one row per class that the assigned aircraft actually has capacity for. base_adult_fare must increase with class (First > Business > Economy) and with route length. Use illustrative values.

# 6. BUSINESS RULES THE DATA MUST ALREADY SATISFY (script 07)
The data scripts must produce zero violations of any rule below (the verification script will prove this).
R1 A booking's airline = the airline of every flight on its tickets. Aircraft airline = flight airline.
R2 Each booking has >= 1 ticket and >= 1 payment. Passenger count per booking (DISTINCT passengers, INCLUDING infants) <= airline.max_pax_per_booking when not NULL.
R3 Trip types: OW = 1 segment; RT = 2 segments where segment 2 reverses segment 1 (origin/destination swapped) and departs after segment 1 arrives; MC = 2 or more segments with each departing after the previous arrives and (for realism) a connected chain of cities. Every passenger in a booking has a ticket for every segment, with identical class across segments.
R4 Age category snapshot is correct: computed from passenger DOB on the departure date of the ORIGINALLY booked segment flight (use original_departure_dt date; age = full years completed).
R5 Fares: base from SCHEDULED_FLIGHT_FARE for the ticket's class on the ORIGINALLY booked flight. ADT=100% of base; CHD = airline.child_fare_pct; SNR = airline.senior_fare_pct; INF 'SEAT' = child fare; INF 'LAP' = airline.infant_lap_fare_pct. fare_paid stores that amount rounded to 2 dp.
R6 Lap infants: occupies no seat; each lap infant ticket references an ADULT ticket (age >= 18) on the same booking and same segment_no via lap_adult_ticket_id; each adult carries at most one lap infant.
R7 Seat capacity: for every scheduled flight and class, the number of tickets with occupies_seat = 1 and status IN ('CONFIRMED','RESCHEDULED') (using each ticket's CURRENT scheduled_flight_id) must be <= aircraft class capacity. Capacity must be respected by both scenario and bulk data. Provide at least one scheduled flight+class that is exactly full (sold out).
R8 Unaccompanied rules (accompanying adult = passenger aged >= 18 on the same booking): if a passenger has NO accompanying adult on the booking: age 0-6 is not allowed (never generate); age 7-12 requires the airline to offer UM and um_service_booked = 1 with um_fee_charged = airline.um_fee; age 13-16 may have UM optionally only if the airline offers it; age >= 17 needs no UM. If the airline does not offer UM then children aged <= 12 must always travel with an adult on the booking. um_service_booked = 1 only if airline.offers_um_service = 1. UM tickets are the "unaccompanied passengers" in 2025 reporting, so generate a meaningful number of UM tickets spread across airlines in 2025 (unequal across airlines).
R9 Wheelchair: wheelchair_requested = 1 only on airlines with offers_wheelchair = 1.
R10 Meals: ticket.meal_id, when not NULL, must exist in FLIGHT_MEAL for the ticket's flight (current flight_id). Child meals (is_child_meal = 1) only for passengers aged 2-11 on the departure date; non-child meals for anyone. Leave a meaningful share of tickets with meal_id NULL. Some meals must never be used by any ticket.
R11 Baggage: extra_baggage_charge = extra_baggage_kg * airline.extra_baggage_price_per_kg; extra_baggage_kg only on a minority of tickets.
R12 Total ticket value at booking = fare_paid + um_fee_charged + extra_baggage_charge. PAYMENT rows with purpose 'BOOKING' for a booking must sum to the total value of all tickets in that booking at booking time (split across payments/methods for some bookings). Payments dated at booking_datetime (or shortly after).
R13 Booking timing: booking_datetime is before the first segment's original departure (typically days to months before); original_departure_dt = departure of the originally booked flight.
R14 Status consistency: CANCELLED tickets have exactly one CANCELLATION row. RESCHEDULED tickets have >= 1 RESCHEDULE_LOG row and their scheduled_flight_id equals the new_scheduled_flight_id of their latest log entry. CONFIRMED tickets have neither.
R15 CANCELLATION: only for tickets whose (current) flight departs AFTER cancelled_datetime. If departure - cancelled_datetime >= 24 hours: credit_issued = TOTAL VALUE paid for the ticket (fare_paid + um_fee_charged + extra_baggage_charge + all reschedule fees and fare differences paid for it), forfeited_amount = 0, and a CREDIT_ENTRY exists with issue_date = cancelled date and the customer's CREDIT_ACCOUNT. If < 24 hours: credit_issued = 0, forfeited_amount = total value, no CREDIT_ENTRY. Never any cash refund. A cancellation must not leave a passenger aged <= 12 without an accompanying adult or UM service.
R16 RESCHEDULE: new flight has the same airline, same origin AND destination airports, same class available with seat capacity, new departure within 1 year of the ticket's original_departure_dt, requested_datetime >= 24 hours before the current flight's departure, and keeps the booking's segment order valid. reschedule_fee = AIRLINE_CLASS_POLICY.reschedule_fee for that airline/class; fare_difference_charged = MAX(0, new base fare for class - old base fare for class) * age-category percentage (child/senior/infant rule as R5); a PAYMENT with purpose 'RESCHEDULE' for fee + difference is recorded. Include some tickets rescheduled twice. Do NOT create log rows for reschedules attempted < 24 hours (those are cancellations with forfeiture, per the assumptions).
R17 CREDIT: CREDIT_ACCOUNT is created only for customers who have at least one credit entry (opened_date = their first credit issue date). CREDIT_USAGE rows model credit applied to LATER bookings by the SAME customer, each backed by a PAYMENT with method CREDIT_ACCOUNT, applied before the credit entry's expiry_date, with SUM(amount_applied) per entry <= amount_issued, and earliest-expiring credit applied first. Include entries that are: fully unused and still valid, partially used, fully used, and EXPIRED unused (expiry before 2026-11-24).
R18 No past-dated cancellation or reschedule may occur after the flight's departure. Cancellations/reschedules in the bulk data should be a modest percentage (e.g. 5-12%) of tickets.

# 7. SCENARIO DATA (separate script: 07a_scenarios.sql)
Create a hand-written, readable, clearly labelled set of about 40-60 tickets using booking_ref values 'SC-001', 'SC-002', ... Each scenario has a unique ID, a one-line description, and the rule it demonstrates (comment above its INSERTs and also in docs/TEST_SCENARIOS.md). Use FUTURE flights (Dec 2026 onward) for scenarios that will be cancelled/rescheduled live in the demo, so they remain in CONFIRMED status and are available for the team's procedures later. Also include scenarios on 2025 flights where needed by the queries. Required scenarios (at minimum):
 S01 adult-only one-way booking, economy.
 S02 family: 2 adults + child (age 2-12) + in-LAP infant + (separately) an in-SEAT infant paying child fare.
 S03 12-year-old travelling with an adult (child fare, no UM) and a 12-year-old with UM on an airline that offers it.
 S04 8-year-old unaccompanied with mandatory UM (fee charged).
 S05 15-year-old unaccompanied WITH UM (optional) and another WITHOUT UM.
 S06 17-year-old and 18-year-old travelling alone (no UM).
 S07 booking exactly at the airline's passenger cap (with infants counted), on an airline that has a cap.
 S08 a scheduled flight + class that is exactly sold out.
 S09 round-trip booking; S10 multi-city booking with 3+ segments; S11 a multi-city booking on a specific date shared by several passengers on one airline (for the multi-city passenger query).
 S12 senior passenger (age 65+) and a 64-year-old adult (boundary).
 S13 wheelchair request on an airline that offers it.
 S14 child-care special meal for a 2-year-old and an 11-year-old; a 12-year-old with a regular meal.
 S15 extra baggage purchased.
 S16 CANCELLED ticket with >24h notice (credit issued, e.g. 25 hours before) and CANCELLED with <24h notice (23 hours before, forfeited). Use exact timestamps.
 S17 credit entries: valid unused, partially used on a later booking, fully used, and expired unused.
 S18 RESCHEDULED ticket within 1 year of original date; a ticket rescheduled twice; and keep several CONFIRMED future tickets with eligible alternative flights (same route, same class, within 1 year) available for later live demos.
 S19 passenger with tickets across several bookings/customers; passenger who flew in 2025 on multiple airlines.
Also create ready-to-use "candidate failure cases" documented in docs/TEST_SCENARIOS.md (NOT inserted): a list of intentionally invalid operations the team's future triggers/procedures should reject (e.g. booking over the cap, UM-less 8-year-old alone, 24h-forfeiture, reschedule beyond 1 year, expired credit use, overbooking, mismatched airline), each with the exact data to use.

# 8. BULK DATA (script 07b_bulk_bookings.sql)
Generate, set-based and deterministically, a large transactional dataset that obeys section 6:
- Target at least 25,000 tickets (more is fine up to ~80,000 if the script runs in a reasonable time), distributed across 2025 and 2026, with a majority in 2025. The purpose is to let the team demonstrate index/optimization benefits later, so volume matters.
- Unequal distribution: airlines, classes, routes, months, age categories, trip types should NOT be uniform, so aggregate/ROLLUP results are non-trivial. Include all four age categories every month.
- Respect capacity (R7), caps (R2), and UM rules (R8) in the generator logic. If a candidate booking would violate a rule, skip or adjust it deterministically.
- Include modest cancellation/reschedule/credit activity per R14-R18.
- Print row counts per table when finished.
Keep scenario bookings (SC-xxx) separate from bulk bookings (use booking_ref prefix 'BK').

# 9. VERIFICATION (script 08_verification.sql)
Write read-only checks, each labelled, expected result stated in a comment, and each producing a single PASS/FAIL line per check:
 (a) Row counts for all 28 tables.
 (b) Orphan checks: bookings without tickets; bookings without payments; tickets without bookings.
 (c) One zero-row check per rule R1-R18 (e.g. over-cap bookings, capacity overflows, wrong age snapshot, wrong fare, wrong lap-infant linkage, UM violations, wheelchair violations, meal not offered/ineligible child meal, status vs cancellation/reschedule consistency, 24-hour credit/forfeit correctness, reschedule window/route/airline correctness, credit usage over-draw or after expiry, payment totals = ticket totals).
 (d) Coverage checks proving the assignment queries will return data: every airline has 2025 flights; all four age categories present in 2025; UM tickets present in 2025 for >1 airline; at least one multi-city booking date with multiple passengers on one airline; at least 2 non-vegetarian meals offered; at least 1 meal never requested; countries with >1 flight; routes served by 2+ airlines; flights to one city code with different durations.
 (e) NEGATIVE TESTS: a block of deliberate invalid inserts/updates that the DDL constraints (same-row CHECK, FK, UNIQUE, filtered unique index) must reject, each in TRY...CATCH printing the constraint name from ERROR_MESSAGE(). Wrap each in a transaction that is always rolled back. Cover at least: infant_lap_fare_pct outside 10-15, arrival before departure, origin = destination, lap infant without adult link, two lap infants on one adult, UM fee on a ticket without UM, negative amounts, duplicate unique keys, cancellation with both credit and forfeiture > 0, FK to missing parent.

# 10. DOCUMENTATION DELIVERABLES (markdown, in /docs)
 - DATA_DICTIONARY.md: every table and column (type, nullability, PK/FK/UK/CK, default, description, linked business rule/assumption).
 - CONSTRAINT_REGISTER.md: table of every named constraint: name, table, type, rule in plain English, why it exists.
 - TEST_DATA_SUMMARY.md: row counts per table, date ranges, distribution highlights, and a short explanation of the generation method (for the report).
 - TEST_SCENARIOS.md: scenario catalogue (ID, booking_ref, description, rule demonstrated, expected status) + the candidate failure cases.
 - DENORMALIZATION_NOTES.md: justify each deliberate denormalization/snapshot: TICKET.age_category_code, TICKET.original_departure_dt, TICKET.fare_paid / um_fee_charged / extra_baggage_charge, CANCELLATION.credit_issued / forfeited_amount, persisted computed columns occupies_seat and expiry_date. Explain why each remains consistent with 3NF reasoning.
 - ISSUES.md: any spec conflicts, risks or assumptions you had to make.
 - README.md: folder structure, exact run order, prerequisites, how to rebuild from scratch, notes on time-zone handling, how long the bulk script took (if executed), and a clear statement of what was and was not executed/tested.

# 11. FILE / FOLDER STRUCTURE
/sql
  01_create_database.sql
  02_tables.sql
  03_indexes.sql
  04_reference_data.sql
  05_master_data.sql
  06_scheduled_flights_and_fares.sql
  07a_scenarios.sql
  07b_bulk_bookings.sql
  08_verification.sql
  run_all.sql   (uses SQLCMD :r includes in order; document that SQLCMD mode must be enabled)
/docs  (files in section 10)
Do NOT include triggers/procedures/queries/users. Leave nothing as TODO inside the scripts.

# 12. WORKING METHOD
1. Work in this order: 02 -> 03 -> 04 -> 05 -> 06 -> 07a -> 07b -> 08 -> docs. After each script, re-read it against this spec for column names, types, constraint names, and dependency order.
2. Create tables in this dependency order: (1) COUNTRY, TRAVEL_CLASS, AGE_CATEGORY, TRIP_TYPE, RESERVATION_STATUS, PAYMENT_METHOD, MEAL_SERVICE_LEVEL, MEAL, AIRLINE, CUSTOMER, PASSENGER; (2) CITY, AIRLINE_CLASS_POLICY, AIRCRAFT, CREDIT_ACCOUNT; (3) AIRPORT, AIRCRAFT_CLASS_CAPACITY; (4) FLIGHT; (5) SCHEDULED_FLIGHT, FLIGHT_MEAL; (6) SCHEDULED_FLIGHT_FARE, BOOKING; (7) TICKET, PAYMENT; (8) RESCHEDULE_LOG, CANCELLATION; (9) CREDIT_ENTRY; (10) CREDIT_USAGE. Drop in reverse order.
3. Do not invent real-world facts: use real IATA codes and country mappings only when certain; airline names, fares, capacities, policies and personal data are synthetic and must be labelled as such.
4. Prefer clear, commented, readable T-SQL a student can explain line by line in a presentation. Avoid clever tricks that cannot be explained simply. Where set-based generation logic is complex, add a comment block describing the algorithm.
5. When finished, output a final checklist stating, for each section of this spec, DONE / PARTIAL / NOT DONE, and list anything not executed.