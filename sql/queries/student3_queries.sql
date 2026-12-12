/*
  TSI_DB — student3_queries.sql
  Assignment queries Q3.1 – Q3.5 (read-only SELECTs only).
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*
  Q3.1 — Journey date, booked seats and class for a passenger
  Requirement: Show the journey date, number of booked seats, and class name
    for a given passenger.
*/
DECLARE @passenger_id INT = 4251;

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    CAST(sf.departure_dt AS DATE) AS journey_date,
    b.booking_ref,
    t.status_code,
    tc.class_name,
    CASE
        WHEN t.status_code = N'CANCELLED' THEN 0
        ELSE (
            SELECT COUNT(*)
            FROM dbo.TICKET AS seat_t
            WHERE seat_t.booking_id = t.booking_id
              AND seat_t.scheduled_flight_id = t.scheduled_flight_id
              AND seat_t.occupies_seat = 1
              AND seat_t.status_code <> N'CANCELLED'
        )
    END AS booked_seats,
    t.occupies_seat AS passenger_occupies_seat,
    t.ticket_id
FROM dbo.TICKET AS t
INNER JOIN dbo.BOOKING AS b
    ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.TRAVEL_CLASS AS tc
    ON tc.class_code = t.class_code
WHERE t.passenger_id = @passenger_id
ORDER BY
    CAST(sf.departure_dt AS DATE),
    t.ticket_id;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q3.1 cross-check (derived table seat count + CASE, no correlated subquery) */
DECLARE @passenger_id INT = 4251;

SELECT
    main.journey_date,
    main.booking_ref,
    main.status_code,
    main.class_name,
    CASE
        WHEN main.status_code = N'CANCELLED' THEN 0
        ELSE ISNULL(seats.booked_seats, 0)
    END AS booked_seats,
    main.passenger_occupies_seat,
    main.ticket_id
FROM (
    SELECT
        t.ticket_id,
        t.booking_id,
        t.scheduled_flight_id,
        t.status_code,
        t.occupies_seat AS passenger_occupies_seat,
        CAST(sf.departure_dt AS DATE) AS journey_date,
        b.booking_ref,
        tc.class_name
    FROM dbo.TICKET AS t
    INNER JOIN dbo.BOOKING AS b
        ON b.booking_id = t.booking_id
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.TRAVEL_CLASS AS tc
        ON tc.class_code = t.class_code
    WHERE t.passenger_id = @passenger_id
) AS main
LEFT JOIN (
    SELECT
        booking_id,
        scheduled_flight_id,
        COUNT(*) AS booked_seats
    FROM dbo.TICKET
    WHERE occupies_seat = 1
      AND status_code <> N'CANCELLED'
    GROUP BY booking_id, scheduled_flight_id
) AS seats
    ON seats.booking_id = main.booking_id
   AND seats.scheduled_flight_id = main.scheduled_flight_id
ORDER BY
    main.journey_date,
    main.ticket_id;
GO

/*
  Q3.2 — Meals not requested by any passenger
  Requirement: Show the names of meals not requested by any passenger.
*/
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    m.meal_id,
    m.meal_name
FROM dbo.MEAL AS m
WHERE NOT EXISTS (
    SELECT 1
    FROM dbo.TICKET AS t
    WHERE t.meal_id = m.meal_id
)
ORDER BY
    m.meal_name;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q3.2 cross-check (LEFT JOIN … IS NULL) + request counts for every meal */
SELECT
    m.meal_id,
    m.meal_name,
    COUNT(t.ticket_id) AS request_count
FROM dbo.MEAL AS m
LEFT JOIN dbo.TICKET AS t
    ON t.meal_id = m.meal_id
GROUP BY
    m.meal_id,
    m.meal_name
ORDER BY
    request_count,
    m.meal_name;

/* Meals with zero requests via LEFT JOIN IS NULL (same set as NOT EXISTS) */
SELECT
    m.meal_id,
    m.meal_name
FROM dbo.MEAL AS m
LEFT JOIN dbo.TICKET AS t
    ON t.meal_id = m.meal_id
WHERE t.ticket_id IS NULL
ORDER BY
    m.meal_name;
GO

/*
  Q3.3 — Multi-city passengers for an airline on a date
  Requirement: Show the details of passengers booked through a specified
    airline in a given date for multi-city flights.
*/
DECLARE @airline_code VARCHAR(3) = 'CSK';
DECLARE @journey_date DATE = '2025-04-24';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

