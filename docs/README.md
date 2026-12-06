# TSI_DB — Database Layer

Travel Safe International (TSI) assignment database: schema, constraints, indexes, reference/master data, scenarios, bulk bookings, and verification.

## Target environment

- **Engine:** Microsoft SQL Server 2022 (tested: `Microsoft SQL Server 2022 (RTM-CU28) … Developer Edition on Linux`)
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
  08_verification.sql
  09_data_profile.sql
  run_all.sql
/docs
  README.md (this file)
  DATA_DICTIONARY.md
  CONSTRAINT_REGISTER.md
  TEST_DATA_SUMMARY.md
  TEST_SCENARIOS.md
  DENORMALIZATION_NOTES.md
  ISSUES.md
```

## Prerequisites

- SQL Server 2016+ (2022 recommended) with `sqlcmd`
- **QUOTED_IDENTIFIER ON** (required for persisted computed columns / filtered indexes). Use `sqlcmd -I`.

### Windows / SSMS

Requires SQL Server 2022 (Developer or Express) and SQL Server Management Studio. Connect with an account that can create databases and logins (e.g. Windows Authentication as an administrator). SSMS defaults already satisfy the required session options (`QUOTED_IDENTIFIER ON`, `ARITHABORT ON`, etc.), so `sqlcmd -I` is not needed.

**Option 1 — one file (builds the base database)**

1. Open `sql\run_all.sql`.
2. Turn on **Query -> SQLCMD Mode**.
3. Edit the `:setvar ScriptRoot` line to the full path of the project's `sql` folder (no trailing backslash, no spaces in the path, e.g. `C:\TSI_FlightReservation\sql`). If the project sits in a folder with spaces, copy it somewhere like `C:\` first or use Option 2.
4. Execute the whole file (nothing highlighted). Takes roughly 6-7 minutes.

**Option 2 — one file at a time.** Open each file and execute the whole file with nothing highlighted. Every script selects `TSI_DB` itself, so it does not matter which database is selected in the toolbar.

**Order**

1. Base build: `01_create_database`, `02_tables`, `03_indexes`, `04_reference_data`, `05_master_data`, `06_scheduled_flights_and_fares`, `07a_scenarios`, `07b_bulk_bookings`, `07c_meal_requests`, `08_verification`.
2. Features, in this order: `features\A_reservation`, then `features\B_cancellation_credit`, then `features\C_rescheduling`; inside each folder run `01_constraint`, `02_procedure`, `03_trigger`, `04_optimization`.
3. Tests (`tests\*_constraint`, `*_procedure`, `*_trigger`) and `security\01` to `04`. `PRINT` output appears in the **Messages** tab. `tests\A_run_all.sql` also needs SQLCMD Mode and its own `ScriptRoot` edit. The `*_concurrency.sql` tests need two query windows.

### Docker (how this project was tested)

```bash
docker run -d --name tsi-mssql \
  -e 'ACCEPT_EULA=Y' -e 'MSSQL_SA_PASSWORD=Tsi_Passw0rd!' \
  -p 14333:1433 \
  -v "$PWD/sql:/scripts" \
  mcr.microsoft.com/mssql/server:2022-latest

# Wait until healthy, then (drop+rebuild for clean identities):
docker exec tsi-mssql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'Tsi_Passw0rd!' -C -I -Q \
  "IF DB_ID('TSI_DB') IS NOT NULL BEGIN ALTER DATABASE TSI_DB SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE TSI_DB; END"

for f in 01_create_database.sql 02_tables.sql 03_indexes.sql 04_reference_data.sql \
         05_master_data.sql 06_scheduled_flights_and_fares.sql \
         07a_scenarios.sql 07b_bulk_bookings.sql 08_verification.sql; do
  docker exec tsi-mssql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'Tsi_Passw0rd!' -C -I -i "/scripts/$f"
done
```

`run_all.sql` uses SQLCMD `:r` includes — enable SQLCMD mode and adjust paths if scripts are not mounted at `/scripts`.

## Rebuild from scratch

1. Drop `TSI_DB` if present (or let `01` create it).
2. Run scripts **01 → 08** in order.
3. Confirm `08_verification.sql` prints **PASS** for orphan, R1–R19, coverage, distribution, and negative DDL tests; review section (g) distribution tables.

## What was executed / tested (latest rebuild)

| Step | Executed against SQL Server 2022 Docker | Notes |
|------|------------------------------------------|-------|
| 01–06 | Yes | ~3.1k scheduled flights, fares loaded |
| 07a | Yes | 40 scenario bookings (SC-001…021, SC-040…058) |
| 07b | Yes | ~78k tickets; trip/pax/age/credit/R19 mix; ~6–7 min |
| 08 | Yes | All listed checks **PASS** (incl. R19 + DIST_*) |

## Out of scope (by design)

Triggers, stored procedures, assignment queries, users/roles, and query-specific optimization indexes — left for later team work. Baseline FK indexes only (see `03_indexes.sql`).

## Airlines

All five airlines are **fictional** (Meridian Air, Coral Skies, Pacific Nest, Equator Wings, Harbour Jet). Policies and fares are illustrative only. Geography uses real IATA city/airport codes.
