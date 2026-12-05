# Feature procedures (Members A, B, C)

Source scripts live under `sql/features/*/02_procedure.sql`. Tests under `sql/tests/*_procedure.sql`.  
Error ranges: A = 50100–50199, B = 50200–50299, C = 50300–50399.  
Every proc takes `@RequestDateTime DATETIMEOFFSET(0) = NULL` → `ISNULL(..., SYSDATETIMEOFFSET())`. Demos use fixed as-of `2026-11-24 +08:00`.

<!-- ========================================================================
     MEMBER A — PROCEDURE
     ======================================================================== -->

## Member A — `usp_CreateBooking`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/A_reservation/02_procedure.sql` |
| **Objects** | `dbo.TicketLineType` (TVP), `dbo.seq_booking_ref` (SEQUENCE), `dbo.usp_CreateBooking` |
| **Tests** | `sql/tests/A_procedure.sql` |

### Purpose
Create a validated booking with tickets and payments in one transaction. Age category is computed from DOB and flight departure date (never passed in).

### Parameters
| Param | Role |
|-------|------|
| `@customer_id`, `@airline_id`, `@trip_type_code` | Booking header |
| `@tickets` | `TicketLineType READONLY` — one row per passenger/segment |
| `@payment_method_code` | `CARD` or `CASH` |
| `@use_credit` | `BIT = 0` — may pay with credit (PAYMENT + CREDIT_USAGE; B’s trigger must accept) |
| `@RequestDateTime` | Optional request time |
| `@booking_id`, `@booking_ref` | `OUTPUT` — ref uses SEQUENCE prefix `NB` |

### TVP columns (`TicketLineType`)
`passenger_id`, `segment_no`, `scheduled_flight_id`, `class_code`, `infant_seating`, `lap_adult_passenger_id`, `meal_id`, `wheelchair_requested`, `um_service_booked`, `extra_baggage_kg` — PK `(passenger_id, segment_no)`.

### Business rules (FEATURE_CONTRACT §3 / R1–R13 + R17 + R19)
Airline match, trip type structure, passenger cap, age / infant / UM / wheelchair / meal / baggage, seat capacity with `UPDLOCK, HOLDLOCK` on fare rows, gap rule, double-booking index, R12 payment totals, credit earliest-expiry-first.

### Error codes (50101+)
`CUSTOMER_NOT_FOUND`, `AIRLINE_NOT_FOUND`, `TRIP_TYPE_NOT_FOUND`, `NO_TICKET_LINES`, `PAYMENT_METHOD_INVALID`, `FLIGHT_AIRLINE_MISMATCH`, `FLIGHT_NOT_FUTURE`, `TRIP_TYPE_STRUCTURE`, `PASSENGER_SEGMENT_CLASS`, `FARE_MISSING`, `PASSENGER_CAP`, `PASSENGER_OR_AGE`, `INFANT_SEATING`, `LAP_ADULT`, `LAP_ADULT_CAPACITY`, `UNACCOMPANIED_UM`, `WHEELCHAIR_NOT_OFFERED`, `MEAL_RULE`, `BAGGAGE_NEGATIVE`, `SEAT_CAPACITY`, `GAP_RULE`, `DOUBLE_BOOKING`, `CREDIT_UNAVAILABLE`, `CREDIT_ACCOUNT_MISSING`.

### How to explain
1. Validate before opening a write transaction.
2. Lock fare rows (`UPDLOCK, HOLDLOCK`) in key order before counting seats.
3. Insert non-LAP tickets first so `lap_adult_ticket_id` resolves set-based.
4. Payments sum exactly to ticket totals (R12); credit is FIFO by expiry.
5. `booking_ref` uses SEQUENCE prefix `NB` so it never collides with `BK`/`SC` seeds.

<!-- ========================================================================
     MEMBER B — PROCEDURE
     ======================================================================== -->

## Member B — `usp_CancelTicket`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/B_cancellation_credit/02_procedure.sql` |
| **Object** | `dbo.usp_CancelTicket` |
| **Tests** | `sql/tests/B_procedure.sql` |

### Purpose
Cancel one active ticket under the 24-hour rule. Issue travel credit or forfeit the full ticket value. Never cash-refund. Create `CREDIT_ACCOUNT` / `CREDIT_ENTRY` when credit is issued.

### Parameters
| Param | Role |
|-------|------|
| `@ticket_id` | Ticket to cancel |
| `@RequestDateTime` | Optional request time |

### Result set (one row)
`ticket_id`, `outcome` (`CREDIT` \| `FORFEITED`), `total_value`, `credit_issued`, `forfeited_amount`, `credit_expiry_date` (NULL when forfeited).

