/*
================================================================================
  TSI_DB — 02_tables.sql
  Drop (reverse dependency order) then create all 28 tables with named constraints.
  Fixed as-of date for DOB checks: 2026-11-24.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*------------------------------------------------------------------------------
  DROP — reverse dependency order (section 12.2)
------------------------------------------------------------------------------*/
IF OBJECT_ID(N'dbo.CREDIT_USAGE', N'U') IS NOT NULL DROP TABLE dbo.CREDIT_USAGE;
IF OBJECT_ID(N'dbo.CREDIT_ENTRY', N'U') IS NOT NULL DROP TABLE dbo.CREDIT_ENTRY;
IF OBJECT_ID(N'dbo.CANCELLATION', N'U') IS NOT NULL DROP TABLE dbo.CANCELLATION;
IF OBJECT_ID(N'dbo.RESCHEDULE_LOG', N'U') IS NOT NULL DROP TABLE dbo.RESCHEDULE_LOG;
IF OBJECT_ID(N'dbo.PAYMENT', N'U') IS NOT NULL DROP TABLE dbo.PAYMENT;
IF OBJECT_ID(N'dbo.TICKET', N'U') IS NOT NULL DROP TABLE dbo.TICKET;
IF OBJECT_ID(N'dbo.BOOKING', N'U') IS NOT NULL DROP TABLE dbo.BOOKING;
IF OBJECT_ID(N'dbo.SCHEDULED_FLIGHT_FARE', N'U') IS NOT NULL DROP TABLE dbo.SCHEDULED_FLIGHT_FARE;
IF OBJECT_ID(N'dbo.FLIGHT_MEAL', N'U') IS NOT NULL DROP TABLE dbo.FLIGHT_MEAL;
IF OBJECT_ID(N'dbo.SCHEDULED_FLIGHT', N'U') IS NOT NULL DROP TABLE dbo.SCHEDULED_FLIGHT;
IF OBJECT_ID(N'dbo.FLIGHT', N'U') IS NOT NULL DROP TABLE dbo.FLIGHT;
IF OBJECT_ID(N'dbo.AIRCRAFT_CLASS_CAPACITY', N'U') IS NOT NULL DROP TABLE dbo.AIRCRAFT_CLASS_CAPACITY;
IF OBJECT_ID(N'dbo.AIRPORT', N'U') IS NOT NULL DROP TABLE dbo.AIRPORT;
IF OBJECT_ID(N'dbo.CREDIT_ACCOUNT', N'U') IS NOT NULL DROP TABLE dbo.CREDIT_ACCOUNT;
IF OBJECT_ID(N'dbo.AIRCRAFT', N'U') IS NOT NULL DROP TABLE dbo.AIRCRAFT;
IF OBJECT_ID(N'dbo.AIRLINE_CLASS_POLICY', N'U') IS NOT NULL DROP TABLE dbo.AIRLINE_CLASS_POLICY;
IF OBJECT_ID(N'dbo.CITY', N'U') IS NOT NULL DROP TABLE dbo.CITY;
IF OBJECT_ID(N'dbo.PASSENGER', N'U') IS NOT NULL DROP TABLE dbo.PASSENGER;
IF OBJECT_ID(N'dbo.CUSTOMER', N'U') IS NOT NULL DROP TABLE dbo.CUSTOMER;
IF OBJECT_ID(N'dbo.AIRLINE', N'U') IS NOT NULL DROP TABLE dbo.AIRLINE;
IF OBJECT_ID(N'dbo.MEAL', N'U') IS NOT NULL DROP TABLE dbo.MEAL;
IF OBJECT_ID(N'dbo.MEAL_SERVICE_LEVEL', N'U') IS NOT NULL DROP TABLE dbo.MEAL_SERVICE_LEVEL;
IF OBJECT_ID(N'dbo.PAYMENT_METHOD', N'U') IS NOT NULL DROP TABLE dbo.PAYMENT_METHOD;
IF OBJECT_ID(N'dbo.RESERVATION_STATUS', N'U') IS NOT NULL DROP TABLE dbo.RESERVATION_STATUS;
IF OBJECT_ID(N'dbo.TRIP_TYPE', N'U') IS NOT NULL DROP TABLE dbo.TRIP_TYPE;
IF OBJECT_ID(N'dbo.AGE_CATEGORY', N'U') IS NOT NULL DROP TABLE dbo.AGE_CATEGORY;
IF OBJECT_ID(N'dbo.TRAVEL_CLASS', N'U') IS NOT NULL DROP TABLE dbo.TRAVEL_CLASS;
IF OBJECT_ID(N'dbo.COUNTRY', N'U') IS NOT NULL DROP TABLE dbo.COUNTRY;
GO

