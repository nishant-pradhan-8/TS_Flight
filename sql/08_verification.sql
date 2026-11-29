/*
================================================================================
  TSI_DB — 08_verification.sql
  Read-only checks (plus rolled-back negative DDL tests). Each check prints PASS/FAIL.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

PRINT N'=== (a) ROW COUNTS (28 tables) ===';
SELECT 'COUNTRY' AS table_name, COUNT(*) AS row_cnt FROM dbo.COUNTRY
UNION ALL SELECT 'TRAVEL_CLASS', COUNT(*) FROM dbo.TRAVEL_CLASS
UNION ALL SELECT 'AGE_CATEGORY', COUNT(*) FROM dbo.AGE_CATEGORY
UNION ALL SELECT 'TRIP_TYPE', COUNT(*) FROM dbo.TRIP_TYPE
UNION ALL SELECT 'RESERVATION_STATUS', COUNT(*) FROM dbo.RESERVATION_STATUS
UNION ALL SELECT 'PAYMENT_METHOD', COUNT(*) FROM dbo.PAYMENT_METHOD
UNION ALL SELECT 'MEAL_SERVICE_LEVEL', COUNT(*) FROM dbo.MEAL_SERVICE_LEVEL
UNION ALL SELECT 'MEAL', COUNT(*) FROM dbo.MEAL
UNION ALL SELECT 'CITY', COUNT(*) FROM dbo.CITY
UNION ALL SELECT 'AIRPORT', COUNT(*) FROM dbo.AIRPORT
UNION ALL SELECT 'AIRLINE', COUNT(*) FROM dbo.AIRLINE
UNION ALL SELECT 'AIRLINE_CLASS_POLICY', COUNT(*) FROM dbo.AIRLINE_CLASS_POLICY
UNION ALL SELECT 'AIRCRAFT', COUNT(*) FROM dbo.AIRCRAFT
UNION ALL SELECT 'AIRCRAFT_CLASS_CAPACITY', COUNT(*) FROM dbo.AIRCRAFT_CLASS_CAPACITY
UNION ALL SELECT 'FLIGHT', COUNT(*) FROM dbo.FLIGHT
UNION ALL SELECT 'SCHEDULED_FLIGHT', COUNT(*) FROM dbo.SCHEDULED_FLIGHT
UNION ALL SELECT 'SCHEDULED_FLIGHT_FARE', COUNT(*) FROM dbo.SCHEDULED_FLIGHT_FARE
UNION ALL SELECT 'FLIGHT_MEAL', COUNT(*) FROM dbo.FLIGHT_MEAL
UNION ALL SELECT 'CUSTOMER', COUNT(*) FROM dbo.CUSTOMER
UNION ALL SELECT 'PASSENGER', COUNT(*) FROM dbo.PASSENGER
UNION ALL SELECT 'BOOKING', COUNT(*) FROM dbo.BOOKING
UNION ALL SELECT 'TICKET', COUNT(*) FROM dbo.TICKET
UNION ALL SELECT 'PAYMENT', COUNT(*) FROM dbo.PAYMENT
UNION ALL SELECT 'RESCHEDULE_LOG', COUNT(*) FROM dbo.RESCHEDULE_LOG
UNION ALL SELECT 'CANCELLATION', COUNT(*) FROM dbo.CANCELLATION
UNION ALL SELECT 'CREDIT_ACCOUNT', COUNT(*) FROM dbo.CREDIT_ACCOUNT
UNION ALL SELECT 'CREDIT_ENTRY', COUNT(*) FROM dbo.CREDIT_ENTRY
UNION ALL SELECT 'CREDIT_USAGE', COUNT(*) FROM dbo.CREDIT_USAGE
ORDER BY table_name;
GO

PRINT N'=== (b) ORPHAN CHECKS ===';
/* Expected: 0 orphan bookings without tickets */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result,
       'R_orphan_booking_no_ticket' AS check_name,
       CONCAT('expected = 0, actual = ', COUNT(*)) AS detail
FROM dbo.BOOKING b WHERE NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.booking_id = b.booking_id);

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END,
       'R_orphan_booking_no_payment',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.BOOKING b WHERE NOT EXISTS (SELECT 1 FROM dbo.PAYMENT p WHERE p.booking_id = b.booking_id);

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END,
       'R_orphan_ticket_no_booking',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t WHERE NOT EXISTS (SELECT 1 FROM dbo.BOOKING b WHERE b.booking_id = t.booking_id);
GO

PRINT N'=== (c) BUSINESS RULES R1–R18 ===';

/* R1 airline match */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R1_booking_airline_matches_flight',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
WHERE b.airline_id <> f.airline_id
   OR EXISTS (
        SELECT 1 FROM dbo.AIRCRAFT ac
        WHERE ac.aircraft_code = sf.aircraft_code AND ac.airline_id <> f.airline_id
      );

/* R2 pax cap + has ticket/payment already in (b) */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R2_over_max_pax',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM (
    SELECT b.booking_id, al.max_pax_per_booking, COUNT(DISTINCT t.passenger_id) AS pax
    FROM dbo.BOOKING b
    INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
    INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
    WHERE al.max_pax_per_booking IS NOT NULL
    GROUP BY b.booking_id, al.max_pax_per_booking
    HAVING COUNT(DISTINCT t.passenger_id) > al.max_pax_per_booking
) x;

