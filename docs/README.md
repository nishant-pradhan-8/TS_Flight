# TSI_DB — Database Layer

Travel Safe International (TSI) assignment database: schema, constraints, indexes, reference/master data, scenarios, bulk bookings, verification, feature objects (A/B/C), security, and tests.

## Target environment

- **Engine:** Microsoft SQL Server 2016+ (**2022 recommended**)
- **Client:** SQL Server Management Studio (SSMS) on Windows
- **Database:** `TSI_DB`, schema `dbo`
- **As-of date:** 2026-11-24
- **Timezone:** all `DATETIMEOFFSET` values use **+08:00** (Singapore). Arrival is always after departure; durations are plausible for each route. City-local offsets are not modelled separately (documented choice for reproducibility).

## Folder structure

```
/sql
  01_create_database.sql
  02_tables.sql
  03_indexes.sql
  04_reference_data.sql
  05_master_data.sql
  06_scheduled_flights_and_fares.sql
  07a_scenarios.sql
  07b_bulk_bookings.sql
  07c_meal_requests.sql
  08_verification.sql
  09_data_profile.sql
  features/
    A_reservation/          (01_constraint → 04_optimization)
    B_cancellation_credit/
    C_rescheduling/
  tests/                    (A_*, B_*, C_* test scripts)
  security/                 (logins, grants, permission tests)
  queries/                  (student query scripts)
/docs
  README.md (this file)
  …
```

## Prerequisites

- SQL Server installed locally or reachable from your PC (Express, Developer, or Standard)
- SSMS installed
- A login that can create databases (e.g. `sa` or a Windows admin login)
- **QUOTED_IDENTIFIER ON** — SSMS usually has this on by default (needed for persisted computed columns / filtered indexes)

## Setup on Windows (SSMS)

SSMS cannot import a whole folder of scripts. Open each `.sql` file and press **Execute (F5)** one at a time, in order.

### 1. Connect

1. Open SSMS → **Connect** to your SQL Server instance (often `localhost` or `.\SQLEXPRESS`).
2. Prefer rebuilding from scripts. Do **not** restore the Linux `.bak` files unless you remapped data/log paths.

### 2. Build the baseline database

After `01_create_database.sql`, set the database dropdown to **`TSI_DB`** for later scripts.

| Order | Script | Notes |
|------:|--------|--------|
| 1 | `sql/01_create_database.sql` | Creates `TSI_DB` |
| 2 | `sql/02_tables.sql` | |
| 3 | `sql/03_indexes.sql` | |
| 4 | `sql/04_reference_data.sql` | |
| 5 | `sql/05_master_data.sql` | |
| 6 | `sql/06_scheduled_flights_and_fares.sql` | |
| 7 | `sql/07a_scenarios.sql` | Scenario bookings (`SC-*`) |
| 8 | `sql/07b_bulk_bookings.sql` | Large load; often **6–12 minutes** — wait for it |
| 9 | `sql/07c_meal_requests.sql` | Optional meal coverage patch |
| 10 | `sql/08_verification.sql` | Expect **PASS** lines |

Red underlines on `dbo.TICKET` etc. in the editor are usually IntelliSense only. If Execute succeeds, press **Ctrl+Shift+R** to refresh the cache.

### 3. Deploy features (A → B → C)

Keep **`TSI_DB`** selected. Feature scripts have no `USE` statement.

For each folder below, run **`01_constraint.sql` → `02_procedure.sql` → `03_trigger.sql` → `04_optimization.sql`**:

1. `sql/features/A_reservation/`
2. `sql/features/B_cancellation_credit/`
3. `sql/features/C_rescheduling/`

### 4. Run demo scripts (optional — one file at a time)

Still on **`TSI_DB`**. Each `sql/tests/*.sql` file is a short demo (accept/success + reject), not a full suite. Wait for each script to finish before starting the next.

1. A: `sql/tests/A_constraint.sql` → `A_procedure.sql` → `A_trigger.sql`
2. B: `sql/tests/B_constraint.sql` → `B_procedure.sql` → `B_trigger.sql`
3. C: `sql/tests/C_constraint.sql` → `C_procedure.sql` → `C_trigger.sql`

Demos run inside transactions and **ROLLBACK**. Look for **PASS** and the error text (constraint/index name or error number) in the Messages pane.

### 5. Security (optional)

1. Open `sql/security/01_logins_users.sql` and replace every `<<STRONG_PASSWORD_1a!>>` placeholder with a real strong password.
2. Run `01_logins_users.sql` → `02_grants.sql` → optional `03_tests.sql` / `04_permission_report.sql`.

### 6. Queries (optional)

With **`TSI_DB`** selected, run scripts under `sql/queries/` as needed.

## Rebuild from scratch

1. In SSMS, drop `TSI_DB` if present (or let `01` recreate it).
2. Re-run baseline **01 → 08**, then features A → B → C, then tests.

## Notes

- `07b` loads ~78k tickets; runtime of ~6–12 minutes on Windows is normal.
- Do not run multiple test scripts against `TSI_DB` at the same time (locks / flaky failures).
- Concurrency scripts are instructional two-session demos; skip unless you intentionally open two SSMS windows.

## Airlines

All five airlines are **fictional** (Meridian Air, Coral Skies, Pacific Nest, Equator Wings, Harbour Jet). Policies and fares are illustrative only. Geography uses real IATA city/airport codes.