/*==============================================================================
  CREATE — dependency order group (1)
==============================================================================*/

CREATE TABLE dbo.COUNTRY (
    country_id   INT IDENTITY(1,1) NOT NULL,
    country_name VARCHAR(60)       NOT NULL,
    CONSTRAINT PK_COUNTRY PRIMARY KEY (country_id),
    CONSTRAINT UQ_COUNTRY_country_name UNIQUE (country_name)
);
GO

CREATE TABLE dbo.TRAVEL_CLASS (
    class_code CHAR(1)     NOT NULL,
    class_name VARCHAR(20) NOT NULL,
    CONSTRAINT PK_TRAVEL_CLASS PRIMARY KEY (class_code),
    CONSTRAINT UQ_TRAVEL_CLASS_class_name UNIQUE (class_name)
);
GO

CREATE TABLE dbo.AGE_CATEGORY (
    age_category_code CHAR(3)     NOT NULL,
    category_name     VARCHAR(10) NOT NULL,
    min_age           TINYINT     NOT NULL,
    max_age           TINYINT     NULL,
    CONSTRAINT PK_AGE_CATEGORY PRIMARY KEY (age_category_code),
    CONSTRAINT UQ_AGE_CATEGORY_category_name UNIQUE (category_name),
    CONSTRAINT CK_AGE_CATEGORY_max_ge_min CHECK (max_age IS NULL OR max_age >= min_age)
);
GO

CREATE TABLE dbo.TRIP_TYPE (
    trip_type_code CHAR(2)     NOT NULL,
    trip_type_name VARCHAR(20) NOT NULL,
    CONSTRAINT PK_TRIP_TYPE PRIMARY KEY (trip_type_code),
    CONSTRAINT UQ_TRIP_TYPE_trip_type_name UNIQUE (trip_type_name)
);
GO

CREATE TABLE dbo.RESERVATION_STATUS (
    status_code        VARCHAR(12)  NOT NULL,
    status_description VARCHAR(100) NOT NULL,
    CONSTRAINT PK_RESERVATION_STATUS PRIMARY KEY (status_code)
);
GO

CREATE TABLE dbo.PAYMENT_METHOD (
    payment_method_code VARCHAR(15) NOT NULL,
    method_name         VARCHAR(30) NOT NULL,
    CONSTRAINT PK_PAYMENT_METHOD PRIMARY KEY (payment_method_code),
    CONSTRAINT UQ_PAYMENT_METHOD_method_name UNIQUE (method_name)
);
GO

CREATE TABLE dbo.MEAL_SERVICE_LEVEL (
    service_level_code VARCHAR(12) NOT NULL,
    level_name         VARCHAR(30) NOT NULL,
    min_duration_min   SMALLINT    NOT NULL,
    max_duration_min   SMALLINT    NULL,
    CONSTRAINT PK_MEAL_SERVICE_LEVEL PRIMARY KEY (service_level_code),
    CONSTRAINT CK_MEAL_SERVICE_LEVEL_max_gt_min CHECK (
        max_duration_min IS NULL OR max_duration_min > min_duration_min
    )
);
GO

CREATE TABLE dbo.MEAL (
    meal_id        INT IDENTITY(1,1) NOT NULL,
    meal_name      VARCHAR(60)       NOT NULL,
    meal_category  VARCHAR(15)       NOT NULL,
    is_child_meal  BIT               NOT NULL CONSTRAINT DF_MEAL_is_child_meal DEFAULT (0),
    CONSTRAINT PK_MEAL PRIMARY KEY (meal_id),
    CONSTRAINT UQ_MEAL_meal_name UNIQUE (meal_name),
    CONSTRAINT CK_MEAL_meal_category CHECK (meal_category IN ('Vegetarian', 'Non-Vegetarian'))
);
GO