/* R3 trip type segment counts (OW=1; RT=2; MC>=2) — passenger coverage simplified */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R3_OW_not_one_segment',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.BOOKING b
WHERE b.trip_type_code = 'OW'
  AND (SELECT COUNT(DISTINCT segment_no) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id) <> 1;

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R3_RT_not_two_segments',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.BOOKING b
WHERE b.trip_type_code = 'RT'
  AND (SELECT COUNT(DISTINCT segment_no) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id) <> 2;

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R3_MC_lt_two_segments',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.BOOKING b
WHERE b.trip_type_code = 'MC'
  AND (SELECT COUNT(DISTINCT segment_no) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id) < 2;

/* R4 age category snapshot */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R4_wrong_age_category',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
INNER JOIN dbo.AGE_CATEGORY ac ON ac.age_category_code = t.age_category_code
WHERE NOT (a.age >= ac.min_age AND (ac.max_age IS NULL OR a.age <= ac.max_age));

/* R5 fare_paid vs base * pct (tolerance 0.01) — original flight fare */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R5_wrong_fare_paid',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.departure_dt = t.original_departure_dt
INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id AND f.airline_id = b.airline_id
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = sf.scheduled_flight_id AND fare.class_code = t.class_code
CROSS APPLY (
    SELECT ROUND(
        fare.base_adult_fare * CASE
            WHEN t.age_category_code = 'ADT' THEN 1.0
            WHEN t.age_category_code = 'CHD' THEN al.child_fare_pct/100.0
            WHEN t.age_category_code = 'SNR' THEN al.senior_fare_pct/100.0
            WHEN t.age_category_code = 'INF' AND t.infant_seating = 'LAP' THEN al.infant_lap_fare_pct/100.0
            WHEN t.age_category_code = 'INF' AND t.infant_seating = 'SEAT' THEN al.child_fare_pct/100.0
            ELSE 1.0 END
    , 2) AS expected_fare
) e
WHERE ABS(t.fare_paid - e.expected_fare) > 0.01
  AND t.ticket_id IN (SELECT TOP 5000 ticket_id FROM dbo.TICKET); /* sample if volume huge — full check below */

/* Full R5 without sample join ambiguity: use original SF via RESCHEDULE or current if never rescheduled */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R5_wrong_fare_paid_v2',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
CROSS APPLY (
    SELECT TOP 1 sf.scheduled_flight_id
    FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    WHERE sf.departure_dt = t.original_departure_dt
      AND f.airline_id = b.airline_id
    ORDER BY sf.scheduled_flight_id
) orig
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare ON fare.scheduled_flight_id = orig.scheduled_flight_id AND fare.class_code = t.class_code
WHERE ABS(t.fare_paid - ROUND(
        fare.base_adult_fare * CASE
            WHEN t.age_category_code = 'ADT' THEN 1.0
            WHEN t.age_category_code = 'CHD' THEN al.child_fare_pct/100.0
            WHEN t.age_category_code = 'SNR' THEN al.senior_fare_pct/100.0
            WHEN t.age_category_code = 'INF' AND t.infant_seating = 'LAP' THEN al.infant_lap_fare_pct/100.0
            WHEN t.age_category_code = 'INF' AND t.infant_seating = 'SEAT' THEN al.child_fare_pct/100.0
            ELSE 1.0 END
    , 2)) > 0.01;

/*
  R5 on rescheduled tickets only — authoritative original SF from first RESCHEDULE_LOG
  row (old_scheduled_flight_id), not a departure_dt + airline lookup that can collide
  when two flights share a timestamp (I05).
*/
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R5_wrong_fare_paid_rescheduled',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
CROSS APPLY (
    SELECT TOP 1 r.old_scheduled_flight_id
    FROM dbo.RESCHEDULE_LOG r
    WHERE r.ticket_id = t.ticket_id
    ORDER BY r.reschedule_id
) orig
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE fare
    ON fare.scheduled_flight_id = orig.old_scheduled_flight_id
   AND fare.class_code = t.class_code
WHERE ABS(t.fare_paid - ROUND(
        fare.base_adult_fare * CASE
            WHEN t.age_category_code = 'ADT' THEN 1.0
            WHEN t.age_category_code = 'CHD' THEN al.child_fare_pct/100.0
            WHEN t.age_category_code = 'SNR' THEN al.senior_fare_pct/100.0
            WHEN t.age_category_code = 'INF' AND t.infant_seating = 'LAP' THEN al.infant_lap_fare_pct/100.0
            WHEN t.age_category_code = 'INF' AND t.infant_seating = 'SEAT' THEN al.child_fare_pct/100.0
            ELSE 1.0 END
    , 2)) > 0.01;

/* I05 evidence: rescheduled tickets whose original_departure_dt+airline matches >1 SF */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R5_reschedule_orig_sf_ambiguous',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE EXISTS (SELECT 1 FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id = t.ticket_id)
  AND (
        SELECT COUNT(*)
        FROM dbo.SCHEDULED_FLIGHT sf
        INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
        WHERE sf.departure_dt = t.original_departure_dt
          AND f.airline_id = b.airline_id
      ) > 1;

