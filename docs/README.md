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

- SQL Server 2016+ (2022 recommended); SSMS on Windows works fine
- **QUOTED_IDENTIFIER ON** (required for persisted computed columns / filtered indexes). SSMS usually has this on by default.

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

## Rebuild from scratch (SSMS)

1. Connect to your SQL Server instance in SSMS.
2. Drop `TSI_DB` if present (or let `01` create it).
3. Open and execute each script in order: **01 → 08** (one file at a time). Optionally run `07c_meal_requests.sql` after `07b`.
4. Confirm `08_verification.sql` prints **PASS** for orphan, R1–R19, coverage, distribution, and negative DDL tests; review section (g) distribution tables.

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