CREATE TABLE dbo.AIRLINE (
    airline_id                   INT IDENTITY(1,1) NOT NULL,
    airline_code                 VARCHAR(3)        NOT NULL,
    airline_name                 VARCHAR(60)       NOT NULL,
    max_pax_per_booking          TINYINT           NULL,
    child_fare_pct               DECIMAL(5,2)      NOT NULL,
    senior_fare_pct              DECIMAL(5,2)      NOT NULL,
    infant_lap_fare_pct          DECIMAL(5,2)      NOT NULL,
    offers_um_service            BIT               NOT NULL CONSTRAINT DF_AIRLINE_offers_um_service DEFAULT (0),
    um_fee                       DECIMAL(8,2)      NULL,
    offers_wheelchair            BIT               NOT NULL CONSTRAINT DF_AIRLINE_offers_wheelchair DEFAULT (0),
    extra_baggage_price_per_kg   DECIMAL(6,2)      NOT NULL,
    CONSTRAINT PK_AIRLINE PRIMARY KEY (airline_id),
    CONSTRAINT UQ_AIRLINE_airline_code UNIQUE (airline_code),
    CONSTRAINT UQ_AIRLINE_airline_name UNIQUE (airline_name),
    CONSTRAINT CK_AIRLINE_max_pax_positive CHECK (max_pax_per_booking IS NULL OR max_pax_per_booking > 0),
    CONSTRAINT CK_AIRLINE_child_fare_pct CHECK (child_fare_pct BETWEEN 0 AND 100),
    CONSTRAINT CK_AIRLINE_senior_fare_pct CHECK (senior_fare_pct BETWEEN 0 AND 100),
    CONSTRAINT CK_AIRLINE_infant_lap_fare_pct CHECK (infant_lap_fare_pct BETWEEN 10 AND 15),
    CONSTRAINT CK_AIRLINE_um_fee_nonneg CHECK (um_fee IS NULL OR um_fee >= 0),
    CONSTRAINT CK_AIRLINE_extra_baggage_price CHECK (extra_baggage_price_per_kg >= 0),
    CONSTRAINT CK_AIRLINE_um_fee_required CHECK (offers_um_service = 0 OR um_fee IS NOT NULL)
);
GO

CREATE TABLE dbo.CUSTOMER (
    customer_id   INT IDENTITY(1,1) NOT NULL,
    full_name     VARCHAR(80)       NOT NULL,
    email         VARCHAR(100)      NOT NULL,
    phone         VARCHAR(20)       NULL,
    registered_at DATETIMEOFFSET(0) NOT NULL CONSTRAINT DF_CUSTOMER_registered_at DEFAULT (SYSDATETIMEOFFSET()),
    CONSTRAINT PK_CUSTOMER PRIMARY KEY (customer_id),
    CONSTRAINT UQ_CUSTOMER_email UNIQUE (email)
);
GO

CREATE TABLE dbo.PASSENGER (
    passenger_id    INT IDENTITY(1,1) NOT NULL,
    first_name      VARCHAR(40)       NOT NULL,
    last_name       VARCHAR(40)       NOT NULL,
    date_of_birth   DATE              NOT NULL,
    passport_number VARCHAR(20)       NOT NULL,
    CONSTRAINT PK_PASSENGER PRIMARY KEY (passenger_id),
    CONSTRAINT UQ_PASSENGER_passport_number UNIQUE (passport_number),
    /* Deterministic as-of date: DOB must be on or before project fixed date */
    CONSTRAINT CK_PASSENGER_dob_asof CHECK (date_of_birth <= '2026-11-24')
);
GO

/*==============================================================================
  CREATE — dependency order group (2)
==============================================================================*/

CREATE TABLE dbo.CITY (
    city_code  CHAR(3)     NOT NULL,
    city_name  VARCHAR(60) NOT NULL,
    country_id INT         NOT NULL,
    CONSTRAINT PK_CITY PRIMARY KEY (city_code),
    CONSTRAINT FK_CITY_COUNTRY FOREIGN KEY (country_id) REFERENCES dbo.COUNTRY (country_id)
);
GO

