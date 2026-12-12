/*
  TSI_DB — student1_queries.sql
  Assignment queries Q1.1 – Q1.5 (read-only SELECTs only).
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*
  Q1.1 — Expected revenue per class and per aircraft
  Requirement: Show aircraft code, class code, and expected revenue for each
    class code, along with the total revenue of each aircraft for a given
    airline in a single journey.
*/
DECLARE @airline_code VARCHAR(3) = 'MDA';
DECLARE @journey_date DATE = '2025-01-01';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    CASE
        WHEN GROUPING(sf.aircraft_code) = 1 THEN N'All aircraft'
        ELSE sf.aircraft_code
    END AS aircraft_code,
    CASE
        WHEN GROUPING(f.flight_number) = 1 THEN N'All flights'
        ELSE f.flight_number
    END AS flight_number,
    CASE
        WHEN GROUPING(sf.departure_dt) = 1 THEN NULL
        ELSE sf.departure_dt
    END AS departure_dt,
    CASE
        WHEN GROUPING(acc.class_code) = 1
             AND GROUPING(sf.aircraft_code) = 0 THEN N'All classes'
        WHEN GROUPING(acc.class_code) = 1
             AND GROUPING(sf.aircraft_code) = 1 THEN N'Total'
        ELSE acc.class_code
    END AS class_code,
    CAST(SUM(CAST(acc.seat_capacity AS DECIMAL(12, 2)) * sff.base_adult_fare)
         AS DECIMAL(14, 2)) AS expected_revenue,
    GROUPING_ID(sf.aircraft_code, f.flight_number, sf.departure_dt, acc.class_code)
        AS grouping_id
FROM dbo.SCHEDULED_FLIGHT AS sf
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
    ON acc.aircraft_code = sf.aircraft_code
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS sff
    ON sff.scheduled_flight_id = sf.scheduled_flight_id
   AND sff.class_code = acc.class_code
WHERE al.airline_code = @airline_code
  AND CAST(sf.departure_dt AS DATE) = @journey_date
GROUP BY ROLLUP (
    (sf.aircraft_code, f.flight_number, sf.departure_dt),
    acc.class_code
)
ORDER BY
    GROUPING(sf.aircraft_code),
    sf.aircraft_code,
    f.flight_number,
    sf.departure_dt,
    GROUPING(acc.class_code),
    acc.class_code;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q1.1 cross-check (independent formulation — no ROLLUP) */
DECLARE @airline_code VARCHAR(3) = 'MDA';
DECLARE @journey_date DATE = '2025-01-01';

SELECT
    sf.aircraft_code,
    f.flight_number,
    sf.departure_dt,
    acc.class_code,
    CAST(acc.seat_capacity * sff.base_adult_fare AS DECIMAL(14, 2)) AS expected_revenue
FROM dbo.SCHEDULED_FLIGHT AS sf
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
    ON acc.aircraft_code = sf.aircraft_code
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS sff
    ON sff.scheduled_flight_id = sf.scheduled_flight_id
   AND sff.class_code = acc.class_code
WHERE al.airline_code = @airline_code
  AND CAST(sf.departure_dt AS DATE) = @journey_date
ORDER BY sf.aircraft_code, f.flight_number, sf.departure_dt, acc.class_code;

SELECT
    CAST(SUM(CAST(acc.seat_capacity AS DECIMAL(12, 2)) * sff.base_adult_fare)
         AS DECIMAL(14, 2)) AS airline_expected_revenue_check
FROM dbo.SCHEDULED_FLIGHT AS sf
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
    ON acc.aircraft_code = sf.aircraft_code
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS sff
    ON sff.scheduled_flight_id = sf.scheduled_flight_id
   AND sff.class_code = acc.class_code
WHERE al.airline_code = @airline_code
  AND CAST(sf.departure_dt AS DATE) = @journey_date;
GO

