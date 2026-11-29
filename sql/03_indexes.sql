/*
================================================================================
  TSI_DB — 03_indexes.sql
  BASELINE INDEXES ONLY.

  These indexes support FK join paths and the filtered unique rule on lap infants.
  Do NOT add query-specific or "optimization strategy" indexes here — the team
  will design those later against a clean baseline.

  Baseline indexes:
    - IX_TICKET_booking_id
    - IX_TICKET_passenger_id
    - IX_TICKET_scheduled_flight_id
    - UQ_TICKET_lap_adult_ticket_id (filtered unique)
    - IX_SCHEDULED_FLIGHT_flight_id
    - IX_SCHEDULED_FLIGHT_aircraft_code
    - IX_FLIGHT_origin_airport_code
    - IX_FLIGHT_destination_airport_code
    - IX_BOOKING_customer_id
    - IX_BOOKING_airline_id
    - IX_CITY_country_id
    - IX_AIRPORT_city_code
    - IX_PAYMENT_booking_id
    - IX_RESCHEDULE_LOG_ticket_id
    - IX_CANCELLATION_ticket_id (covered by UQ, skipped)
    - IX_CREDIT_ENTRY_credit_account_id
    - IX_FLIGHT_MEAL_meal_id
    - IX_AIRCRAFT_airline_id
    - IX_AIRLINE_CLASS_POLICY_class_code
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

/* Drop baseline indexes if re-running (tables may already exist) */
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_TICKET_booking_id' AND object_id = OBJECT_ID(N'dbo.TICKET'))
    DROP INDEX IX_TICKET_booking_id ON dbo.TICKET;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_TICKET_passenger_id' AND object_id = OBJECT_ID(N'dbo.TICKET'))
    DROP INDEX IX_TICKET_passenger_id ON dbo.TICKET;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_TICKET_scheduled_flight_id' AND object_id = OBJECT_ID(N'dbo.TICKET'))
    DROP INDEX IX_TICKET_scheduled_flight_id ON dbo.TICKET;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_TICKET_lap_adult_ticket_id' AND object_id = OBJECT_ID(N'dbo.TICKET'))
    DROP INDEX UQ_TICKET_lap_adult_ticket_id ON dbo.TICKET;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_SCHEDULED_FLIGHT_flight_id' AND object_id = OBJECT_ID(N'dbo.SCHEDULED_FLIGHT'))
    DROP INDEX IX_SCHEDULED_FLIGHT_flight_id ON dbo.SCHEDULED_FLIGHT;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_SCHEDULED_FLIGHT_aircraft_code' AND object_id = OBJECT_ID(N'dbo.SCHEDULED_FLIGHT'))
    DROP INDEX IX_SCHEDULED_FLIGHT_aircraft_code ON dbo.SCHEDULED_FLIGHT;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_FLIGHT_origin_airport_code' AND object_id = OBJECT_ID(N'dbo.FLIGHT'))
    DROP INDEX IX_FLIGHT_origin_airport_code ON dbo.FLIGHT;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_FLIGHT_destination_airport_code' AND object_id = OBJECT_ID(N'dbo.FLIGHT'))
    DROP INDEX IX_FLIGHT_destination_airport_code ON dbo.FLIGHT;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_BOOKING_customer_id' AND object_id = OBJECT_ID(N'dbo.BOOKING'))
    DROP INDEX IX_BOOKING_customer_id ON dbo.BOOKING;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_BOOKING_airline_id' AND object_id = OBJECT_ID(N'dbo.BOOKING'))
    DROP INDEX IX_BOOKING_airline_id ON dbo.BOOKING;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CITY_country_id' AND object_id = OBJECT_ID(N'dbo.CITY'))
    DROP INDEX IX_CITY_country_id ON dbo.CITY;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_AIRPORT_city_code' AND object_id = OBJECT_ID(N'dbo.AIRPORT'))
    DROP INDEX IX_AIRPORT_city_code ON dbo.AIRPORT;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_PAYMENT_booking_id' AND object_id = OBJECT_ID(N'dbo.PAYMENT'))
    DROP INDEX IX_PAYMENT_booking_id ON dbo.PAYMENT;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_RESCHEDULE_LOG_ticket_id' AND object_id = OBJECT_ID(N'dbo.RESCHEDULE_LOG'))
    DROP INDEX IX_RESCHEDULE_LOG_ticket_id ON dbo.RESCHEDULE_LOG;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CREDIT_ENTRY_credit_account_id' AND object_id = OBJECT_ID(N'dbo.CREDIT_ENTRY'))
    DROP INDEX IX_CREDIT_ENTRY_credit_account_id ON dbo.CREDIT_ENTRY;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_FLIGHT_MEAL_meal_id' AND object_id = OBJECT_ID(N'dbo.FLIGHT_MEAL'))
    DROP INDEX IX_FLIGHT_MEAL_meal_id ON dbo.FLIGHT_MEAL;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_AIRCRAFT_airline_id' AND object_id = OBJECT_ID(N'dbo.AIRCRAFT'))
    DROP INDEX IX_AIRCRAFT_airline_id ON dbo.AIRCRAFT;
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_AIRLINE_CLASS_POLICY_class_code' AND object_id = OBJECT_ID(N'dbo.AIRLINE_CLASS_POLICY'))
    DROP INDEX IX_AIRLINE_CLASS_POLICY_class_code ON dbo.AIRLINE_CLASS_POLICY;