WITH mc_bookings AS (
    SELECT DISTINCT
        b.booking_id,
        b.booking_ref
    FROM dbo.BOOKING AS b
    INNER JOIN dbo.AIRLINE AS al
        ON al.airline_id = b.airline_id
    INNER JOIN dbo.TICKET AS t
        ON t.booking_id = b.booking_id
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    WHERE al.airline_code = @airline_code
      AND b.trip_type_code = N'MC'
      AND t.status_code <> N'CANCELLED'
      AND CAST(sf.departure_dt AS DATE) = @journey_date
),
booking_passengers AS (
    SELECT DISTINCT
        mb.booking_id,
        mb.booking_ref,
        t.passenger_id,
        t.age_category_code
    FROM mc_bookings AS mb
    INNER JOIN dbo.TICKET AS t
        ON t.booking_id = mb.booking_id
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    WHERE t.status_code <> N'CANCELLED'
      AND CAST(sf.departure_dt AS DATE) = @journey_date
),
segment_airports AS (
    SELECT DISTINCT
        t.booking_id,
        t.segment_no,
        f.origin_airport_code,
        f.destination_airport_code
    FROM mc_bookings AS mb
    INNER JOIN dbo.TICKET AS t
        ON t.booking_id = mb.booking_id
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.FLIGHT AS f
        ON f.flight_id = sf.flight_id
),
route_chain AS (
    SELECT
        sa.booking_id,
        COUNT(*) AS segment_count,
        CONCAT(
            STRING_AGG(CONVERT(VARCHAR(3), sa.origin_airport_code), '-')
                WITHIN GROUP (ORDER BY sa.segment_no),
            '-',
            MAX(CASE WHEN sa.segment_no = last_seg.max_segment_no
                     THEN CONVERT(VARCHAR(3), sa.destination_airport_code) END)
        ) AS route_chain
    FROM segment_airports AS sa
    INNER JOIN (
        SELECT booking_id, MAX(segment_no) AS max_segment_no
        FROM segment_airports
        GROUP BY booking_id
    ) AS last_seg
        ON last_seg.booking_id = sa.booking_id
    GROUP BY
        sa.booking_id
)
SELECT
    bp.passenger_id,
    CONCAT(p.first_name, N' ', p.last_name) AS full_name,
    p.date_of_birth,
    ac.category_name AS age_category,
    p.passport_number,
    bp.booking_ref,
    rc.route_chain,
    rc.segment_count
FROM booking_passengers AS bp
INNER JOIN dbo.PASSENGER AS p
    ON p.passenger_id = bp.passenger_id
INNER JOIN dbo.AGE_CATEGORY AS ac
    ON ac.age_category_code = bp.age_category_code
INNER JOIN route_chain AS rc
    ON rc.booking_id = bp.booking_id
ORDER BY
    bp.booking_ref,
    bp.passenger_id;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q3.3 cross-check (COUNT of distinct passenger/booking keys on travel date) */
DECLARE @airline_code VARCHAR(3) = 'CSK';
DECLARE @journey_date DATE = '2025-04-24';

SELECT COUNT(*) AS cross_check_row_count
FROM (
    SELECT DISTINCT
        t.passenger_id,
        b.booking_id
    FROM dbo.BOOKING AS b
    INNER JOIN dbo.AIRLINE AS al
        ON al.airline_id = b.airline_id
    INNER JOIN dbo.TICKET AS t
        ON t.booking_id = b.booking_id
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    WHERE al.airline_code = @airline_code
      AND b.trip_type_code = N'MC'
      AND t.status_code <> N'CANCELLED'
      AND CAST(sf.departure_dt AS DATE) = @journey_date
) AS keys;
GO

/*
  Q3.4 — Unaccompanied passengers in 2025 per airline, with rollup
  Requirement: For each airline, the total number of unaccompanied passengers
    travelling in year 2025. Detailed breakup and summary per airline plus an
    overall summary.
*/
DECLARE @travel_year INT = 2025;

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

WITH um_2025 AS (
    SELECT
        al.airline_id,
        t.ticket_id,
        CASE
            WHEN age_years.age_at_dep BETWEEN 7 AND 12
                THEN N'7-12 (mandatory UM)'
            WHEN age_years.age_at_dep BETWEEN 13 AND 16
                THEN N'13-16 (optional UM)'
            ELSE N'Other UM age'
        END AS age_band
    FROM dbo.TICKET AS t
    INNER JOIN dbo.PASSENGER AS p
        ON p.passenger_id = t.passenger_id
    INNER JOIN dbo.BOOKING AS b
        ON b.booking_id = t.booking_id
    INNER JOIN dbo.AIRLINE AS al
        ON al.airline_id = b.airline_id
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    CROSS APPLY (
        SELECT
            DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
            - CASE
                  WHEN DATEADD(
                           YEAR,
                           DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)),
                           p.date_of_birth
                       ) > CAST(t.original_departure_dt AS DATE)
                  THEN 1
                  ELSE 0
              END AS age_at_dep
    ) AS age_years
    WHERE t.um_service_booked = 1
      AND t.status_code <> N'CANCELLED'
      AND YEAR(CAST(sf.departure_dt AS DATE)) = @travel_year
)
SELECT
    CASE
        WHEN GROUPING(al.airline_name) = 1 THEN N'All airlines'
        ELSE al.airline_name
    END AS airline_name,
    CASE
        WHEN GROUPING(al.airline_name) = 1 AND GROUPING(um.age_band) = 1
            THEN N'Total'
        WHEN GROUPING(um.age_band) = 1
            THEN N'All age bands'
        WHEN um.age_band IS NULL
            THEN N'No UM passengers'
        ELSE um.age_band
    END AS age_band,
    COUNT(um.ticket_id) AS unaccompanied_passenger_count,
    GROUPING_ID(al.airline_name, um.age_band) AS grouping_id