/*
  Q1.2 — Passenger numbers with reservation status description
  Requirement: Show all passenger numbers with their corresponding descriptions
    of reservation status for a specific airline.
*/
DECLARE @airline_code VARCHAR(3) = 'MDA';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    p.passenger_id,
    p.first_name,
    p.last_name,
    t.status_code,
    rs.status_description,
    COUNT(*) AS ticket_count
FROM dbo.TICKET AS t
INNER JOIN dbo.BOOKING AS b
    ON b.booking_id = t.booking_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = b.airline_id
INNER JOIN dbo.PASSENGER AS p
    ON p.passenger_id = t.passenger_id
INNER JOIN dbo.RESERVATION_STATUS AS rs
    ON rs.status_code = t.status_code
WHERE al.airline_code = @airline_code
GROUP BY
    p.passenger_id,
    p.first_name,
    p.last_name,
    t.status_code,
    rs.status_description
ORDER BY
    p.passenger_id,
    t.status_code;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q1.2 cross-check (COUNT of distinct passenger/status keys) */

DECLARE @airline_code VARCHAR(3) = 'MDA';

SELECT COUNT(*) AS cross_check_row_count
FROM (
    SELECT t.passenger_id, t.status_code
    FROM dbo.TICKET AS t
    INNER JOIN dbo.BOOKING AS b
        ON b.booking_id = t.booking_id
    INNER JOIN dbo.AIRLINE AS al
        ON al.airline_id = b.airline_id
    WHERE al.airline_code = @airline_code
    GROUP BY t.passenger_id, t.status_code
) AS keys;
GO

/*
  Q1.3 — Airline most frequently travelled for a route
  Requirement: Show the name of the airline that has been most frequently
    travelled through by the passengers for specified source and destination
    in a given range of dates.
*/
DECLARE @origin_airport CHAR(3) = 'SIN';
DECLARE @destination_airport CHAR(3) = 'KUL';
DECLARE @date_from DATE = '2025-01-01';
DECLARE @date_to DATE = '2025-12-31';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT TOP (1) WITH TIES
    al.airline_code,
    al.airline_name,
    COUNT(*) AS travelling_ticket_count
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
WHERE t.status_code <> N'CANCELLED'
  AND f.origin_airport_code = @origin_airport
  AND f.destination_airport_code = @destination_airport
  AND CAST(sf.departure_dt AS DATE) BETWEEN @date_from AND @date_to
GROUP BY
    al.airline_code,
    al.airline_name
ORDER BY
    COUNT(*) DESC;

/* Supporting full ranking */
SELECT
    al.airline_code,
    al.airline_name,
    COUNT(*) AS travelling_ticket_count,
    RANK() OVER (ORDER BY COUNT(*) DESC) AS airline_rank
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
WHERE t.status_code <> N'CANCELLED'
  AND f.origin_airport_code = @origin_airport
  AND f.destination_airport_code = @destination_airport
  AND CAST(sf.departure_dt AS DATE) BETWEEN @date_from AND @date_to
GROUP BY
    al.airline_code,
    al.airline_name
ORDER BY
    travelling_ticket_count DESC,
    al.airline_code;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q1.3 cross-check (subquery aggregation then MAX filter) */
DECLARE @origin_airport CHAR(3) = 'SIN';
DECLARE @destination_airport CHAR(3) = 'KUL';
DECLARE @date_from DATE = '2025-01-01';
DECLARE @date_to DATE = '2025-12-31';

;WITH per_airline AS (
    SELECT
        al.airline_code,
        al.airline_name,
        COUNT(*) AS travelling_ticket_count
    FROM dbo.TICKET AS t
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.FLIGHT AS f
        ON f.flight_id = sf.flight_id
    INNER JOIN dbo.AIRLINE AS al
        ON al.airline_id = f.airline_id
    WHERE t.status_code <> N'CANCELLED'
      AND f.origin_airport_code = @origin_airport
      AND f.destination_airport_code = @destination_airport
      AND CAST(sf.departure_dt AS DATE) BETWEEN @date_from AND @date_to
    GROUP BY al.airline_code, al.airline_name
)
SELECT
    pa.airline_code,
    pa.airline_name,
    pa.travelling_ticket_count