/* R6 lap infants */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R6_lap_infant_bad_link',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET inf
LEFT JOIN dbo.TICKET adt ON adt.ticket_id = inf.lap_adult_ticket_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = adt.passenger_id
WHERE inf.infant_seating = 'LAP'
  AND (
       adt.ticket_id IS NULL
    OR adt.booking_id <> inf.booking_id
    OR adt.segment_no <> inf.segment_no
    OR DATEDIFF(YEAR, p.date_of_birth, CAST(inf.original_departure_dt AS DATE)) < 18
  );

/* R7 capacity */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R7_over_capacity',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM (
    SELECT t.scheduled_flight_id, t.class_code, COUNT(*) AS seats_used, acc.seat_capacity
    FROM dbo.TICKET t
    INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc
        ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = t.class_code
    WHERE t.occupies_seat = 1 AND t.status_code IN ('CONFIRMED','RESCHEDULED')
    GROUP BY t.scheduled_flight_id, t.class_code, acc.seat_capacity
    HAVING COUNT(*) > acc.seat_capacity
) x;

SELECT CASE WHEN COUNT(*) >= 1 THEN 'PASS' ELSE 'FAIL' END,
       'R7_has_sold_out',
       CONCAT('expected >= 1, actual = ', COUNT(*))
FROM (
    SELECT t.scheduled_flight_id, t.class_code, COUNT(*) AS seats_used, acc.seat_capacity
    FROM dbo.TICKET t
    INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY acc
        ON acc.aircraft_code = sf.aircraft_code AND acc.class_code = t.class_code
    WHERE t.occupies_seat = 1 AND t.status_code IN ('CONFIRMED','RESCHEDULED')
    GROUP BY t.scheduled_flight_id, t.class_code, acc.seat_capacity
    HAVING COUNT(*) = acc.seat_capacity
) x;

/* R8 UM */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R8_um_without_offer',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
WHERE t.um_service_booked = 1 AND al.offers_um_service = 0;

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R8_child_alone_no_um',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE a.age BETWEEN 7 AND 12
  AND t.um_service_booked = 0
  AND NOT EXISTS (
      SELECT 1 FROM dbo.TICKET t2
      INNER JOIN dbo.PASSENGER p2 ON p2.passenger_id = t2.passenger_id
      WHERE t2.booking_id = t.booking_id
        AND DATEDIFF(YEAR, p2.date_of_birth, CAST(t.original_departure_dt AS DATE)) >= 18
  );

/* R9 wheelchair */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R9_wheelchair_not_offered',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
WHERE t.wheelchair_requested = 1 AND al.offers_wheelchair = 0;

/* R10 meals */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R10_meal_not_on_flight',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE t.meal_id IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM dbo.FLIGHT_MEAL fm
      WHERE fm.flight_id = sf.flight_id AND fm.meal_id = t.meal_id
  );

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R10_child_meal_wrong_age',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.MEAL m ON m.meal_id = t.meal_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE m.is_child_meal = 1 AND (a.age < 2 OR a.age > 11);

/* R11 baggage charge */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R11_baggage_charge_mismatch',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE al ON al.airline_id = b.airline_id
WHERE ABS(t.extra_baggage_charge - ROUND(t.extra_baggage_kg * al.extra_baggage_price_per_kg, 2)) > 0.01;

/* R12 payment booking totals = ticket totals at booking (fare+um+baggage); reschedule payments excluded */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R12_payment_ne_ticket_total',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM (
    SELECT b.booking_id,
           SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge) AS ticket_total,
           (SELECT ISNULL(SUM(p.amount),0) FROM dbo.PAYMENT p
            WHERE p.booking_id = b.booking_id AND p.payment_purpose = 'BOOKING') AS pay_total
    FROM dbo.BOOKING b
    INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
    GROUP BY b.booking_id
    HAVING ABS(SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge)
             - (SELECT ISNULL(SUM(p.amount),0) FROM dbo.PAYMENT p
                WHERE p.booking_id = b.booking_id AND p.payment_purpose = 'BOOKING')) > 0.05
) x;

/* R13 booking before departure */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R13_booking_after_departure',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.BOOKING b
WHERE b.booking_datetime >= (
    SELECT MIN(t.original_departure_dt) FROM dbo.TICKET t WHERE t.booking_id = b.booking_id
);

/* R14 status consistency */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R14_cancelled_without_row',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
WHERE t.status_code = 'CANCELLED'
  AND NOT EXISTS (SELECT 1 FROM dbo.CANCELLATION c WHERE c.ticket_id = t.ticket_id);

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R14_rescheduled_without_log',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
WHERE t.status_code = 'RESCHEDULED'
  AND NOT EXISTS (SELECT 1 FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id = t.ticket_id);

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R14_confirmed_with_cancel_or_log',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
WHERE t.status_code = 'CONFIRMED'
  AND (
      EXISTS (SELECT 1 FROM dbo.CANCELLATION c WHERE c.ticket_id = t.ticket_id)
   OR EXISTS (SELECT 1 FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id = t.ticket_id)
  );

