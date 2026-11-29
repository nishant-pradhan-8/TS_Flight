/*
================================================================================
  TSI_DB — run_all.sql
  Requires SQLCMD mode (:r includes).
  Example:
    docker exec -i tsi-mssql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P '...' -C -i /scripts/run_all.sql
  Or from host with sqlcmd pointing at files on a mounted volume.
================================================================================
*/
/* Requires: sqlcmd with -I (QUOTED_IDENTIFIER ON) and SQLCMD mode for :r */
:r /scripts/01_create_database.sql
:r /scripts/02_tables.sql
:r /scripts/03_indexes.sql
:r /scripts/04_reference_data.sql
:r /scripts/05_master_data.sql
:r /scripts/06_scheduled_flights_and_fares.sql
:r /scripts/07a_scenarios.sql
:r /scripts/07b_bulk_bookings.sql
:r /scripts/07c_meal_requests.sql
:r /scripts/08_verification.sql