FROM dbo.AIRLINE AS al
LEFT JOIN um_2025 AS um
    ON um.airline_id = al.airline_id
GROUP BY ROLLUP (al.airline_name, um.age_band)
ORDER BY
    GROUPING(al.airline_name),
    CASE WHEN GROUPING(al.airline_name) = 0 THEN al.airline_name END,
    GROUPING(um.age_band),
    CASE WHEN GROUPING(um.age_band) = 0 THEN um.age_band END;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q3.4 cross-check (plain COUNT of travelling UM tickets in travel-year 2025) */
DECLARE @travel_year INT = 2025;

SELECT COUNT(*) AS plain_um_2025_count
FROM dbo.TICKET AS t
INNER JOIN dbo.BOOKING AS b
    ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE t.um_service_booked = 1
  AND t.status_code <> N'CANCELLED'
  AND YEAR(CAST(sf.departure_dt AS DATE)) = @travel_year;
GO

/*
  Q3.5 — Outstanding credit liability and expiry forecast (additional query)
  Requirement (self-defined): Report remaining credit liability by expiry
    bucket, rank top customers by live remaining credit, and show forfeited
    cancellation value by airline for context.
*/
DECLARE @as_of DATE = '2026-11-24';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

WITH entry_remaining AS (
    SELECT
        ce.credit_entry_id,
        ce.credit_account_id,
        ce.amount_issued,
        ce.expiry_date,
        ce.amount_issued - ISNULL(SUM(cu.amount_applied), 0) AS remaining
    FROM dbo.CREDIT_ENTRY AS ce
    LEFT JOIN dbo.CREDIT_USAGE AS cu
        ON cu.credit_entry_id = ce.credit_entry_id
    GROUP BY
        ce.credit_entry_id,
        ce.credit_account_id,
        ce.amount_issued,
        ce.expiry_date
),
bucketed AS (
    SELECT
        er.credit_entry_id,
        er.remaining,
        er.expiry_date,
        CASE
            WHEN er.expiry_date < @as_of
                THEN N'Expired unused'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 30
                THEN N'Expires within 30 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 90
                THEN N'Expires in 31-90 days'
            WHEN DATEDIFF(DAY, @as_of, er.expiry_date) <= 180
                THEN N'Expires in 91-180 days'
            ELSE N'Expires in over 180 days'
        END AS expiry_bucket,
        CASE
            WHEN er.expiry_date >= @as_of THEN er.remaining
            ELSE CAST(0 AS DECIMAL(12, 2))
        END AS live_remaining
    FROM entry_remaining AS er
    WHERE er.remaining > 0
),
bucket_rollup AS (
    SELECT
        CASE
            WHEN GROUPING(expiry_bucket) = 1 THEN N'Total'
            ELSE expiry_bucket
        END AS expiry_bucket,
        COUNT(*) AS entry_count,
        CAST(SUM(remaining) AS DECIMAL(14, 2)) AS remaining_amount,
        CAST(SUM(live_remaining) AS DECIMAL(14, 2)) AS live_liability_amount,
        GROUPING(expiry_bucket) AS grouping_expiry_bucket
    FROM bucketed
    GROUP BY ROLLUP (expiry_bucket)
)
SELECT
    br.expiry_bucket,
    br.entry_count,
    br.remaining_amount,
    br.live_liability_amount,
    CAST(
        CASE
            WHEN br.grouping_expiry_bucket = 1 THEN CAST(100.00 AS DECIMAL(7, 2))
            WHEN total_live.total_live_liability = 0 THEN CAST(0 AS DECIMAL(7, 2))
            ELSE CAST(
                100.0 * br.live_liability_amount / total_live.total_live_liability
                AS DECIMAL(7, 2)
            )
        END AS DECIMAL(7, 2)
    ) AS pct_of_live_liability
FROM bucket_rollup AS br
CROSS JOIN (
    SELECT CAST(SUM(live_remaining) AS DECIMAL(14, 2)) AS total_live_liability
    FROM bucketed
) AS total_live
ORDER BY
    br.grouping_expiry_bucket,
    CASE br.expiry_bucket
        WHEN N'Expired unused' THEN 1
        WHEN N'Expires within 30 days' THEN 2
        WHEN N'Expires in 31-90 days' THEN 3
        WHEN N'Expires in 91-180 days' THEN 4
        WHEN N'Expires in over 180 days' THEN 5
        ELSE 6
    END;

