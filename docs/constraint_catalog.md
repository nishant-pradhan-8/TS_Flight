### CHECK Constraints

| Table | Constraint Name | Rule |
| --- | --- | --- |
| `AGE_CATEGORY` | `CK_AGE_CATEGORY_max_ge_min` | `([max_age] IS NULL OR [max_age]&gt;=[min_age])` |
| `AIRCRAFT_CLASS_CAPACITY` | `CK_AIRCRAFT_CLASS_CAPACITY_seat_capacity` | `([seat_capacity]&gt;(0))` |
| `AIRLINE` | `CK_AIRLINE_child_fare_pct` | `([child_fare_pct]&gt;=(0) AND [child_fare_pct]&lt;=(100))` |
| `AIRLINE` | `CK_AIRLINE_extra_baggage_price` | `([extra_baggage_price_per_kg]&gt;=(0))` |
| `AIRLINE` | `CK_AIRLINE_infant_lap_fare_pct` | `([infant_lap_fare_pct]&gt;=(10) AND [infant_lap_fare_pct]&lt;=(15))` |
| `AIRLINE` | `CK_AIRLINE_max_pax_positive` | `([max_pax_per_booking] IS NULL OR [max_pax_per_booking]&gt;(0))` |
| `AIRLINE` | `CK_AIRLINE_senior_fare_pct` | `([senior_fare_pct]&gt;=(0) AND [senior_fare_pct]&lt;=(100))` |
| `AIRLINE` | `CK_AIRLINE_um_fee_nonneg` | `([um_fee] IS NULL OR [um_fee]&gt;=(0))` |
| `AIRLINE` | `CK_AIRLINE_um_fee_required` | `([offers_um_service]=(0) OR [um_fee] IS NOT NULL)` |
| `AIRLINE_CLASS_POLICY` | `CK_AIRLINE_CLASS_POLICY_free_baggage` | `([free_baggage_kg]&gt;=(0))` |
| `AIRLINE_CLASS_POLICY` | `CK_AIRLINE_CLASS_POLICY_reschedule_fee` | `([reschedule_fee]&gt;=(0))` |
| `CANCELLATION` | `CK_CANCELLATION_credit_issued` | `([credit_issued]&gt;=(0))` |
| `CANCELLATION` | `CK_CANCELLATION_forfeited_amount` | `([forfeited_amount]&gt;=(0))` |
| `CANCELLATION` | `CK_CANCELLATION_positive_outcome` | `(([credit_issued]+[forfeited_amount])&gt;(0))` |
| `CANCELLATION` | `CK_CANCELLATION_xor_credit_forfeit` | `([credit_issued]=(0) OR [forfeited_amount]=(0))` |
| `CREDIT_ENTRY` | `CK_CREDIT_ENTRY_amount_issued` | `([amount_issued]&gt;(0))` |
| `CREDIT_USAGE` | `CK_CREDIT_USAGE_amount_applied` | `([amount_applied]&gt;(0))` |
| `FLIGHT` | `CK_FLIGHT_origin_ne_destination` | `([origin_airport_code]&lt;&gt;[destination_airport_code])` |
| `MEAL` | `CK_MEAL_meal_category` | `([meal_category]='Non-Vegetarian' OR [meal_category]='Vegetarian')` |
| `MEAL_SERVICE_LEVEL` | `CK_MEAL_SERVICE_LEVEL_max_gt_min` | `([max_duration_min] IS NULL OR [max_duration_min]&gt;[min_duration_min])` |
| `PASSENGER` | `CK_PASSENGER_dob_asof` | `([date_of_birth]&lt;='2026-11-24')` |
| `PASSENGER` | `CK_PASSENGER_passport_format` | `(len([passport_number])&gt;=(9) AND len([passport_number])&lt;=(13) AND NOT ([passport_number]) collate Latin1_General_BIN like '%[^A-Z0-9-]%')` |
| `PAYMENT` | `CK_PAYMENT_amount` | `([amount]&gt;(0))` |
| `PAYMENT` | `CK_PAYMENT_payment_purpose` | `([payment_purpose]='RESCHEDULE' OR [payment_purpose]='BOOKING')` |
| `RESCHEDULE_LOG` | `CK_RESCHEDULE_LOG_fare_difference` | `([fare_difference_charged]&gt;=(0))` |
| `RESCHEDULE_LOG` | `CK_RESCHEDULE_LOG_old_ne_new` | `([old_scheduled_flight_id]&lt;&gt;[new_scheduled_flight_id])` |
| `RESCHEDULE_LOG` | `CK_RESCHEDULE_LOG_reschedule_fee` | `([reschedule_fee]&gt;=(0))` |
| `SCHEDULED_FLIGHT` | `CK_SCHEDULED_FLIGHT_arrival_after_departure` | `([arrival_dt]&gt;[departure_dt])` |
| `SCHEDULED_FLIGHT` | `CK_SCHEDULED_FLIGHT_block_time` | `(datediff(minute,[departure_dt],[arrival_dt])&gt;=(30) AND datediff(minute,[departure_dt],[arrival_dt])&lt;=(1200))` |
| `SCHEDULED_FLIGHT_FARE` | `CK_SCHEDULED_FLIGHT_FARE_base_adult_fare` | `([base_adult_fare]&gt;(0))` |
| `TICKET` | `CK_TICKET_baggage_charge_when_kg` | `([extra_baggage_kg]&gt;(0) OR [extra_baggage_charge]=(0))` |
| `TICKET` | `CK_TICKET_extra_baggage_charge` | `([extra_baggage_charge]&gt;=(0))` |
| `TICKET` | `CK_TICKET_extra_baggage_kg` | `([extra_baggage_kg]&gt;=(0))` |
| `TICKET` | `CK_TICKET_fare_paid` | `([fare_paid]&gt;=(0))` |
| `TICKET` | `CK_TICKET_infant_seating` | `([infant_seating] IS NULL OR ([infant_seating]='SEAT' OR [infant_seating]='LAP'))` |
| `TICKET` | `CK_TICKET_infant_seating_iff_inf` | `([age_category_code]='INF' AND [infant_seating] IS NOT NULL OR [age_category_code]&lt;&gt;'INF' AND [infant_seating] IS NULL)` |
| `TICKET` | `CK_TICKET_lap_adult_iff_lap` | `([infant_seating]='LAP' AND [lap_adult_ticket_id] IS NOT NULL OR isnull([infant_seating],'')&lt;&gt;'LAP' AND [lap_adult_ticket_id] IS NULL)` |
| `TICKET` | `CK_TICKET_lap_adult_ne_self` | `([lap_adult_ticket_id] IS NULL OR [lap_adult_ticket_id]&lt;&gt;[ticket_id])` |
| `TICKET` | `CK_TICKET_segment_no` | `([segment_no]&gt;=(1))` |
| `TICKET` | `CK_TICKET_um_fee_charged` | `([um_fee_charged]&gt;=(0))` |
| `TICKET` | `CK_TICKET_um_fee_when_booked` | `([um_service_booked]=(1) OR [um_fee_charged]=(0))` |