CREATE TABLE dbo.AIRLINE_CLASS_POLICY (
    airline_id       INT          NOT NULL,
    class_code       CHAR(1)      NOT NULL,
    free_baggage_kg  DECIMAL(5,1) NOT NULL,
    reschedule_fee   DECIMAL(8,2) NOT NULL,
    CONSTRAINT PK_AIRLINE_CLASS_POLICY PRIMARY KEY (airline_id, class_code),
    CONSTRAINT FK_AIRLINE_CLASS_POLICY_AIRLINE FOREIGN KEY (airline_id) REFERENCES dbo.AIRLINE (airline_id),
    CONSTRAINT FK_AIRLINE_CLASS_POLICY_TRAVEL_CLASS FOREIGN KEY (class_code) REFERENCES dbo.TRAVEL_CLASS (class_code),
    CONSTRAINT CK_AIRLINE_CLASS_POLICY_free_baggage CHECK (free_baggage_kg >= 0),
    CONSTRAINT CK_AIRLINE_CLASS_POLICY_reschedule_fee CHECK (reschedule_fee >= 0)
);
GO

CREATE TABLE dbo.AIRCRAFT (
    aircraft_code VARCHAR(10) NOT NULL,
    airline_id    INT         NOT NULL,
    model_name    VARCHAR(40) NOT NULL,
    CONSTRAINT PK_AIRCRAFT PRIMARY KEY (aircraft_code),
    CONSTRAINT FK_AIRCRAFT_AIRLINE FOREIGN KEY (airline_id) REFERENCES dbo.AIRLINE (airline_id)
);
GO

CREATE TABLE dbo.CREDIT_ACCOUNT (
    credit_account_id INT IDENTITY(1,1) NOT NULL,
    customer_id       INT               NOT NULL,
    opened_date       DATE              NOT NULL,
    CONSTRAINT PK_CREDIT_ACCOUNT PRIMARY KEY (credit_account_id),
    CONSTRAINT UQ_CREDIT_ACCOUNT_customer_id UNIQUE (customer_id),
    CONSTRAINT FK_CREDIT_ACCOUNT_CUSTOMER FOREIGN KEY (customer_id) REFERENCES dbo.CUSTOMER (customer_id)
);
GO

/*==============================================================================
  CREATE — dependency order group (3)
==============================================================================*/

CREATE TABLE dbo.AIRPORT (
    airport_code CHAR(3)     NOT NULL,
    airport_name VARCHAR(80) NOT NULL,
    city_code    CHAR(3)     NOT NULL,
    CONSTRAINT PK_AIRPORT PRIMARY KEY (airport_code),
    CONSTRAINT UQ_AIRPORT_airport_name UNIQUE (airport_name),
    CONSTRAINT FK_AIRPORT_CITY FOREIGN KEY (city_code) REFERENCES dbo.CITY (city_code)
);
GO

CREATE TABLE dbo.AIRCRAFT_CLASS_CAPACITY (
    aircraft_code VARCHAR(10) NOT NULL,
    class_code    CHAR(1)     NOT NULL,
    seat_capacity SMALLINT    NOT NULL,
    CONSTRAINT PK_AIRCRAFT_CLASS_CAPACITY PRIMARY KEY (aircraft_code, class_code),
    CONSTRAINT FK_AIRCRAFT_CLASS_CAPACITY_AIRCRAFT FOREIGN KEY (aircraft_code) REFERENCES dbo.AIRCRAFT (aircraft_code),
    CONSTRAINT FK_AIRCRAFT_CLASS_CAPACITY_TRAVEL_CLASS FOREIGN KEY (class_code) REFERENCES dbo.TRAVEL_CLASS (class_code),
    CONSTRAINT CK_AIRCRAFT_CLASS_CAPACITY_seat_capacity CHECK (seat_capacity > 0)
);
GO

/*==============================================================================
  CREATE — dependency order group (4)
==============================================================================*/