/* Top 10 customers by live (unexpired) remaining credit */
WITH entry_remaining AS (
    SELECT
        ce.credit_entry_id,
        ce.credit_account_id,
        ce.expiry_date,
        ce.amount_issued - ISNULL(SUM(cu.amount_applied), 0) AS remaining
    FROM dbo.CREDIT_ENTRY AS ce
    LEFT JOIN dbo.CREDIT_USAGE AS cu
        ON cu.credit_entry_id = ce.credit_entry_id
    GROUP BY
        ce.credit_entry_id,
        ce.credit_account_id,
        ce.expiry_date,
        ce.amount_issued
),
customer_live AS (
    SELECT
        c.customer_id,
        c.full_name,
        c.email,
        CAST(SUM(er.remaining) AS DECIMAL(14, 2)) AS live_remaining_credit,
        MIN(er.expiry_date) AS nearest_expiry_date
    FROM entry_remaining AS er
    INNER JOIN dbo.CREDIT_ACCOUNT AS ca
        ON ca.credit_account_id = er.credit_account_id
    INNER JOIN dbo.CUSTOMER AS c
        ON c.customer_id = ca.customer_id
    WHERE er.remaining > 0
      AND er.expiry_date >= @as_of
    GROUP BY
        c.customer_id,
        c.full_name,
        c.email
),
ranked AS (
    SELECT
        cl.*,
        ROW_NUMBER() OVER (
            ORDER BY cl.live_remaining_credit DESC, cl.customer_id
        ) AS live_credit_rank
    FROM customer_live AS cl
)
SELECT
    live_credit_rank,
    customer_id,
    full_name,
    email,
    live_remaining_credit,
    nearest_expiry_date
FROM ranked
WHERE live_credit_rank <= 10
ORDER BY
    live_credit_rank;

/* Forfeited cancellation value by airline (context) */
SELECT
    al.airline_code,
    al.airline_name,
    CAST(SUM(c.forfeited_amount) AS DECIMAL(14, 2)) AS forfeited_amount
FROM dbo.CANCELLATION AS c
INNER JOIN dbo.TICKET AS t
    ON t.ticket_id = c.ticket_id
INNER JOIN dbo.BOOKING AS b
    ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = b.airline_id
GROUP BY
    al.airline_code,
    al.airline_name
ORDER BY
    al.airline_code;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q3.5 cross-check (independent remaining SUM + live liability; top-1 customer) */
DECLARE @as_of DATE = '2026-11-24';

SELECT
    CAST(SUM(CASE WHEN rem.remaining > 0 AND rem.expiry_date < @as_of
                  THEN rem.remaining ELSE 0 END) AS DECIMAL(14, 2)) AS expired_remaining,
    CAST(SUM(CASE WHEN rem.remaining > 0 AND rem.expiry_date >= @as_of
                  THEN rem.remaining ELSE 0 END) AS DECIMAL(14, 2)) AS live_liability,
    SUM(CASE WHEN rem.remaining > 0 THEN 1 ELSE 0 END) AS positive_remaining_entries
FROM (
    SELECT
        ce.amount_issued - ISNULL(u.used_amt, 0) AS remaining,
        ce.expiry_date
    FROM dbo.CREDIT_ENTRY AS ce
    LEFT JOIN (
        SELECT credit_entry_id, SUM(amount_applied) AS used_amt
        FROM dbo.CREDIT_USAGE
        GROUP BY credit_entry_id
    ) AS u
        ON u.credit_entry_id = ce.credit_entry_id
) AS rem;

SELECT TOP (1)
    c.customer_id,
    CAST(SUM(ce.amount_issued - ISNULL(u.used_amt, 0)) AS DECIMAL(14, 2)) AS live_remaining
FROM dbo.CREDIT_ENTRY AS ce
INNER JOIN dbo.CREDIT_ACCOUNT AS ca
    ON ca.credit_account_id = ce.credit_account_id
INNER JOIN dbo.CUSTOMER AS c
    ON c.customer_id = ca.customer_id
LEFT JOIN (
    SELECT credit_entry_id, SUM(amount_applied) AS used_amt
    FROM dbo.CREDIT_USAGE
    GROUP BY credit_entry_id
) AS u
    ON u.credit_entry_id = ce.credit_entry_id
WHERE ce.amount_issued - ISNULL(u.used_amt, 0) > 0
  AND ce.expiry_date >= @as_of
GROUP BY
    c.customer_id
ORDER BY
    live_remaining DESC,
    c.customer_id;
GO