---

### DEFAULT Constraints

| Table | Constraint Name | Default Expression |
| --- | --- | --- |
| `AIRLINE` | `DF_AIRLINE_offers_um_service` | `((0))` |
| `AIRLINE` | `DF_AIRLINE_offers_wheelchair` | `((0))` |
| `CUSTOMER` | `DF_CUSTOMER_registered_at` | `(sysdatetimeoffset())` |
| `MEAL` | `DF_MEAL_is_child_meal` | `((0))` |
| `TICKET` | `DF_TICKET_extra_baggage_charge` | `((0))` |
| `TICKET` | `DF_TICKET_extra_baggage_kg` | `((0))` |
| `TICKET` | `DF_TICKET_um_fee_charged` | `((0))` |
| `TICKET` | `DF_TICKET_um_service_booked` | `((0))` |
| `TICKET` | `DF_TICKET_wheelchair_requested` | `((0))` |

---

### FOREIGN KEY Constraints

| Table | Constraint Name | Reference |
| --- | --- | --- |
| `AIRCRAFT` | `FK_AIRCRAFT_AIRLINE` | References `AIRLINE` |
| `AIRCRAFT_CLASS_CAPACITY` | `FK_AIRCRAFT_CLASS_CAPACITY_AIRCRAFT` | References `AIRCRAFT` |
| `AIRCRAFT_CLASS_CAPACITY` | `FK_AIRCRAFT_CLASS_CAPACITY_TRAVEL_CLASS` | References `TRAVEL_CLASS` |
| `AIRLINE_CLASS_POLICY` | `FK_AIRLINE_CLASS_POLICY_AIRLINE` | References `AIRLINE` |
| `AIRLINE_CLASS_POLICY` | `FK_AIRLINE_CLASS_POLICY_TRAVEL_CLASS` | References `TRAVEL_CLASS` |
| `AIRPORT` | `FK_AIRPORT_CITY` | References `CITY` |
| `BOOKING` | `FK_BOOKING_AIRLINE` | References `AIRLINE` |
| `BOOKING` | `FK_BOOKING_CUSTOMER` | References `CUSTOMER` |
| `BOOKING` | `FK_BOOKING_TRIP_TYPE` | References `TRIP_TYPE` |
| `CANCELLATION` | `FK_CANCELLATION_TICKET` | References `TICKET` |
| `CITY` | `FK_CITY_COUNTRY` | References `COUNTRY` |
| `CREDIT_ACCOUNT` | `FK_CREDIT_ACCOUNT_CUSTOMER` | References `CUSTOMER` |
| `CREDIT_ENTRY` | `FK_CREDIT_ENTRY_CANCELLATION` | References `CANCELLATION` |
| `CREDIT_ENTRY` | `FK_CREDIT_ENTRY_CREDIT_ACCOUNT` | References `CREDIT_ACCOUNT` |
| `CREDIT_USAGE` | `FK_CREDIT_USAGE_CREDIT_ENTRY` | References `CREDIT_ENTRY` |
| `CREDIT_USAGE` | `FK_CREDIT_USAGE_PAYMENT` | References `PAYMENT` |
| `FLIGHT` | `FK_FLIGHT_AIRLINE` | References `AIRLINE` |
| `FLIGHT` | `FK_FLIGHT_AIRPORT_destination` | References `AIRPORT` |
| `FLIGHT` | `FK_FLIGHT_AIRPORT_origin` | References `AIRPORT` |
| `FLIGHT_MEAL` | `FK_FLIGHT_MEAL_FLIGHT` | References `FLIGHT` |
| `FLIGHT_MEAL` | `FK_FLIGHT_MEAL_MEAL` | References `MEAL` |
| `PAYMENT` | `FK_PAYMENT_BOOKING` | References `BOOKING` |
| `PAYMENT` | `FK_PAYMENT_PAYMENT_METHOD` | References `PAYMENT_METHOD` |
| `RESCHEDULE_LOG` | `FK_RESCHEDULE_LOG_SCHEDULED_FLIGHT_new` | References `SCHEDULED_FLIGHT` |
| `RESCHEDULE_LOG` | `FK_RESCHEDULE_LOG_SCHEDULED_FLIGHT_old` | References `SCHEDULED_FLIGHT` |
| `RESCHEDULE_LOG` | `FK_RESCHEDULE_LOG_TICKET` | References `TICKET` |
| `SCHEDULED_FLIGHT` | `FK_SCHEDULED_FLIGHT_AIRCRAFT` | References `AIRCRAFT` |
| `SCHEDULED_FLIGHT` | `FK_SCHEDULED_FLIGHT_FLIGHT` | References `FLIGHT` |
| `SCHEDULED_FLIGHT_FARE` | `FK_SCHEDULED_FLIGHT_FARE_SCHEDULED_FLIGHT` | References `SCHEDULED_FLIGHT` |
| `SCHEDULED_FLIGHT_FARE` | `FK_SCHEDULED_FLIGHT_FARE_TRAVEL_CLASS` | References `TRAVEL_CLASS` |
| `TICKET` | `FK_TICKET_AGE_CATEGORY` | References `AGE_CATEGORY` |
| `TICKET` | `FK_TICKET_BOOKING` | References `BOOKING` |
| `TICKET` | `FK_TICKET_MEAL` | References `MEAL` |
| `TICKET` | `FK_TICKET_PASSENGER` | References `PASSENGER` |
| `TICKET` | `FK_TICKET_RESERVATION_STATUS` | References `RESERVATION_STATUS` |
| `TICKET` | `FK_TICKET_SCHEDULED_FLIGHT` | References `SCHEDULED_FLIGHT` |
| `TICKET` | `FK_TICKET_TICKET_lap_adult` | References `TICKET` |
| `TICKET` | `FK_TICKET_TRAVEL_CLASS` | References `TRAVEL_CLASS` |