FROM per_airline AS pa
WHERE pa.travelling_ticket_count = (SELECT MAX(travelling_ticket_count) FROM per_airline)
ORDER BY pa.airline_code;
GO

/*
  Q1.4 — Age-category counts for a specified flight, 2025
  Requirement: For each age category, the total number of infants, children,
    adults and seniors travelling through a specified flight in a single
    journey operated by a specified airline in year 2025. The result should
    contain both a detailed breakup and a summary for the categories along
    with an overall summary.
*/
DECLARE @airline_code VARCHAR(3) = 'MDA';
DECLARE @flight_number VARCHAR(8) = 'MDA112';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

;WITH months AS (
    SELECT CAST(v.n AS TINYINT) AS travel_month
    FROM (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12)) AS v(n)
),
raw_counts AS (
    SELECT
        CAST(MONTH(sf.departure_dt) AS TINYINT) AS travel_month,
        t.age_category_code,
        COUNT(*) AS ticket_count
    FROM dbo.TICKET AS t
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.FLIGHT AS f
        ON f.flight_id = sf.flight_id
    INNER JOIN dbo.AIRLINE AS al
        ON al.airline_id = f.airline_id
    WHERE t.status_code <> N'CANCELLED'
      AND al.airline_code = @airline_code
      AND f.flight_number = @flight_number
      AND YEAR(sf.departure_dt) = 2025
    GROUP BY
        CAST(MONTH(sf.departure_dt) AS TINYINT),
        t.age_category_code
),
grid AS (
    SELECT
        m.travel_month,
        ac.age_category_code,
        ac.category_name,
        ISNULL(rc.ticket_count, 0) AS ticket_count
    FROM months AS m
    CROSS JOIN dbo.AGE_CATEGORY AS ac
    LEFT JOIN raw_counts AS rc
        ON rc.travel_month = m.travel_month
       AND rc.age_category_code = ac.age_category_code
)

SELECT
    CASE
        WHEN GROUPING(g.travel_month) = 1 THEN N'All months'
        ELSE CAST(g.travel_month AS VARCHAR(2))
    END AS travel_month,
    CASE
        WHEN GROUPING(g.age_category_code) = 1 THEN N'All categories'
        ELSE g.age_category_code
    END AS age_category_code,
    CASE
        WHEN GROUPING(g.age_category_code) = 1 THEN N'All categories'
        ELSE MAX(g.category_name)
    END AS category_name,
    SUM(g.ticket_count) AS passenger_count,
    GROUPING_ID(g.travel_month, g.age_category_code) AS grouping_id,
    CASE GROUPING_ID(g.travel_month, g.age_category_code)
        WHEN 0 THEN N'Month × category detail'
        WHEN 1 THEN N'Month total (all categories)'
        WHEN 2 THEN N'Category total (all months)'
        WHEN 3 THEN N'Overall total'
    END AS row_type
FROM grid AS g
GROUP BY CUBE (g.travel_month, g.age_category_code)
ORDER BY
    GROUPING(g.travel_month),
    g.travel_month,
    GROUPING(g.age_category_code),
    g.age_category_code;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q1.4 cross-check (manual category totals vs CUBE category subtotals) */
DECLARE @airline_code VARCHAR(3) = 'MDA';
DECLARE @flight_number VARCHAR(8) = 'MDA112';

SELECT
    t.age_category_code,
    COUNT(*) AS category_total_check
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
WHERE t.status_code <> N'CANCELLED'
  AND al.airline_code = @airline_code
  AND f.flight_number = @flight_number
  AND YEAR(sf.departure_dt) = 2025
GROUP BY t.age_category_code
ORDER BY t.age_category_code;

