/*
================================================================================
  TSI_DB — run_all.sql
  Builds the base database (scripts 01 -> 08) in one go.

  HOW TO RUN IN SSMS (Windows)
    1. Query menu -> SQLCMD Mode (must be ON, otherwise :setvar / :r fail).
    2. Edit the ScriptRoot line below to the full path of this project's "sql"
       folder, with NO trailing backslash and NO spaces anywhere in the path
       (e.g. C:\TSI_FlightReservation\sql, not C:\My Files\...).
    3. Execute the whole file (nothing highlighted). Takes roughly 6-7 minutes
       (07b_bulk_bookings.sql is the slow step).

  Feature objects (constraints, procedures, triggers, optimizations) are NOT
  part of this base build. Deploy them afterwards in the order given in
  docs/README.md.
================================================================================
*/
:setvar ScriptRoot "C:\TSI_FlightReservation\sql"

:r $(ScriptRoot)\01_create_database.sql
:r $(ScriptRoot)\02_tables.sql
:r $(ScriptRoot)\03_indexes.sql
:r $(ScriptRoot)\04_reference_data.sql
:r $(ScriptRoot)\05_master_data.sql
:r $(ScriptRoot)\06_scheduled_flights_and_fares.sql
:r $(ScriptRoot)\07a_scenarios.sql
:r $(ScriptRoot)\07b_bulk_bookings.sql
:r $(ScriptRoot)\07c_meal_requests.sql
:r $(ScriptRoot)\08_verification.sql