---

### PRIMARY KEY Constraints

| Table | Constraint Name |
| --- | --- |
| `AGE_CATEGORY` | `PK_AGE_CATEGORY` |
| `AIRCRAFT` | `PK_AIRCRAFT` |
| `AIRCRAFT_CLASS_CAPACITY` | `PK_AIRCRAFT_CLASS_CAPACITY` |
| `AIRLINE` | `PK_AIRLINE` |
| `AIRLINE_CLASS_POLICY` | `PK_AIRLINE_CLASS_POLICY` |
| `AIRPORT` | `PK_AIRPORT` |
| `BOOKING` | `PK_BOOKING` |
| `CANCELLATION` | `PK_CANCELLATION` |
| `CITY` | `PK_CITY` |
| `COUNTRY` | `PK_COUNTRY` |
| `CREDIT_ACCOUNT` | `PK_CREDIT_ACCOUNT` |
| `CREDIT_ENTRY` | `PK_CREDIT_ENTRY` |
| `CREDIT_USAGE` | `PK_CREDIT_USAGE` |
| `CUSTOMER` | `PK_CUSTOMER` |
| `FLIGHT` | `PK_FLIGHT` |
| `FLIGHT_MEAL` | `PK_FLIGHT_MEAL` |
| `MEAL` | `PK_MEAL` |
| `MEAL_SERVICE_LEVEL` | `PK_MEAL_SERVICE_LEVEL` |
| `PASSENGER` | `PK_PASSENGER` |
| `PAYMENT` | `PK_PAYMENT` |
| `PAYMENT_METHOD` | `PK_PAYMENT_METHOD` |
| `RESCHEDULE_LOG` | `PK_RESCHEDULE_LOG` |
| `RESERVATION_STATUS` | `PK_RESERVATION_STATUS` |
| `SCHEDULED_FLIGHT` | `PK_SCHEDULED_FLIGHT` |
| `SCHEDULED_FLIGHT_FARE` | `PK_SCHEDULED_FLIGHT_FARE` |
| `TICKET` | `PK_TICKET` |
| `TRAVEL_CLASS` | `PK_TRAVEL_CLASS` |
| `TRIP_TYPE` | `PK_TRIP_TYPE` |
| `TT_TicketLineType_6CD828CA` | `PK__TT_Ticke__3BF3CE36EE9A9B8F` |