CREATE TABLE dbo.FLIGHT (
    flight_id               INT IDENTITY(1,1) NOT NULL,
    airline_id              INT               NOT NULL,
    flight_number           VARCHAR(8)        NOT NULL,
    origin_airport_code     CHAR(3)           NOT NULL,
    destination_airport_code CHAR(3)          NOT NULL,
    CONSTRAINT PK_FLIGHT PRIMARY KEY (flight_id),
    CONSTRAINT UQ_FLIGHT_airline_flight_number UNIQUE (airline_id, flight_number),
    CONSTRAINT FK_FLIGHT_AIRLINE FOREIGN KEY (airline_id) REFERENCES dbo.AIRLINE (airline_id),
    CONSTRAINT FK_FLIGHT_AIRPORT_origin FOREIGN KEY (origin_airport_code) REFERENCES dbo.AIRPORT (airport_code),
    CONSTRAINT FK_FLIGHT_AIRPORT_destination FOREIGN KEY (destination_airport_code) REFERENCES dbo.AIRPORT (airport_code),
    CONSTRAINT CK_FLIGHT_origin_ne_destination CHECK (origin_airport_code <> destination_airport_code)
);
GO

/*==============================================================================
  CREATE — dependency order group (5)
==============================================================================*/

CREATE TABLE dbo.SCHEDULED_FLIGHT (
    scheduled_flight_id INT IDENTITY(1,1) NOT NULL,
    flight_id           INT               NOT NULL,
    aircraft_code       VARCHAR(10)       NOT NULL,
    departure_dt        DATETIMEOFFSET(0) NOT NULL,
    arrival_dt          DATETIMEOFFSET(0) NOT NULL,
    CONSTRAINT PK_SCHEDULED_FLIGHT PRIMARY KEY (scheduled_flight_id),
    CONSTRAINT UQ_SCHEDULED_FLIGHT_flight_departure UNIQUE (flight_id, departure_dt),
    CONSTRAINT FK_SCHEDULED_FLIGHT_FLIGHT FOREIGN KEY (flight_id) REFERENCES dbo.FLIGHT (flight_id),
    CONSTRAINT FK_SCHEDULED_FLIGHT_AIRCRAFT FOREIGN KEY (aircraft_code) REFERENCES dbo.AIRCRAFT (aircraft_code),
    CONSTRAINT CK_SCHEDULED_FLIGHT_arrival_after_departure CHECK (arrival_dt > departure_dt)
);
GO

CREATE TABLE dbo.FLIGHT_MEAL (
    flight_id INT NOT NULL,
    meal_id   INT NOT NULL,
    CONSTRAINT PK_FLIGHT_MEAL PRIMARY KEY (flight_id, meal_id),
    CONSTRAINT FK_FLIGHT_MEAL_FLIGHT FOREIGN KEY (flight_id) REFERENCES dbo.FLIGHT (flight_id),
    CONSTRAINT FK_FLIGHT_MEAL_MEAL FOREIGN KEY (meal_id) REFERENCES dbo.MEAL (meal_id)
);
GO

/*==============================================================================
  CREATE — dependency order group (6)
==============================================================================*/

CREATE TABLE dbo.SCHEDULED_FLIGHT_FARE (
    scheduled_flight_id INT            NOT NULL,
    class_code          CHAR(1)        NOT NULL,
    base_adult_fare     DECIMAL(10,2)  NOT NULL,
    CONSTRAINT PK_SCHEDULED_FLIGHT_FARE PRIMARY KEY (scheduled_flight_id, class_code),
    CONSTRAINT FK_SCHEDULED_FLIGHT_FARE_SCHEDULED_FLIGHT FOREIGN KEY (scheduled_flight_id)
        REFERENCES dbo.SCHEDULED_FLIGHT (scheduled_flight_id),
    CONSTRAINT FK_SCHEDULED_FLIGHT_FARE_TRAVEL_CLASS FOREIGN KEY (class_code)
        REFERENCES dbo.TRAVEL_CLASS (class_code),
    CONSTRAINT CK_SCHEDULED_FLIGHT_FARE_base_adult_fare CHECK (base_adult_fare > 0)
);
GO