### Business rules
- Ticket must exist and be active (`CONFIRMED` / `RESCHEDULED`).
- Current flight departure must be after request time.
- Refuse if cancel would leave age ≤ 12 on same booking+segment with no accompanying adult and no UM.
- Refuse if an active lap infant is linked to this adult ticket (cancel infant first).
- 24-hour rule: `departure − request ≥ 24:00:00` → CREDIT; else FORFEITED. Exactly 24h = CREDIT (`DATEADD(HOUR, 24)`).
- Total value = `fare_paid + um_fee_charged + extra_baggage_charge + SUM(reschedule_fee + fare_difference_charged)`.
- Reject `total_value = 0`.
- `UPDLOCK, HOLDLOCK` on ticket then credit rows in ascending key order.

### Error codes (50201+)
`TICKET_NOT_FOUND`, `TICKET_NOT_ACTIVE`, `DEPARTURE_NOT_AFTER_REQUEST`, `CHILD_LEFT_UNACCOMPANIED`, `LAP_INFANT_MUST_CANCEL_FIRST`, `ZERO_VALUE_TICKET`.

### How to explain
1. Lock ticket first, compute total + 24h outcome, then write cancel.
2. Child / lap-infant guards run before permanent writes.
3. Credit account insert is race-safe via `UQ_CREDIT_ACCOUNT_customer_id`.
4. Exactly 24 hours counts as CREDIT.
5. No PAYMENT rows on cancel — credit only, never cash refund.

### Interface note
C’s `usp_RescheduleTicket` calls this when the request is &lt; 24 hours before departure.

<!-- ========================================================================
     MEMBER C — PROCEDURE
     ======================================================================== -->

## Member C — `usp_RescheduleTicket`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/C_rescheduling/02_procedure.sql` |
| **Object** | `dbo.usp_RescheduleTicket` |
| **Tests** | `sql/tests/C_procedure.sql` |

### Purpose
Reschedule one active ticket to another scheduled flight on the same airline and route, charging policy fee + fare difference. If request is &lt; 24 hours before current departure, do **not** reschedule — call `usp_CancelTicket` (forfeit) and return `FORFEITED_AS_CANCELLATION`.

### Parameters
| Param | Role |
|-------|------|
| `@ticket_id` | Ticket to move |
| `@new_scheduled_flight_id` | Target scheduled flight |
| `@payment_method_code` | Default `CARD`; `CARD` or `CASH` only (reject `CREDIT_ACCOUNT`) |
| `@RequestDateTime` | Optional request time |

### Result set (one row)
`ticket_id`, `outcome` (`RESCHEDULED` \| `FORFEITED_AS_CANCELLATION`), `old_scheduled_flight_id`, `new_scheduled_flight_id`, `reschedule_fee`, `fare_difference_charged`, `total_charged`, `meal_cleared`.

### Business rules (mainly R16 + R15 forfeit path)
- Active ticket; current departure after request.
- &lt; 24h → cancel/forfeit; exactly 24h → may reschedule.
- New ≠ current; same booking airline; same origin & destination; fare for class; seat available (`UPDLOCK, HOLDLOCK` on fare).
- New departure after request and within 1 year of `original_departure_dt`.
- Gap rule vs passenger’s other active tickets.
- Child ≤ 12 without UM keeps accompanying adult; adult must not leave such a child behind.
- Lap infant cannot move alone; adult with active lap infant moves infant too (own log + fee each).
- Fare difference = `ROUND((new_base − old_base) × pct, 2)` when new &gt; old else 0; pct matches booking fare (ADT/CHD/SNR/INF LAP|SEAT).
- One `UPDATE` of `scheduled_flight_id`, `status_code`, `meal_id` so A’s `trg_TICKET_guard` sees a consistent row.
- `original_departure_dt` and `fare_paid` never change on reschedule.

### Error codes (50301+)
`TICKET_NOT_FOUND`, `TICKET_NOT_ACTIVE`, `DEPARTURE_NOT_AFTER_REQUEST`, `PAYMENT_METHOD_INVALID`, `SAME_FLIGHT`, `NEW_FLIGHT_NOT_FOUND`, `ROUTE_OR_AIRLINE_MISMATCH`, `NO_FARE_FOR_CLASS`, `NEW_DEPARTURE_NOT_AFTER_REQUEST`, `OUTSIDE_ONE_YEAR_WINDOW`, `SEAT_CAPACITY`, `GAP_RULE`, `LAP_INFANT_ALONE`, `CHILD_UNACCOMPANIED`, `ADULT_LEAVES_CHILD`.

### How to explain
1. 24h gate first: short-notice → cancel/forfeit, never a partial reschedule.
2. Lock the new (flight, class) fare row before counting seats.
3. Fare difference uses base delta × age %, floor 0.
4. Log + payment, then one ticket UPDATE for A’s guard.
5. Lap infant rides with the adult; each ticket gets its own fee/log row.