/* R15 cancellation 24h rule (simplified total_val without reschedule fees on bulk) */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R15_24h_credit_forfeit',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.CANCELLATION c
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
CROSS APPLY (
    SELECT t.fare_paid + t.um_fee_charged + t.extra_baggage_charge
         + ISNULL((SELECT SUM(r.reschedule_fee + r.fare_difference_charged)
                   FROM dbo.RESCHEDULE_LOG r WHERE r.ticket_id = t.ticket_id), 0) AS total_val
) v
WHERE NOT (
    (DATEDIFF(MINUTE, c.cancelled_datetime, sf.departure_dt) >= 24*60
        AND c.credit_issued = v.total_val AND c.forfeited_amount = 0)
 OR (DATEDIFF(MINUTE, c.cancelled_datetime, sf.departure_dt) < 24*60
        AND c.credit_issued = 0 AND c.forfeited_amount = v.total_val)
);

/* R16 reschedule same route/airline within 1 year */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R16_reschedule_route_or_window',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.RESCHEDULE_LOG r
INNER JOIN dbo.TICKET t ON t.ticket_id = r.ticket_id
INNER JOIN dbo.SCHEDULED_FLIGHT o ON o.scheduled_flight_id = r.old_scheduled_flight_id
INNER JOIN dbo.SCHEDULED_FLIGHT n ON n.scheduled_flight_id = r.new_scheduled_flight_id
INNER JOIN dbo.FLIGHT fo ON fo.flight_id = o.flight_id
INNER JOIN dbo.FLIGHT fn ON fn.flight_id = n.flight_id
WHERE fo.airline_id <> fn.airline_id
   OR fo.origin_airport_code <> fn.origin_airport_code
   OR fo.destination_airport_code <> fn.destination_airport_code
   OR n.departure_dt > DATEADD(YEAR, 1, t.original_departure_dt)
   OR r.requested_datetime > DATEADD(HOUR, -24, o.departure_dt);

/* R17 credit usage <= issued and before expiry */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R17_credit_overdraw',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM (
    SELECT ce.credit_entry_id, ce.amount_issued, ISNULL(SUM(cu.amount_applied),0) AS used
    FROM dbo.CREDIT_ENTRY ce
    LEFT JOIN dbo.CREDIT_USAGE cu ON cu.credit_entry_id = ce.credit_entry_id
    GROUP BY ce.credit_entry_id, ce.amount_issued
    HAVING ISNULL(SUM(cu.amount_applied),0) > ce.amount_issued
) x;

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R17_credit_after_expiry',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.CREDIT_ENTRY ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.PAYMENT p ON p.payment_id = cu.payment_id
WHERE CAST(p.payment_datetime AS DATE) > ce.expiry_date;

/* R17 credit may not be applied before issue_date (same date predicate style as after_expiry) */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R17_credit_before_issue',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.CREDIT_USAGE cu
INNER JOIN dbo.CREDIT_ENTRY ce ON ce.credit_entry_id = cu.credit_entry_id
INNER JOIN dbo.PAYMENT p ON p.payment_id = cu.payment_id
WHERE CAST(p.payment_datetime AS DATE) < ce.issue_date;

/* R17 coverage: valid unused, partially used, fully used, expired unused (as-of 2026-11-24) */
;WITH CreditState AS (
    SELECT
        CASE
            WHEN ISNULL(SUM(cu.amount_applied), 0) = 0 AND ce.expiry_date >= '2026-11-24' THEN 'valid_unused'
            WHEN ISNULL(SUM(cu.amount_applied), 0) > 0
             AND ISNULL(SUM(cu.amount_applied), 0) < ce.amount_issued THEN 'partially_used'
            WHEN ISNULL(SUM(cu.amount_applied), 0) >= ce.amount_issued
             AND ISNULL(SUM(cu.amount_applied), 0) > 0 THEN 'fully_used'
            WHEN ISNULL(SUM(cu.amount_applied), 0) = 0 AND ce.expiry_date < '2026-11-24' THEN 'expired_unused'
        END AS situation
    FROM dbo.CREDIT_ENTRY ce
    LEFT JOIN dbo.CREDIT_USAGE cu ON cu.credit_entry_id = ce.credit_entry_id
    GROUP BY ce.credit_entry_id, ce.amount_issued, ce.expiry_date
),
Present AS (
    SELECT situation FROM CreditState WHERE situation IS NOT NULL GROUP BY situation
)
SELECT CASE WHEN COUNT(*) = 4 THEN 'PASS' ELSE 'FAIL' END,
       'R17_credit_situations_coverage',
       CONCAT('expected = 4, actual = ', COUNT(*))
FROM Present
WHERE situation IN ('valid_unused', 'partially_used', 'fully_used', 'expired_unused');

/* R18 no cancel/reschedule after departure */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R18_cancel_after_departure',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.CANCELLATION c
INNER JOIN dbo.TICKET t ON t.ticket_id = c.ticket_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE c.cancelled_datetime >= sf.departure_dt;

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R18_reschedule_after_departure',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.RESCHEDULE_LOG r
INNER JOIN dbo.SCHEDULED_FLIGHT o ON o.scheduled_flight_id = r.old_scheduled_flight_id
WHERE r.requested_datetime >= o.departure_dt;