CREATE TABLE dbo.BOOKING (
    booking_id       INT IDENTITY(1,1) NOT NULL,
    booking_ref      VARCHAR(10)       NOT NULL,
    customer_id      INT               NOT NULL,
    airline_id       INT               NOT NULL,
    trip_type_code   CHAR(2)           NOT NULL,
    booking_datetime DATETIMEOFFSET(0) NOT NULL,
    CONSTRAINT PK_BOOKING PRIMARY KEY (booking_id),
    CONSTRAINT UQ_BOOKING_booking_ref UNIQUE (booking_ref),
    CONSTRAINT FK_BOOKING_CUSTOMER FOREIGN KEY (customer_id) REFERENCES dbo.CUSTOMER (customer_id),
    CONSTRAINT FK_BOOKING_AIRLINE FOREIGN KEY (airline_id) REFERENCES dbo.AIRLINE (airline_id),
    CONSTRAINT FK_BOOKING_TRIP_TYPE FOREIGN KEY (trip_type_code) REFERENCES dbo.TRIP_TYPE (trip_type_code)
);
GO

/*==============================================================================
  CREATE — dependency order group (7)
==============================================================================*/

CREATE TABLE dbo.TICKET (
    ticket_id              INT IDENTITY(1,1) NOT NULL,
    booking_id             INT               NOT NULL,
    passenger_id           INT               NOT NULL,
    segment_no             TINYINT           NOT NULL,
    scheduled_flight_id    INT               NOT NULL,
    class_code             CHAR(1)           NOT NULL,
    age_category_code      CHAR(3)           NOT NULL,
    infant_seating         VARCHAR(4)        NULL,
    lap_adult_ticket_id    INT               NULL,
    status_code            VARCHAR(12)       NOT NULL,
    original_departure_dt  DATETIMEOFFSET(0) NOT NULL,
    fare_paid              DECIMAL(10,2)     NOT NULL,
    meal_id                INT               NULL,
    wheelchair_requested   BIT               NOT NULL CONSTRAINT DF_TICKET_wheelchair_requested DEFAULT (0),
    um_service_booked      BIT               NOT NULL CONSTRAINT DF_TICKET_um_service_booked DEFAULT (0),
    um_fee_charged         DECIMAL(8,2)      NOT NULL CONSTRAINT DF_TICKET_um_fee_charged DEFAULT (0),
    extra_baggage_kg       DECIMAL(5,1)      NOT NULL CONSTRAINT DF_TICKET_extra_baggage_kg DEFAULT (0),
    extra_baggage_charge   DECIMAL(8,2)      NOT NULL CONSTRAINT DF_TICKET_extra_baggage_charge DEFAULT (0),
    occupies_seat AS (CASE WHEN infant_seating = 'LAP' THEN CAST(0 AS BIT) ELSE CAST(1 AS BIT) END) PERSISTED,
    CONSTRAINT PK_TICKET PRIMARY KEY (ticket_id),
    CONSTRAINT UQ_TICKET_booking_passenger_segment UNIQUE (booking_id, passenger_id, segment_no),
    CONSTRAINT FK_TICKET_BOOKING FOREIGN KEY (booking_id) REFERENCES dbo.BOOKING (booking_id),
    CONSTRAINT FK_TICKET_PASSENGER FOREIGN KEY (passenger_id) REFERENCES dbo.PASSENGER (passenger_id),
    CONSTRAINT FK_TICKET_SCHEDULED_FLIGHT FOREIGN KEY (scheduled_flight_id)
        REFERENCES dbo.SCHEDULED_FLIGHT (scheduled_flight_id),
    CONSTRAINT FK_TICKET_TRAVEL_CLASS FOREIGN KEY (class_code) REFERENCES dbo.TRAVEL_CLASS (class_code),
    CONSTRAINT FK_TICKET_AGE_CATEGORY FOREIGN KEY (age_category_code) REFERENCES dbo.AGE_CATEGORY (age_category_code),
    CONSTRAINT FK_TICKET_TICKET_lap_adult FOREIGN KEY (lap_adult_ticket_id) REFERENCES dbo.TICKET (ticket_id),
    CONSTRAINT FK_TICKET_RESERVATION_STATUS FOREIGN KEY (status_code) REFERENCES dbo.RESERVATION_STATUS (status_code),
    CONSTRAINT FK_TICKET_MEAL FOREIGN KEY (meal_id) REFERENCES dbo.MEAL (meal_id),
    CONSTRAINT CK_TICKET_segment_no CHECK (segment_no >= 1),
    CONSTRAINT CK_TICKET_infant_seating CHECK (infant_seating IS NULL OR infant_seating IN ('LAP', 'SEAT')),
    CONSTRAINT CK_TICKET_fare_paid CHECK (fare_paid >= 0),
    CONSTRAINT CK_TICKET_um_fee_charged CHECK (um_fee_charged >= 0),
    CONSTRAINT CK_TICKET_extra_baggage_kg CHECK (extra_baggage_kg >= 0),
    CONSTRAINT CK_TICKET_extra_baggage_charge CHECK (extra_baggage_charge >= 0),
    /* infant_seating NOT NULL iff age_category_code = 'INF' */
    CONSTRAINT CK_TICKET_infant_seating_iff_inf CHECK (
        (age_category_code = 'INF' AND infant_seating IS NOT NULL)
        OR (age_category_code <> 'INF' AND infant_seating IS NULL)
    ),
    /* lap_adult_ticket_id NOT NULL iff infant_seating = 'LAP' */
    CONSTRAINT CK_TICKET_lap_adult_iff_lap CHECK (
        (infant_seating = 'LAP' AND lap_adult_ticket_id IS NOT NULL)
        OR (ISNULL(infant_seating, '') <> 'LAP' AND lap_adult_ticket_id IS NULL)
    ),
    /* um_service_booked = 0 implies um_fee_charged = 0 */
    CONSTRAINT CK_TICKET_um_fee_when_booked CHECK (
        um_service_booked = 1 OR um_fee_charged = 0
    ),
    /* extra_baggage_kg = 0 implies extra_baggage_charge = 0 */
    CONSTRAINT CK_TICKET_baggage_charge_when_kg CHECK (
        extra_baggage_kg > 0 OR extra_baggage_charge = 0
    ),
    /* lap_adult_ticket_id <> ticket_id (self-carry not allowed) */
    CONSTRAINT CK_TICKET_lap_adult_ne_self CHECK (
        lap_adult_ticket_id IS NULL OR lap_adult_ticket_id <> ticket_id
    )
);
GO