SELECT COUNT(*) AS overall_total_check
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
WHERE t.status_code <> N'CANCELLED'
  AND al.airline_code = @airline_code
  AND f.flight_number = @flight_number
  AND YEAR(sf.departure_dt) = 2025;
GO

/*
  Q1.5 — Realised vs expected revenue and load factor per airline per month, 2025
  Business value: Revenue-management view comparing potential (full-capacity
    adult-fare) revenue with money actually collected from travelling tickets,
    plus seat load factor. Window metrics show who leads each month (RANK),
    month-on-month realised change (LAG), and year-to-date realised (running
    SUM) so commercial teams can spot underperforming airline-months.
*/

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

;WITH expected AS (
    SELECT
        f.airline_id,
        CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT) AS year_month,
        SUM(CAST(acc.seat_capacity AS DECIMAL(14, 2)) * sff.base_adult_fare)
            AS expected_revenue,
        SUM(CAST(acc.seat_capacity AS INT)) AS total_seat_capacity
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f
        ON f.flight_id = sf.flight_id
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
        ON acc.aircraft_code = sf.aircraft_code
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS sff
        ON sff.scheduled_flight_id = sf.scheduled_flight_id
       AND sff.class_code = acc.class_code
    WHERE YEAR(sf.departure_dt) = 2025
    GROUP BY
        f.airline_id,
        CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT)
),
realised AS (
    SELECT
        f.airline_id,
        CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT) AS year_month,
        SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge)
            AS realised_revenue,
        SUM(CASE WHEN t.occupies_seat = 1 THEN 1 ELSE 0 END) AS seats_occupied
    FROM dbo.TICKET AS t
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.FLIGHT AS f
        ON f.flight_id = sf.flight_id
    WHERE t.status_code <> N'CANCELLED'
      AND YEAR(sf.departure_dt) = 2025
    GROUP BY
        f.airline_id,
        CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT)
),
combined AS (
    SELECT
        COALESCE(e.airline_id, r.airline_id) AS airline_id,
        COALESCE(e.year_month, r.year_month) AS year_month,
        ISNULL(e.expected_revenue, 0) AS expected_revenue,
        ISNULL(r.realised_revenue, 0) AS realised_revenue,
        ISNULL(e.total_seat_capacity, 0) AS total_seat_capacity,
        ISNULL(r.seats_occupied, 0) AS seats_occupied
    FROM expected AS e
    FULL OUTER JOIN realised AS r
        ON r.airline_id = e.airline_id
       AND r.year_month = e.year_month
)
SELECT
    al.airline_code,
    al.airline_name,
    c.year_month,
    CAST(c.expected_revenue AS DECIMAL(16, 2)) AS expected_revenue,
    CAST(c.realised_revenue AS DECIMAL(16, 2)) AS realised_revenue,
    CAST(c.realised_revenue - c.expected_revenue AS DECIMAL(16, 2))
        AS revenue_gap,
    c.seats_occupied,
    c.total_seat_capacity,
    CAST(
        CASE
            WHEN c.total_seat_capacity = 0 THEN NULL
            ELSE (100.0 * c.seats_occupied) / c.total_seat_capacity
        END AS DECIMAL(6, 2)
    ) AS load_factor_pct,
    RANK() OVER (
        PARTITION BY c.year_month
        ORDER BY c.realised_revenue DESC
    ) AS realised_rank_in_month,
    CAST(
        c.realised_revenue
        - LAG(c.realised_revenue) OVER (
              PARTITION BY al.airline_code
              ORDER BY c.year_month
          )
        AS DECIMAL(16, 2)
    ) AS realised_mom_change,
    CAST(
        SUM(c.realised_revenue) OVER (
            PARTITION BY al.airline_code
            ORDER BY c.year_month
            ROWS UNBOUNDED PRECEDING
        ) AS DECIMAL(16, 2)
    ) AS realised_ytd
FROM combined AS c
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = c.airline_id
ORDER BY
    c.year_month,
    realised_rank_in_month,
    al.airline_code;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* Q1.5 cross-check */