/* R19: no overlapping active flights for same passenger; consecutive segs ≥2h connection */
SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R19_overlapping_active_flights',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET a
INNER JOIN dbo.TICKET b
    ON b.passenger_id = a.passenger_id
   AND b.ticket_id > a.ticket_id
INNER JOIN dbo.SCHEDULED_FLIGHT fa ON fa.scheduled_flight_id = a.scheduled_flight_id
INNER JOIN dbo.SCHEDULED_FLIGHT fb ON fb.scheduled_flight_id = b.scheduled_flight_id
WHERE a.status_code <> 'CANCELLED'
  AND b.status_code <> 'CANCELLED'
  AND fa.departure_dt < fb.arrival_dt
  AND fb.departure_dt < fa.arrival_dt;

SELECT CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END, 'R19_tight_connection_lt_2h',
       CONCAT('expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t1
INNER JOIN dbo.TICKET t2
    ON t2.booking_id = t1.booking_id
   AND t2.passenger_id = t1.passenger_id
   AND t2.segment_no = t1.segment_no + 1
INNER JOIN dbo.SCHEDULED_FLIGHT s1 ON s1.scheduled_flight_id = t1.scheduled_flight_id
INNER JOIN dbo.SCHEDULED_FLIGHT s2 ON s2.scheduled_flight_id = t2.scheduled_flight_id
WHERE t1.status_code <> 'CANCELLED'
  AND t2.status_code <> 'CANCELLED'
  AND s2.departure_dt < DATEADD(HOUR, 2, s1.arrival_dt);
GO

PRINT N'=== (d) COVERAGE CHECKS ===';
SELECT CASE WHEN COUNT(DISTINCT f.airline_id) = 5 THEN 'PASS' ELSE 'FAIL' END, 'COV_all_airlines_2025',
       CONCAT('expected = 5, actual = ', COUNT(DISTINCT f.airline_id))
FROM dbo.SCHEDULED_FLIGHT sf INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
WHERE YEAR(sf.departure_dt) = 2025;

SELECT CASE WHEN COUNT(DISTINCT t.age_category_code) = 4 THEN 'PASS' ELSE 'FAIL' END, 'COV_all_ages_2025',
       CONCAT('expected = 4, actual = ', COUNT(DISTINCT t.age_category_code))
FROM dbo.TICKET t
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE YEAR(sf.departure_dt) = 2025 OR YEAR(t.original_departure_dt) = 2025;

SELECT CASE WHEN COUNT(DISTINCT b.airline_id) > 1 THEN 'PASS' ELSE 'FAIL' END, 'COV_um_multi_airline_2025',
       CONCAT('expected > 1, actual = ', COUNT(DISTINCT b.airline_id))
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE t.um_service_booked = 1 AND YEAR(sf.departure_dt) = 2025;

/* One summary line: count of distinct qualifying shared dates (not per airline-date group) */
SELECT CASE WHEN qualifying_dates >= 1 THEN 'PASS' ELSE 'FAIL' END,
       'COV_multicity_shared_date',
       CONCAT('expected >= 1, actual = ', qualifying_dates)
FROM (
    SELECT COUNT(DISTINCT d) AS qualifying_dates
    FROM (
        SELECT d, airline_id
        FROM (
            SELECT CAST(MIN(t.original_departure_dt) AS DATE) AS d,
                   b.airline_id,
                   COUNT(DISTINCT t.passenger_id) AS pax
            FROM dbo.BOOKING b
            INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
            WHERE b.trip_type_code = 'MC'
            GROUP BY b.booking_id, b.airline_id
        ) x
        GROUP BY d, airline_id
        HAVING COUNT(*) >= 2 AND SUM(pax) >= 2
    ) groups
) summary;

SELECT CASE WHEN COUNT(*) >= 2 THEN 'PASS' ELSE 'FAIL' END, 'COV_nonveg_meals',
       CONCAT('expected >= 2, actual = ', COUNT(*))
FROM dbo.MEAL WHERE meal_category = 'Non-Vegetarian';

SELECT CASE WHEN COUNT(*) >= 1 THEN 'PASS' ELSE 'FAIL' END, 'COV_unused_meal',
       CONCAT('expected >= 1, actual = ', COUNT(*))
FROM dbo.MEAL m
WHERE NOT EXISTS (SELECT 1 FROM dbo.TICKET t WHERE t.meal_id = m.meal_id);

SELECT CASE WHEN COUNT(*) >= 1 THEN 'PASS' ELSE 'FAIL' END, 'COV_country_multi_flight',
       CONCAT('expected >= 1, actual = ', COUNT(*))
FROM (
    SELECT c.country_id, COUNT(*) AS flights
    FROM dbo.FLIGHT f
    INNER JOIN dbo.AIRPORT a ON a.airport_code = f.destination_airport_code
    INNER JOIN dbo.CITY ci ON ci.city_code = a.city_code
    INNER JOIN dbo.COUNTRY c ON c.country_id = ci.country_id
    GROUP BY c.country_id
    HAVING COUNT(*) > 1
) x;

SELECT CASE WHEN COUNT(*) >= 1 THEN 'PASS' ELSE 'FAIL' END, 'COV_route_multi_airline',
       CONCAT('expected >= 1, actual = ', COUNT(*))
FROM (
    SELECT f.origin_airport_code, f.destination_airport_code, COUNT(DISTINCT f.airline_id) AS al
    FROM dbo.FLIGHT f
    GROUP BY f.origin_airport_code, f.destination_airport_code
    HAVING COUNT(DISTINCT f.airline_id) >= 2
) x;

/* Duration is derived (A6): DATEDIFF on scheduled departure/arrival — no duration table */
SELECT CASE WHEN COUNT(*) >= 1 THEN 'PASS' ELSE 'FAIL' END, 'COV_city_diff_durations',
       CONCAT('expected >= 1, actual = ', COUNT(*))
FROM (
    SELECT a.city_code,
           COUNT(DISTINCT DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt)) AS durs
    FROM dbo.SCHEDULED_FLIGHT sf
    INNER JOIN dbo.FLIGHT f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.AIRPORT a ON a.airport_code = f.destination_airport_code
    GROUP BY a.city_code
    HAVING COUNT(DISTINCT DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt)) >= 2
) x;
GO

