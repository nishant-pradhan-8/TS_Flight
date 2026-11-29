/*
================================================================================
  TSI_DB — 04_reference_data.sql
  Fully populate lookup / reference tables. Deterministic; re-runnable
  (clears dependent meal links then meals, then reloads lookups).
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

/* Clear dependent data that references MEAL before reloading meals */
DELETE FROM dbo.CREDIT_USAGE;
DELETE FROM dbo.CREDIT_ENTRY;
DELETE FROM dbo.CANCELLATION;
DELETE FROM dbo.RESCHEDULE_LOG;
DELETE FROM dbo.PAYMENT;
DELETE FROM dbo.TICKET;
DELETE FROM dbo.BOOKING;
DELETE FROM dbo.SCHEDULED_FLIGHT_FARE;
DELETE FROM dbo.FLIGHT_MEAL;
DELETE FROM dbo.SCHEDULED_FLIGHT;
DELETE FROM dbo.FLIGHT;
DELETE FROM dbo.AIRCRAFT_CLASS_CAPACITY;
DELETE FROM dbo.AIRPORT;
DELETE FROM dbo.CREDIT_ACCOUNT;
DELETE FROM dbo.AIRCRAFT;
DELETE FROM dbo.AIRLINE_CLASS_POLICY;
DELETE FROM dbo.CITY;
DELETE FROM dbo.PASSENGER;
DELETE FROM dbo.CUSTOMER;
DELETE FROM dbo.AIRLINE;
DELETE FROM dbo.MEAL;
DELETE FROM dbo.MEAL_SERVICE_LEVEL;
DELETE FROM dbo.PAYMENT_METHOD;
DELETE FROM dbo.RESERVATION_STATUS;
DELETE FROM dbo.TRIP_TYPE;
DELETE FROM dbo.AGE_CATEGORY;
DELETE FROM dbo.TRAVEL_CLASS;
DELETE FROM dbo.COUNTRY;
GO

/* TRAVEL_CLASS */
INSERT INTO dbo.TRAVEL_CLASS (class_code, class_name) VALUES
    ('F', 'First'),
    ('B', 'Business'),
    ('E', 'Economy');
GO

/* AGE_CATEGORY */
INSERT INTO dbo.AGE_CATEGORY (age_category_code, category_name, min_age, max_age) VALUES
    ('INF', 'Infant', 0, 1),
    ('CHD', 'Child',  2, 12),
    ('ADT', 'Adult', 13, 64),
    ('SNR', 'Senior', 65, NULL);
GO

/* TRIP_TYPE */
INSERT INTO dbo.TRIP_TYPE (trip_type_code, trip_type_name) VALUES
    ('OW', 'One-way'),
    ('RT', 'Round-trip'),
    ('MC', 'Multi-city');
GO

/* RESERVATION_STATUS */
INSERT INTO dbo.RESERVATION_STATUS (status_code, status_description) VALUES
    ('CONFIRMED',   'Reservation is active and seats are held for travel.'),
    ('CANCELLED',   'Reservation was cancelled; value may convert to credit or be forfeited.'),
    ('RESCHEDULED', 'Passenger moved to a different scheduled flight on the same route.');
GO

/* PAYMENT_METHOD */
INSERT INTO dbo.PAYMENT_METHOD (payment_method_code, method_name) VALUES
    ('CARD',           'Card payment'),
    ('CASH',           'Cash payment'),
    ('CREDIT_ACCOUNT', 'Customer credit account');
GO

/* MEAL_SERVICE_LEVEL — logical lookup by duration band (no FK to flights) */
INSERT INTO dbo.MEAL_SERVICE_LEVEL (service_level_code, level_name, min_duration_min, max_duration_min) VALUES
    ('REFRESHMENT', 'Refreshment only', 0,   120),
    ('SINGLE_MEAL', 'Single meal',      120, 300),
    ('MULTI_MEAL',  'Multiple meals',   300, NULL);
GO

/*
  MEAL — at least 12 meals; >=5 Vegetarian, >=5 Non-Vegetarian;
  >=2 child meals; >=2 meals never requested by any ticket (and ideally
  not offered on flights beyond the minimum) so unused-meal queries return rows.
  Unused intentionally: meal_id will be 'Unused Veg Sampler' and 'Unused Seafood Sampler'
  after identity assignment — identified by name in later scripts.
*/
INSERT INTO dbo.MEAL (meal_name, meal_category, is_child_meal) VALUES
    ('Garden Vegetable Pasta',       'Vegetarian',     0),
    ('Tofu Stir Fry',                'Vegetarian',     0),
    ('Paneer Curry with Rice',       'Vegetarian',     0),
    ('Mushroom Risotto',             'Vegetarian',     0),
    ('Spinach and Cheese Wrap',      'Vegetarian',     0),
    ('Grilled Chicken Breast',       'Non-Vegetarian', 0),
    ('Beef Short Rib',               'Non-Vegetarian', 0),
    ('Seared Salmon Fillet',         'Non-Vegetarian', 0),
    ('Lamb Rogan Josh',              'Non-Vegetarian', 0),
    ('Prawn Noodle Bowl',            'Non-Vegetarian', 0),
    ('Kids Mac and Cheese',          'Vegetarian',     1),
    ('Kids Chicken Nuggets',         'Non-Vegetarian', 1),
    /* Never requested by tickets; minimally / not offered on flights */
    ('Unused Veg Sampler',           'Vegetarian',     0),
    ('Unused Seafood Sampler',       'Non-Vegetarian', 0);
GO

PRINT N'04_reference_data.sql: reference data loaded.';
GO
