# Feature triggers (Members A, B, C)

Source scripts live under `sql/features/*/03_trigger.sql`. Tests under `sql/tests/*_trigger.sql`.  
Pattern: `AFTER` triggers, set-based over `inserted`/`deleted`, `IF @@ROWCOUNT = 0 RETURN`, `UPDATE(col)` gates where useful, never update the same table inside its own trigger.

<!-- ========================================================================
     MEMBER A — TRIGGER
     ======================================================================== -->

## Member A — `trg_TICKET_guard`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/A_reservation/03_trigger.sql` |
| **Object** | `dbo.trg_TICKET_guard` — `AFTER INSERT, UPDATE` on `dbo.TICKET` |
| **Tests** | `sql/tests/A_trigger.sql` |

### Purpose
Defence-in-depth: reject invalid `TICKET` rows even when DML bypasses `usp_CreateBooking` (raw `INSERT`/`UPDATE`). Also fires on B’s cancellation updates and C’s reschedule updates — C must change `scheduled_flight_id`, `status_code`, and `meal_id` in **one** UPDATE so the guard sees a consistent final row.

### Checks / error codes (50150–50157)
| Code | Meaning |
|------|---------|
| 50150 | `TICKET_AIRLINE_MISMATCH` |
| 50151 | `TICKET_SEAT_CAPACITY` |
| 50152 | `TICKET_PASSENGER_CAP` |
| 50153 | `TICKET_UM_NOT_OFFERED` |
| 50154 | `TICKET_WHEELCHAIR_NOT_OFFERED` |
| 50155 | `TICKET_MEAL_NOT_OFFERED` |
| 50156 | `TICKET_CHILD_MEAL_AGE` |
| 50157 | `TICKET_LAP_ADULT_LINK` |

### Behaviour notes
- Set-based over `inserted`; never updates `TICKET` (no recursion).
- `UPDATE(col)` gates skip work on B cancel / C reschedule when irrelevant columns did not change.
- Capacity only when a row becomes/stays active and seat-occupying.
- Each check proven as a whole-table `SELECT` returning 0 rows on baseline before create.

### How to explain
1. AFTER trigger; set-based; no self-UPDATE.
2. Column gates reduce noise on cancel/reschedule paths.
3. Capacity gated to active seat-occupying rows.
4. Baseline consistency proofs before deploy.
5. Complements filtered unique index + `usp_CreateBooking`.

<!-- ========================================================================
     MEMBER B — TRIGGERS
     ======================================================================== -->

## Member B — `trg_CREDIT_USAGE_validate` + `trg_CANCELLATION_validate`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/B_cancellation_credit/03_trigger.sql` |
| **Objects** | `dbo.trg_CREDIT_USAGE_validate` (`AFTER INSERT, UPDATE` on `CREDIT_USAGE`); `dbo.trg_CANCELLATION_validate` (`AFTER INSERT, UPDATE` on `CANCELLATION`) |
| **Tests** | `sql/tests/B_trigger.sql` |

### Purpose
- **Primary:** reject invalid `CREDIT_USAGE` (wrong method, wrong customer, outside validity window, overdraw, payment overrun).
- **Secondary:** reject inconsistent `CANCELLATION` (after departure, wrong 24h credit/forfeit split, total ≠ ticket value).

### CREDIT_USAGE errors (50250–50255)
| Code | Meaning |
|------|---------|
| 50250 | `CREDIT_USAGE_NOT_CREDIT_METHOD` |
| 50251 | `CREDIT_USAGE_CUSTOMER_MISMATCH` |
| 50252 | `CREDIT_USAGE_BEFORE_ISSUE` |
| 50253 | `CREDIT_USAGE_AFTER_EXPIRY` (same predicate as `R17_credit_after_expiry`) |
| 50254 | `CREDIT_USAGE_OVERDRAW` (same aggregate as `R17_credit_overdraw`) |
| 50255 | `CREDIT_USAGE_PAYMENT_OVERRUN` |

### CANCELLATION errors (50260–50262)
| Code | Meaning |
|------|---------|
| 50260 | `CANCELLATION_AFTER_DEPARTURE` |
| 50261 | `CANCELLATION_24H_INCONSISTENT` |
| 50262 | `CANCELLATION_TOTAL_MISMATCH` |

### Behaviour notes
- Validity predicates copy R17 checks from `08_verification.sql`.
- Earliest-expiry-first is **procedure** logic (A booking / B cancel flow) — not a trigger rule.
- CANCELLATION 24h uses `DATEADD(HOUR, 24)` identical to `usp_CancelTicket`.
- Must accept A’s booking path: `PAYMENT` method `CREDIT_ACCOUNT` + matching `CREDIT_USAGE` inserts.
- Baseline CREDIT_USAGE checks return 0 after SC-058 date fix in `07a_scenarios.sql`.

### How to explain
1. Set-based over `inserted`; `UPDATE(col)` skips irrelevant changes.
2. Validity copies R17; overdraw is a grouped SUM.
3. FIFO by expiry is not enforced here.
4. Cancellation 24h matches the cancel procedure.
5. Never UPDATE `CREDIT_USAGE` / `CANCELLATION` inside their own triggers.

<!-- ========================================================================
     MEMBER C — TRIGGER
     ======================================================================== -->

## Member C — `trg_RESCHEDULE_LOG_validate`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/C_rescheduling/03_trigger.sql` |
| **Object** | `dbo.trg_RESCHEDULE_LOG_validate` — `AFTER INSERT` on `dbo.RESCHEDULE_LOG` |
| **Tests** | `sql/tests/C_trigger.sql` |

### Purpose
Defence-in-depth for every `RESCHEDULE_LOG` insert, including raw inserts that bypass `usp_RescheduleTicket`.

### Checks / error codes (50350–50355)
| Code | Meaning |
|------|---------|
| 50350 | `ROUTE_OR_AIRLINE_MISMATCH` — old/new same airline and same O&D airports |
| 50351 | `NO_FARE_FOR_CLASS` — ticket class has a fare on the new flight |
| 50352 | `REQUEST_WITHIN_24H` — request ≥ 24h before old departure |
| 50353 | `OUTSIDE_ONE_YEAR_WINDOW` — new departure within 1 year of `original_departure_dt` |
| 50354 | `BOOKING_AIRLINE_MISMATCH` — new flight airline = `BOOKING.airline_id` |
| 50355 | `CHAIN_CONTINUITY` — old = previous log’s new, or original booked flight for first log |

### Behaviour notes
- AFTER INSERT only; set-based; never updates `RESCHEDULE_LOG`.
- Each check proven as whole-table `SELECT` returning 0 rows on baseline.
- Chain continuity stops “jump” logs that skip an intermediate flight.
- Error range 50350+ keeps trigger failures distinct from procedure 50301+.

### How to explain
1. AFTER INSERT, set-based — no self-update.
2. Baseline proofs before CREATE.
3. Chain continuity for multi-reschedule history.
4. Complements `usp_RescheduleTicket`.
5. Separate error band from the procedure.