PRINT N'=== (e) NEGATIVE DDL TESTS (always rolled back) ===';

BEGIN TRY BEGIN TRAN;
    INSERT INTO dbo.AIRLINE (airline_code, airline_name, child_fare_pct, senior_fare_pct, infant_lap_fare_pct, extra_baggage_price_per_kg)
    VALUES ('BAD','Bad Air',70,80,9,10); /* infant_lap < 10 */
    PRINT 'FAIL CK_AIRLINE_infant_lap_fare_pct';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    DECLARE @f INT = (SELECT TOP 1 flight_id FROM dbo.FLIGHT);
    DECLARE @ac VARCHAR(10) = (SELECT TOP 1 aircraft_code FROM dbo.AIRCRAFT a INNER JOIN dbo.FLIGHT f ON f.airline_id=a.airline_id WHERE f.flight_id=@f);
    INSERT INTO dbo.SCHEDULED_FLIGHT (flight_id, aircraft_code, departure_dt, arrival_dt)
    VALUES (@f, @ac, '2027-06-01 10:00:00 +08:00', '2027-06-01 09:00:00 +08:00');
    PRINT 'FAIL CK_SCHEDULED_FLIGHT_arrival_after_departure';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    INSERT INTO dbo.FLIGHT (airline_id, flight_number, origin_airport_code, destination_airport_code)
    VALUES (1, 'BAD999', 'SIN', 'SIN');
    PRINT 'FAIL CK_FLIGHT_origin_ne_destination';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    DECLARE @b INT = (SELECT TOP 1 booking_id FROM dbo.BOOKING);
    DECLARE @sf INT = (SELECT TOP 1 scheduled_flight_id FROM dbo.SCHEDULED_FLIGHT);
    DECLARE @p INT = (SELECT TOP 1 passenger_id FROM dbo.PASSENGER WHERE passport_number LIKE 'SCEN-INF%');
    INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
        infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid)
    VALUES (@b, @p, 99, @sf, 'E', 'INF', 'LAP', NULL, 'CONFIRMED', '2027-06-01 00:00:00 +08:00', 10);
    PRINT 'FAIL CK_TICKET_lap_adult_iff_lap';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    DECLARE @adultTicket INT = (
        SELECT TOP 1 t.ticket_id FROM dbo.TICKET t
        WHERE t.age_category_code = 'ADT' AND t.lap_adult_ticket_id IS NULL
          AND NOT EXISTS (SELECT 1 FROM dbo.TICKET x WHERE x.lap_adult_ticket_id = t.ticket_id)
    );
    DECLARE @b2 INT = (SELECT booking_id FROM dbo.TICKET WHERE ticket_id = @adultTicket);
    DECLARE @sf2 INT = (SELECT scheduled_flight_id FROM dbo.TICKET WHERE ticket_id = @adultTicket);
    DECLARE @seg INT = (SELECT segment_no FROM dbo.TICKET WHERE ticket_id = @adultTicket);
    DECLARE @p1 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number = 'SCEN-INF-LAP');
    DECLARE @p2 INT = (SELECT passenger_id FROM dbo.PASSENGER WHERE passport_number = 'SCEN-INF-SEAT');
    INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
        infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid)
    VALUES (@b2, @p1, @seg + 50, @sf2, 'E', 'INF', 'LAP', @adultTicket, 'CONFIRMED', '2027-06-01 00:00:00 +08:00', 10);
    INSERT INTO dbo.TICKET (booking_id, passenger_id, segment_no, scheduled_flight_id, class_code, age_category_code,
        infant_seating, lap_adult_ticket_id, status_code, original_departure_dt, fare_paid)
    VALUES (@b2, @p2, @seg + 51, @sf2, 'E', 'INF', 'LAP', @adultTicket, 'CONFIRMED', '2027-06-01 00:00:00 +08:00', 10);
    PRINT 'FAIL UQ_TICKET_lap_adult_ticket_id';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    DECLARE @bt INT = (SELECT TOP 1 ticket_id FROM dbo.TICKET WHERE um_service_booked = 0);
    UPDATE dbo.TICKET SET um_fee_charged = 10 WHERE ticket_id = @bt;
    PRINT 'FAIL CK_TICKET_um_fee_when_booked';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    INSERT INTO dbo.PAYMENT (booking_id, payment_method_code, amount, payment_datetime, payment_purpose)
    VALUES ((SELECT TOP 1 booking_id FROM dbo.BOOKING), 'CARD', -5, '2026-01-01 00:00:00 +08:00', 'BOOKING');
    PRINT 'FAIL CK_PAYMENT_amount';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    INSERT INTO dbo.CUSTOMER (full_name, email) VALUES ('Dup', (SELECT TOP 1 email FROM dbo.CUSTOMER));
    PRINT 'FAIL UQ_CUSTOMER_email';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    INSERT INTO dbo.CANCELLATION (ticket_id, cancelled_datetime, credit_issued, forfeited_amount)
    VALUES ((SELECT TOP 1 ticket_id FROM dbo.TICKET WHERE status_code='CONFIRMED'), '2025-01-01 00:00:00 +08:00', 10, 10);
    PRINT 'FAIL CK_CANCELLATION_xor_credit_forfeit';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

