# Data Dictionary

Currency: **SGD** (no currency column). Timestamps: `DATETIMEOFFSET(0)`. Money: `DECIMAL(10,2)` unless noted.

## Reference

### COUNTRY
| Column | Type | Null | Keys | Description |
|--------|------|------|------|-------------|
| country_id | INT IDENTITY | NN | PK | Surrogate |
| country_name | VARCHAR(60) | NN | UQ | Country name |

### TRAVEL_CLASS
| Column | Type | Null | Keys | Description |
|--------|------|------|------|-------------|
| class_code | CHAR(1) | NN | PK | F/B/E |
| class_name | VARCHAR(20) | NN | UQ | First/Business/Economy |

### AGE_CATEGORY
| Column | Type | Null | Keys | Description |
|--------|------|------|------|-------------|
| age_category_code | CHAR(3) | NN | PK | INF/CHD/ADT/SNR |
| category_name | VARCHAR(10) | NN | UQ | Label |
| min_age / max_age | TINYINT | NN / NULL | CK | Inclusive age band |

### TRIP_TYPE / RESERVATION_STATUS / PAYMENT_METHOD / MEAL_SERVICE_LEVEL
Code + name (and duration bounds for meal service levels). See `04_reference_data.sql`.

### MEAL
| Column | Type | Null | Keys | Description |
|--------|------|------|------|-------------|
| meal_id | INT IDENTITY | NN | PK | Surrogate |
| meal_name | VARCHAR(60) | NN | UQ | Display name |
| meal_category | VARCHAR(15) | NN | CK | Vegetarian / Non-Vegetarian |
| is_child_meal | BIT | NN | DF 0 | Child meal flag |

## Geography / airline / aircraft / flight

### CITY / AIRPORT
IATA city/airport codes; `CITY.country_id` → COUNTRY; `AIRPORT.city_code` → CITY.

### AIRLINE
Fictional carriers: caps, child/senior/infant lap %, UM/wheelchair flags, extra baggage price/kg. Table CK: UM fee required if UM offered.

### AIRLINE_CLASS_POLICY
PK (airline_id, class_code): free baggage kg, reschedule fee.

### AIRCRAFT / AIRCRAFT_CLASS_CAPACITY
Aircraft belongs to one airline; capacity per class (not all aircraft have all classes).

### FLIGHT / SCHEDULED_FLIGHT / SCHEDULED_FLIGHT_FARE / FLIGHT_MEAL
Route definition; timed instance on an aircraft; adult base fare per available class; meals offered on the flight (not schedule).

## People / reservation / money

### CUSTOMER / PASSENGER
Booker vs travelling person (passport unique). DOB ≤ 2026-11-24.

### BOOKING
`booking_ref`, customer, **one airline**, trip type, booking timestamp.

### TICKET
One passenger on one segment: current `scheduled_flight_id`, class, age snapshot, infant seating/lap link, status, original departure, fare/UM/baggage snapshots, meal, wheelchair, persisted `occupies_seat`.

### RESCHEDULE_LOG / PAYMENT / CANCELLATION
Reschedule audit; payments (BOOKING/RESCHEDULE); cancellation with credit XOR forfeit.

### CREDIT_ACCOUNT / CREDIT_ENTRY / CREDIT_USAGE
One account per credited customer; entry from cancellation (expiry = issue+1y persisted); usage applied to later CREDIT_ACCOUNT payments.

## Linked business rules

See DDL.md §6 (R1–R18) and `docs/DENORMALIZATION_NOTES.md` for snapshot columns.