SELECT
    CAST(SUM(CAST(acc.seat_capacity AS DECIMAL(14, 2)) * sff.base_adult_fare)
         AS DECIMAL(16, 2)) AS expected_revenue_2025_check,
    SUM(CAST(acc.seat_capacity AS INT)) AS total_seat_capacity_2025_check
FROM dbo.SCHEDULED_FLIGHT AS sf
INNER JOIN dbo.FLIGHT AS f
    ON f.flight_id = sf.flight_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
    ON acc.aircraft_code = sf.aircraft_code
INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS sff
    ON sff.scheduled_flight_id = sf.scheduled_flight_id
   AND sff.class_code = acc.class_code
WHERE YEAR(sf.departure_dt) = 2025;

SELECT
    CAST(SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge)
         AS DECIMAL(16, 2)) AS realised_revenue_2025_check,
    SUM(CASE WHEN t.occupies_seat = 1 THEN 1 ELSE 0 END) AS seats_occupied_2025_check,
    COUNT(*) AS travelling_tickets_2025
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE t.status_code <> N'CANCELLED'
  AND YEAR(sf.departure_dt) = 2025;

/* Fan-out demonstration (must NOT be used for revenue): */
SELECT
    COUNT(*) AS naive_ticket_x_class_rows,
    (
        SELECT COUNT(*)
        FROM dbo.TICKET AS t2
        INNER JOIN dbo.SCHEDULED_FLIGHT AS sf2
            ON sf2.scheduled_flight_id = t2.scheduled_flight_id
        WHERE t2.status_code <> N'CANCELLED'
          AND YEAR(sf2.departure_dt) = 2025
    ) AS travelling_ticket_rows
FROM dbo.TICKET AS t
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
    ON acc.aircraft_code = sf.aircraft_code
WHERE t.status_code <> N'CANCELLED'
  AND YEAR(sf.departure_dt) = 2025;

;WITH expected AS (
    SELECT
        f.airline_id,
        CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT) AS year_month,
        SUM(CAST(acc.seat_capacity AS DECIMAL(14, 2)) * sff.base_adult_fare)
            AS expected_revenue,
        SUM(CAST(acc.seat_capacity AS INT)) AS total_seat_capacity
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    INNER JOIN dbo.AIRCRAFT_CLASS_CAPACITY AS acc
        ON acc.aircraft_code = sf.aircraft_code
    INNER JOIN dbo.SCHEDULED_FLIGHT_FARE AS sff
        ON sff.scheduled_flight_id = sf.scheduled_flight_id
       AND sff.class_code = acc.class_code
    WHERE YEAR(sf.departure_dt) = 2025
    GROUP BY f.airline_id,
             CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT)
),
realised AS (
    SELECT
        f.airline_id,
        CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT) AS year_month,
        SUM(t.fare_paid + t.um_fee_charged + t.extra_baggage_charge)
            AS realised_revenue,
        SUM(CASE WHEN t.occupies_seat = 1 THEN 1 ELSE 0 END) AS seats_occupied
    FROM dbo.TICKET AS t
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.FLIGHT AS f ON f.flight_id = sf.flight_id
    WHERE t.status_code <> N'CANCELLED'
      AND YEAR(sf.departure_dt) = 2025
    GROUP BY f.airline_id,
             CAST(YEAR(sf.departure_dt) * 100 + MONTH(sf.departure_dt) AS INT)
)
SELECT
    CAST(SUM(e.expected_revenue) AS DECIMAL(16, 2)) AS cte_expected_sum,
    CAST(SUM(r.realised_revenue) AS DECIMAL(16, 2)) AS cte_realised_sum,
    SUM(e.total_seat_capacity) AS cte_capacity_sum,
    SUM(r.seats_occupied) AS cte_seats_sum
FROM expected AS e
FULL OUTER JOIN realised AS r
    ON r.airline_id = e.airline_id
   AND r.year_month = e.year_month;
GO