CREATE TABLE dbo.PAYMENT (
    payment_id          INT IDENTITY(1,1) NOT NULL,
    booking_id          INT               NOT NULL,
    payment_method_code VARCHAR(15)       NOT NULL,
    amount              DECIMAL(10,2)     NOT NULL,
    payment_datetime    DATETIMEOFFSET(0) NOT NULL,
    payment_purpose     VARCHAR(10)       NOT NULL,
    CONSTRAINT PK_PAYMENT PRIMARY KEY (payment_id),
    CONSTRAINT FK_PAYMENT_BOOKING FOREIGN KEY (booking_id) REFERENCES dbo.BOOKING (booking_id),
    CONSTRAINT FK_PAYMENT_PAYMENT_METHOD FOREIGN KEY (payment_method_code)
        REFERENCES dbo.PAYMENT_METHOD (payment_method_code),
    CONSTRAINT CK_PAYMENT_amount CHECK (amount > 0),
    CONSTRAINT CK_PAYMENT_payment_purpose CHECK (payment_purpose IN ('BOOKING', 'RESCHEDULE'))
);
GO

/*==============================================================================
  CREATE — dependency order group (8)
==============================================================================*/

CREATE TABLE dbo.RESCHEDULE_LOG (
    reschedule_id            INT IDENTITY(1,1) NOT NULL,
    ticket_id                INT               NOT NULL,
    old_scheduled_flight_id  INT               NOT NULL,
    new_scheduled_flight_id  INT               NOT NULL,
    requested_datetime       DATETIMEOFFSET(0) NOT NULL,
    reschedule_fee           DECIMAL(8,2)      NOT NULL,
    fare_difference_charged  DECIMAL(10,2)     NOT NULL,
    CONSTRAINT PK_RESCHEDULE_LOG PRIMARY KEY (reschedule_id),
    CONSTRAINT FK_RESCHEDULE_LOG_TICKET FOREIGN KEY (ticket_id) REFERENCES dbo.TICKET (ticket_id),
    CONSTRAINT FK_RESCHEDULE_LOG_SCHEDULED_FLIGHT_old FOREIGN KEY (old_scheduled_flight_id)
        REFERENCES dbo.SCHEDULED_FLIGHT (scheduled_flight_id),
    CONSTRAINT FK_RESCHEDULE_LOG_SCHEDULED_FLIGHT_new FOREIGN KEY (new_scheduled_flight_id)
        REFERENCES dbo.SCHEDULED_FLIGHT (scheduled_flight_id),
    CONSTRAINT CK_RESCHEDULE_LOG_reschedule_fee CHECK (reschedule_fee >= 0),
    CONSTRAINT CK_RESCHEDULE_LOG_fare_difference CHECK (fare_difference_charged >= 0),
    CONSTRAINT CK_RESCHEDULE_LOG_old_ne_new CHECK (old_scheduled_flight_id <> new_scheduled_flight_id)
);
GO