---

### UNIQUE Constraints

| Table | Constraint Name |
| --- | --- |
| `AGE_CATEGORY` | `UQ_AGE_CATEGORY_category_name` |
| `AIRLINE` | `UQ_AIRLINE_airline_code` |
| `AIRLINE` | `UQ_AIRLINE_airline_name` |
| `AIRPORT` | `UQ_AIRPORT_airport_name` |
| `BOOKING` | `UQ_BOOKING_booking_ref` |
| `CANCELLATION` | `UQ_CANCELLATION_ticket_id` |
| `COUNTRY` | `UQ_COUNTRY_country_name` |
| `CREDIT_ACCOUNT` | `UQ_CREDIT_ACCOUNT_customer_id` |
| `CREDIT_ENTRY` | `UQ_CREDIT_ENTRY_cancellation_id` |
| `CUSTOMER` | `UQ_CUSTOMER_email` |
| `FLIGHT` | `UQ_FLIGHT_airline_flight_number` |
| `MEAL` | `UQ_MEAL_meal_name` |
| `PASSENGER` | `UQ_PASSENGER_passport_number` |
| `PAYMENT_METHOD` | `UQ_PAYMENT_METHOD_method_name` |
| `SCHEDULED_FLIGHT` | `UQ_SCHEDULED_FLIGHT_flight_departure` |
| `TICKET` | `UQ_TICKET_booking_passenger_segment` |
| `TRAVEL_CLASS` | `UQ_TRAVEL_CLASS_class_name` |
| `TRIP_TYPE` | `UQ_TRIP_TYPE_trip_type_name` |

---

### Filtered Unique Indexes

| Table | Index Name | Filter |
| --- | --- | --- |
| `TICKET` | `UQ_TICKET_lap_adult_ticket_id` | `([lap_adult_ticket_id] IS NOT NULL)` |
| `TICKET` | `UQ_TICKET_passenger_flight_active` | `([status_code]<>CONVERT([varchar](12),'CANCELLED'))` |