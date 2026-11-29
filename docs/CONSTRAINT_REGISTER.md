# Constraint Register

Every user-named constraint in `02_tables.sql` / `03_indexes.sql`. Naming: `PK_`, `FK_`, `UQ_`, `CK_`, `DF_`.

## Primary keys

| Name | Table | Rule |
|------|-------|------|
| PK_\<TABLE\> | each of 28 tables | Surrogate or natural primary key as per DDL |

## Unique

| Name | Table | Why |
|------|-------|-----|
| UQ_COUNTRY_country_name | COUNTRY | No duplicate countries |
| UQ_TRAVEL_CLASS_class_name | TRAVEL_CLASS | Unique class labels |
| UQ_AGE_CATEGORY_category_name | AGE_CATEGORY | Unique labels |
| UQ_TRIP_TYPE_trip_type_name | TRIP_TYPE | Unique labels |
| UQ_PAYMENT_METHOD_method_name | PAYMENT_METHOD | Unique labels |
| UQ_MEAL_meal_name | MEAL | Unique meal names |
| UQ_AIRLINE_airline_code / _name | AIRLINE | Codes and names unique |
| UQ_AIRPORT_airport_name | AIRPORT | Unique airport names |
| UQ_CUSTOMER_email | CUSTOMER | Login/contact unique |
| UQ_PASSENGER_passport_number | PASSENGER | Travel document unique |
| UQ_FLIGHT_airline_flight_number | FLIGHT | Flight number unique per airline |
| UQ_SCHEDULED_FLIGHT_flight_departure | SCHEDULED_FLIGHT | One departure instance per flight timestamp |
| UQ_BOOKING_booking_ref | BOOKING | External booking reference |
| UQ_TICKET_booking_passenger_segment | TICKET | One ticket per pax per segment |
| UQ_CANCELLATION_ticket_id | CANCELLATION | Cancel at most once |
| UQ_CREDIT_ACCOUNT_customer_id | CREDIT_ACCOUNT | One account per customer |
| UQ_CREDIT_ENTRY_cancellation_id | CREDIT_ENTRY | One credit from a cancellation |
| UQ_TICKET_lap_adult_ticket_id (filtered index) | TICKET | Adult carries at most one lap infant |

## Foreign keys

All FKs use **NO ACTION** (no cascades). Named `FK_<table>_<reftable>[_role]` e.g. `FK_FLIGHT_AIRPORT_origin`, `FK_TICKET_TICKET_lap_adult`.

## Check constraints (selected)

| Name | Plain English |
|------|---------------|
| CK_AGE_CATEGORY_max_ge_min | max_age null or ≥ min_age |
| CK_MEAL_SERVICE_LEVEL_max_gt_min | open-ended or max > min duration |
| CK_MEAL_meal_category | Vegetarian / Non-Vegetarian only |
| CK_AIRLINE_* | fare % ranges; UM fee required if UM offered; baggage price ≥ 0 |
| CK_AIRLINE_CLASS_POLICY_* | free baggage / reschedule fee ≥ 0 |
| CK_AIRCRAFT_CLASS_CAPACITY_seat_capacity | capacity > 0 |
| CK_FLIGHT_origin_ne_destination | no closed-loop single airport flight |
| CK_SCHEDULED_FLIGHT_arrival_after_departure | arrival after departure |
| CK_SCHEDULED_FLIGHT_FARE_base_adult_fare | fare > 0 |
| CK_PASSENGER_dob_asof | DOB ≤ 2026-11-24 |
| CK_TICKET_segment_no | segment ≥ 1 |
| CK_TICKET_infant_seating | LAP/SEAT/null |
| CK_TICKET_infant_seating_iff_inf | seating required iff INF |
| CK_TICKET_lap_adult_iff_lap | adult link required iff LAP |
| CK_TICKET_um_fee_when_booked | no UM fee unless UM booked |
| CK_TICKET_baggage_charge_when_kg | no baggage charge unless kg > 0 |
| CK_TICKET_lap_adult_ne_self | cannot be own lap adult |
| CK_PAYMENT_* | amount > 0; purpose BOOKING/RESCHEDULE |
| CK_RESCHEDULE_LOG_* | fees ≥ 0; old ≠ new flight |
| CK_CANCELLATION_* | amounts ≥ 0; XOR credit/forfeit; sum > 0 |
| CK_CREDIT_ENTRY_amount_issued | amount > 0 |
| CK_CREDIT_USAGE_amount_applied | amount > 0 |

## Defaults

| Name | Column | Default |
|------|--------|---------|
| DF_MEAL_is_child_meal | MEAL.is_child_meal | 0 |
| DF_AIRLINE_offers_um_service / offers_wheelchair | AIRLINE | 0 |
| DF_CUSTOMER_registered_at | CUSTOMER.registered_at | SYSDATETIMEOFFSET() |
| DF_TICKET_* | wheelchair/um/baggage columns | 0 |