GO

CREATE NONCLUSTERED INDEX IX_TICKET_booking_id ON dbo.TICKET (booking_id);
CREATE NONCLUSTERED INDEX IX_TICKET_passenger_id ON dbo.TICKET (passenger_id);
CREATE NONCLUSTERED INDEX IX_TICKET_scheduled_flight_id ON dbo.TICKET (scheduled_flight_id);

/* Each adult carries at most one lap infant */
CREATE UNIQUE NONCLUSTERED INDEX UQ_TICKET_lap_adult_ticket_id
    ON dbo.TICKET (lap_adult_ticket_id)
    WHERE lap_adult_ticket_id IS NOT NULL;

CREATE NONCLUSTERED INDEX IX_SCHEDULED_FLIGHT_flight_id ON dbo.SCHEDULED_FLIGHT (flight_id);
CREATE NONCLUSTERED INDEX IX_SCHEDULED_FLIGHT_aircraft_code ON dbo.SCHEDULED_FLIGHT (aircraft_code);

CREATE NONCLUSTERED INDEX IX_FLIGHT_origin_airport_code ON dbo.FLIGHT (origin_airport_code);
CREATE NONCLUSTERED INDEX IX_FLIGHT_destination_airport_code ON dbo.FLIGHT (destination_airport_code);

CREATE NONCLUSTERED INDEX IX_BOOKING_customer_id ON dbo.BOOKING (customer_id);
CREATE NONCLUSTERED INDEX IX_BOOKING_airline_id ON dbo.BOOKING (airline_id);

CREATE NONCLUSTERED INDEX IX_CITY_country_id ON dbo.CITY (country_id);
CREATE NONCLUSTERED INDEX IX_AIRPORT_city_code ON dbo.AIRPORT (city_code);

CREATE NONCLUSTERED INDEX IX_PAYMENT_booking_id ON dbo.PAYMENT (booking_id);
CREATE NONCLUSTERED INDEX IX_RESCHEDULE_LOG_ticket_id ON dbo.RESCHEDULE_LOG (ticket_id);
CREATE NONCLUSTERED INDEX IX_CREDIT_ENTRY_credit_account_id ON dbo.CREDIT_ENTRY (credit_account_id);
CREATE NONCLUSTERED INDEX IX_FLIGHT_MEAL_meal_id ON dbo.FLIGHT_MEAL (meal_id);
CREATE NONCLUSTERED INDEX IX_AIRCRAFT_airline_id ON dbo.AIRCRAFT (airline_id);
CREATE NONCLUSTERED INDEX IX_AIRLINE_CLASS_POLICY_class_code ON dbo.AIRLINE_CLASS_POLICY (class_code);
GO

PRINT N'03_indexes.sql: baseline indexes created.';
GO