BEGIN TRY BEGIN TRAN;
    INSERT INTO dbo.BOOKING (booking_ref, customer_id, airline_id, trip_type_code, booking_datetime)
    VALUES ('FKFAIL', 999999, 1, 'OW', '2026-01-01 00:00:00 +08:00');
    PRINT 'FAIL FK_BOOKING_CUSTOMER';
ROLLBACK TRAN; END TRY BEGIN CATCH PRINT CONCAT('PASS ', ERROR_MESSAGE()); IF @@TRANCOUNT>0 ROLLBACK TRAN; END CATCH;

PRINT N'=== (f) DISTRIBUTION CHECKS ===';

/* Trip-type mix by bookings: OW 60–70%, RT 25–30%, MC 5–8%, MC bookings ≥ 1500 */
;WITH TripMix AS (
    SELECT
        COUNT(*) AS total_bk,
        SUM(CASE WHEN trip_type_code = 'OW' THEN 1 ELSE 0 END) AS ow_bk,
        SUM(CASE WHEN trip_type_code = 'RT' THEN 1 ELSE 0 END) AS rt_bk,
        SUM(CASE WHEN trip_type_code = 'MC' THEN 1 ELSE 0 END) AS mc_bk
    FROM dbo.BOOKING
)
SELECT CASE
         WHEN mc_bk >= 1500
          AND ow_bk * 1.0 / total_bk BETWEEN 0.60 AND 0.70
          AND rt_bk * 1.0 / total_bk BETWEEN 0.25 AND 0.30
          AND mc_bk * 1.0 / total_bk BETWEEN 0.05 AND 0.08
         THEN 'PASS' ELSE 'FAIL'
       END AS result,
       'DIST_trip_type_mix',
       CONCAT('OW=', ow_bk, ' RT=', rt_bk, ' MC=', mc_bk, ' total=', total_bk)
FROM TripMix;

/* ≥40% of bookings have 2+ distinct passengers */
;WITH PaxBk AS (
    SELECT booking_id, COUNT(DISTINCT passenger_id) AS pax
    FROM dbo.TICKET
    GROUP BY booking_id
)
SELECT CASE WHEN SUM(CASE WHEN pax >= 2 THEN 1 ELSE 0 END) * 1.0 / COUNT(*) >= 0.40
            THEN 'PASS' ELSE 'FAIL' END,
       'DIST_multi_pax_ge_40pct',
       CONCAT(SUM(CASE WHEN pax >= 2 THEN 1 ELSE 0 END), '/', COUNT(*))
FROM PaxBk;

/* 2025 age mix: ADT 70–78%, SNR 6–9%, CHD 8–12%, INF 2–4%; all four in every month */
;WITH Age2025 AS (
    SELECT
        COUNT(*) AS total_tix,
        SUM(CASE WHEN age_category_code = 'ADT' THEN 1 ELSE 0 END) AS adt_n,
        SUM(CASE WHEN age_category_code = 'SNR' THEN 1 ELSE 0 END) AS snr_n,
        SUM(CASE WHEN age_category_code = 'CHD' THEN 1 ELSE 0 END) AS chd_n,
        SUM(CASE WHEN age_category_code = 'INF' THEN 1 ELSE 0 END) AS inf_n
    FROM dbo.TICKET
    WHERE YEAR(original_departure_dt) = 2025
)
SELECT CASE
         WHEN adt_n * 1.0 / total_tix BETWEEN 0.70 AND 0.78
          AND snr_n * 1.0 / total_tix BETWEEN 0.06 AND 0.09
          AND chd_n * 1.0 / total_tix BETWEEN 0.08 AND 0.12
          AND inf_n * 1.0 / total_tix BETWEEN 0.02 AND 0.04
         THEN 'PASS' ELSE 'FAIL'
       END,
       'DIST_2025_age_mix',
       CONCAT('ADT=', adt_n, ' SNR=', snr_n, ' CHD=', chd_n, ' INF=', inf_n, ' n=', total_tix)
FROM Age2025;

