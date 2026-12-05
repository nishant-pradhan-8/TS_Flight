# Feature constraints (Members A, B, C)

Source scripts live under `sql/features/*/01_constraint.sql`. Tests under `sql/tests/*_constraint.sql`.

<!-- ========================================================================
     MEMBER A — CONSTRAINT
     ======================================================================== -->

## Member A — `UQ_TICKET_passenger_flight_active`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/A_reservation/01_constraint.sql` |
| **Object** | Filtered unique nonclustered index on `dbo.TICKET` |
| **Keys** | `(passenger_id, scheduled_flight_id)` |
| **Filter** | `WHERE status_code <> 'CANCELLED'` |
| **Error** | SQL Server unique-index violation (2601 / 2627), not `THROW` |
| **Tests** | `sql/tests/A_constraint.sql` (`A_C01`, `A_C02`) |

### Purpose
Stop a passenger holding two non-cancelled tickets on the same scheduled flight (double booking). After cancel, the same passenger may re-book that flight because `CANCELLED` rows fall outside the filter.

### What it enforces
- At most one active ticket per `(passenger_id, scheduled_flight_id)` where status is not `CANCELLED`.
- `CONFIRMED` and `RESCHEDULED` both count as active for uniqueness.

### How it works
1. Baseline proof `SELECT` groups non-cancelled tickets; must return 0 violating groups before create.
2. `DROP INDEX IF EXISTS` then `CREATE UNIQUE NONCLUSTERED INDEX … WHERE status_code <> 'CANCELLED'`.
3. Complements `usp_CreateBooking` and `trg_TICKET_guard` (defence in depth). A filtered unique index is cheaper than a trigger for this invariant.

### Presentation bullets
1. Active = everything except `CANCELLED`.
2. Filtered unique index vs trigger for this rule.
3. Baseline emptied of violations before create.
4. Re-book after cancel works via the filter.
5. Works with A’s procedure and ticket guard.

<!-- ========================================================================
     MEMBER B — CONSTRAINT
     ======================================================================== -->

## Member B — `CK_PASSENGER_passport_format`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/B_cancellation_credit/01_constraint.sql` |
| **Object** | `CHECK` constraint on `dbo.PASSENGER.passport_number` |
| **Error** | SQL Server check violation (547), not `THROW` |
| **Tests** | `sql/tests/B_constraint.sql` (`B_C01`–`B_C06`) |

### Purpose
Enforce passport format that matches every baseline row and rejects blank, lowercase, symbol-laden, too-short, and too-long values.

### Design assumption
The case study does not define passport format. After profiling all 25,009 `PASSENGER` rows, the team chose the strictest rule that still accepts every loaded passport:

- Length **9–13**
- Characters: uppercase `A–Z`, digits `0–9`, hyphen `-` only
- Binary collation `Latin1_General_BIN` so `[A-Z]` is case-sensitive
- Hyphen allowed because scenario passports (e.g. `SCEN-INF-SEAT`) need it

### What it enforces
```sql
LEN(passport_number) BETWEEN 9 AND 13
AND passport_number COLLATE Latin1_General_BIN NOT LIKE '%[^A-Z0-9-]%'
```
Created with `ALTER TABLE … WITH CHECK`.

### How it works
1. Baseline `SELECT` of violating passports must return 0 rows.
2. Drop existing constraint if present; add `CK_PASSENGER_passport_format` with `WITH CHECK`.

### Presentation bullets
1. Profile first — do not invent a format that breaks seed data.
2. Binary collation makes the check truly case-sensitive.
3. Hyphen only because scenario passports need it.
4. Length 9–13 is the intersection of bulk and scenario patterns.
5. `WITH CHECK` validates every existing row at create time.

<!-- ========================================================================
     MEMBER C — CONSTRAINT
     ======================================================================== -->

## Member C — `CK_SCHEDULED_FLIGHT_block_time`

| Field | Value |
|-------|--------|
| **Script** | `sql/features/C_rescheduling/01_constraint.sql` |
| **Object** | `CHECK` on `dbo.SCHEDULED_FLIGHT` |
| **Error** | SQL Server check violation (547), not `THROW` |
| **Tests** | `sql/tests/C_constraint.sql` (`C_C01`–`C_C04`) |

### Purpose
Bound flight block time (`arrival − departure`) to a realistic range so meal service levels and same-route reschedule matching stay meaningful.

### Design assumption
Case study gives no min/max. Profiled baseline `SCHEDULED_FLIGHT`: min ≈ 70, max ≈ 780, avg ≈ 279 minutes. Chosen bounds: **30–1200** minutes.

- Lower 30: rejects nonsense short hops that break meal-service bands (`REFRESHMENT` 0–120, `SINGLE_MEAL` 120–300, `MULTI_MEAL` 300+).
- Upper 1200 (20 h): above longest loaded flight (780) with margin; rejects absurd 25 h blocks.

### What it enforces
```sql
DATEDIFF(MINUTE, departure_dt, arrival_dt) BETWEEN 30 AND 1200
```
Created with `ALTER TABLE … WITH CHECK`.

### How it works
1. Informational profile of min/max/avg block minutes.
2. Abort if any baseline row is outside 30–1200.
3. Drop/recreate `CK_SCHEDULED_FLIGHT_block_time`.

### Presentation bullets
1. Bounds are team design assumptions, not case-study text.
2. Profiled first; every baseline row fits with margin.
3. Meal bands depend on duration.
4. Same-route reschedule assumes comparable sectors.
5. `WITH CHECK` validates existing rows at create time.