CREATE TABLE dbo.CANCELLATION (
    cancellation_id   INT IDENTITY(1,1) NOT NULL,
    ticket_id         INT               NOT NULL,
    cancelled_datetime DATETIMEOFFSET(0) NOT NULL,
    credit_issued     DECIMAL(10,2)     NOT NULL,
    forfeited_amount  DECIMAL(10,2)     NOT NULL,
    CONSTRAINT PK_CANCELLATION PRIMARY KEY (cancellation_id),
    CONSTRAINT UQ_CANCELLATION_ticket_id UNIQUE (ticket_id),
    CONSTRAINT FK_CANCELLATION_TICKET FOREIGN KEY (ticket_id) REFERENCES dbo.TICKET (ticket_id),
    CONSTRAINT CK_CANCELLATION_credit_issued CHECK (credit_issued >= 0),
    CONSTRAINT CK_CANCELLATION_forfeited_amount CHECK (forfeited_amount >= 0),
    CONSTRAINT CK_CANCELLATION_xor_credit_forfeit CHECK (
        credit_issued = 0 OR forfeited_amount = 0
    ),
    CONSTRAINT CK_CANCELLATION_positive_outcome CHECK (
        credit_issued + forfeited_amount > 0
    )
);
GO

/*==============================================================================
  CREATE — dependency order group (9)
==============================================================================*/

CREATE TABLE dbo.CREDIT_ENTRY (
    credit_entry_id   INT IDENTITY(1,1) NOT NULL,
    credit_account_id INT               NOT NULL,
    cancellation_id   INT               NOT NULL,
    amount_issued     DECIMAL(10,2)     NOT NULL,
    issue_date        DATE              NOT NULL,
    expiry_date AS (DATEADD(YEAR, 1, issue_date)) PERSISTED,
    CONSTRAINT PK_CREDIT_ENTRY PRIMARY KEY (credit_entry_id),
    CONSTRAINT UQ_CREDIT_ENTRY_cancellation_id UNIQUE (cancellation_id),
    CONSTRAINT FK_CREDIT_ENTRY_CREDIT_ACCOUNT FOREIGN KEY (credit_account_id)
        REFERENCES dbo.CREDIT_ACCOUNT (credit_account_id),
    CONSTRAINT FK_CREDIT_ENTRY_CANCELLATION FOREIGN KEY (cancellation_id)
        REFERENCES dbo.CANCELLATION (cancellation_id),
    CONSTRAINT CK_CREDIT_ENTRY_amount_issued CHECK (amount_issued > 0)
);
GO

/*==============================================================================
  CREATE — dependency order group (10)
==============================================================================*/

CREATE TABLE dbo.CREDIT_USAGE (
    credit_entry_id INT           NOT NULL,
    payment_id      INT           NOT NULL,
    amount_applied  DECIMAL(10,2) NOT NULL,
    CONSTRAINT PK_CREDIT_USAGE PRIMARY KEY (credit_entry_id, payment_id),
    CONSTRAINT FK_CREDIT_USAGE_CREDIT_ENTRY FOREIGN KEY (credit_entry_id)
        REFERENCES dbo.CREDIT_ENTRY (credit_entry_id),
    CONSTRAINT FK_CREDIT_USAGE_PAYMENT FOREIGN KEY (payment_id)
        REFERENCES dbo.PAYMENT (payment_id),
    CONSTRAINT CK_CREDIT_USAGE_amount_applied CHECK (amount_applied > 0)
);
GO

PRINT N'02_tables.sql: all 28 tables created.';
GO