;WITH MonthAges AS (
    SELECT MONTH(original_departure_dt) AS mo, COUNT(DISTINCT age_category_code) AS cats
    FROM dbo.TICKET
    WHERE YEAR(original_departure_dt) = 2025
    GROUP BY MONTH(original_departure_dt)
)
SELECT CASE WHEN COUNT(*) = 12 AND MIN(cats) = 4 THEN 'PASS' ELSE 'FAIL' END,
       'DIST_2025_all_ages_every_month',
       CONCAT('months=', COUNT(*), ' min_cats=', MIN(cats))
FROM MonthAges;

/* ≥300 distinct 2025 flights with all four age categories */
;WITH FlightAges AS (
    SELECT t.scheduled_flight_id
    FROM dbo.TICKET t
    INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
    WHERE YEAR(sf.departure_dt) = 2025
    GROUP BY t.scheduled_flight_id
    HAVING COUNT(DISTINCT t.age_category_code) = 4
)
SELECT CASE WHEN COUNT(*) >= 300 THEN 'PASS' ELSE 'FAIL' END,
       'DIST_2025_flights_all4_ages',
       CONCAT('expected >= 300, actual = ', COUNT(*))
FROM FlightAges;

/* Credit: ≥100 partially or fully used; ≥50 valid unused as-of 2026-11-24 */
;WITH CreditState AS (
    SELECT
        ce.credit_entry_id,
        CASE
            WHEN ISNULL(SUM(cu.amount_applied), 0) = 0 AND ce.expiry_date >= '2026-11-24' THEN 'valid_unused'
            WHEN ISNULL(SUM(cu.amount_applied), 0) > 0
             AND ISNULL(SUM(cu.amount_applied), 0) < ce.amount_issued THEN 'partially_used'
            WHEN ISNULL(SUM(cu.amount_applied), 0) >= ce.amount_issued
             AND ISNULL(SUM(cu.amount_applied), 0) > 0 THEN 'fully_used'
            WHEN ISNULL(SUM(cu.amount_applied), 0) = 0 AND ce.expiry_date < '2026-11-24' THEN 'expired_unused'
        END AS situation
    FROM dbo.CREDIT_ENTRY ce
    LEFT JOIN dbo.CREDIT_USAGE cu ON cu.credit_entry_id = ce.credit_entry_id
    GROUP BY ce.credit_entry_id, ce.amount_issued, ce.expiry_date
)
SELECT CASE
         WHEN SUM(CASE WHEN situation IN ('partially_used','fully_used') THEN 1 ELSE 0 END) >= 100
          AND SUM(CASE WHEN situation = 'valid_unused' THEN 1 ELSE 0 END) >= 50
         THEN 'PASS' ELSE 'FAIL'
       END,
       'DIST_credit_usage_targets',
       CONCAT('used=', SUM(CASE WHEN situation IN ('partially_used','fully_used') THEN 1 ELSE 0 END),
              ' valid_unused=', SUM(CASE WHEN situation = 'valid_unused' THEN 1 ELSE 0 END))
FROM CreditState;

/* Ticket volume 60k–100k */
SELECT CASE WHEN COUNT(*) BETWEEN 60000 AND 100000 THEN 'PASS' ELSE 'FAIL' END,
       'DIST_ticket_count_60k_100k',
       CONCAT('expected 60000-100000, actual = ', COUNT(*))
FROM dbo.TICKET;
GO

PRINT N'=== (g) DISTRIBUTION TABLES ===';

PRINT N'-- Trip type mix';
SELECT b.trip_type_code, COUNT(DISTINCT b.booking_id) AS bookings, COUNT(*) AS tickets
FROM dbo.BOOKING b
INNER JOIN dbo.TICKET t ON t.booking_id = b.booking_id
GROUP BY b.trip_type_code
ORDER BY b.trip_type_code;

PRINT N'-- Passengers per booking';
SELECT pax, COUNT(*) AS bookings
FROM (
    SELECT booking_id, COUNT(DISTINCT passenger_id) AS pax
    FROM dbo.TICKET
    GROUP BY booking_id
) x
GROUP BY pax
ORDER BY pax;

PRINT N'-- Age category by year';
SELECT YEAR(original_departure_dt) AS yr, age_category_code, COUNT(*) AS tickets
FROM dbo.TICKET
GROUP BY YEAR(original_departure_dt), age_category_code
ORDER BY yr, age_category_code;

PRINT N'-- Ticket status mix';
SELECT status_code, COUNT(*) AS tickets
FROM dbo.TICKET
GROUP BY status_code
ORDER BY status_code;

PRINT N'-- Credit situations (as-of 2026-11-24)';
SELECT situation, COUNT(*) AS entries
FROM (
    SELECT CASE
             WHEN u.used IS NULL AND ce.expiry_date < '2026-11-24' THEN 'Expired unused'
             WHEN u.used IS NULL THEN 'Valid unused'
             WHEN u.used < ce.amount_issued THEN 'Partially used'
             ELSE 'Fully used'
           END AS situation
    FROM dbo.CREDIT_ENTRY ce
    LEFT JOIN (
        SELECT credit_entry_id, SUM(amount_applied) AS used
        FROM dbo.CREDIT_USAGE
        GROUP BY credit_entry_id
    ) u ON u.credit_entry_id = ce.credit_entry_id
) s
GROUP BY situation
ORDER BY situation;
GO

PRINT N'08_verification.sql complete.';
GO
