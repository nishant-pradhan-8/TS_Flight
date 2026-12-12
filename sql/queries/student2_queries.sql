/*
  TSI_DB — student2_queries.sql
  Assignment queries Q2.1 – Q2.5 (read-only SELECTs only).
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*
  Q2.1 — Flights to a city, shortest duration first
  Requirement: Display the sorted details of flights to a given city code with
    the least duration flight displayed first.
*/
DECLARE @city_code CHAR(3) = 'SIN';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    al.airline_name,
    f.flight_number,
    f.origin_airport_code,
    oc.city_name AS origin_city_name,
    f.destination_airport_code,
    dc.city_name AS destination_city_name,
    CASE
        WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
           = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        THEN CAST(1 AS BIT)
        ELSE CAST(0 AS BIT)
    END AS duration_is_constant,
    CASE
        WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
           = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        THEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        ELSE NULL
    END AS duration_minutes,
    CASE
        WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
           = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        THEN NULL
        ELSE MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
    END AS duration_min_minutes,
    CASE
        WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
           = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        THEN NULL
        ELSE CAST(AVG(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) * 1.0)
                  AS DECIMAL(10, 2))
    END AS duration_avg_minutes,
    CASE
        WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
           = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        THEN NULL
        ELSE MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
    END AS duration_max_minutes,
    /* Sort / display duration: constant value, else average */
    CASE
        WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
           = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        THEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
        ELSE CAST(ROUND(AVG(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) * 1.0), 0)
                  AS INT)
    END AS sort_duration_minutes,
    RIGHT(N'0' + CAST(
        CASE
            WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
               = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
            THEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
            ELSE CAST(ROUND(AVG(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) * 1.0), 0)
                      AS INT)
        END / 60 AS NVARCHAR(10)), 2)
    + N':'
    + RIGHT(N'0' + CAST(
        CASE
            WHEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
               = MAX(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
            THEN MIN(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt))
            ELSE CAST(ROUND(AVG(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) * 1.0), 0)
                      AS INT)
        END % 60 AS NVARCHAR(10)), 2) AS duration_hhmm,
    COUNT(*) AS scheduled_departures
FROM dbo.FLIGHT AS f
INNER JOIN dbo.AIRLINE AS al
    ON al.airline_id = f.airline_id
INNER JOIN dbo.AIRPORT AS da
    ON da.airport_code = f.destination_airport_code
INNER JOIN dbo.CITY AS dc
    ON dc.city_code = da.city_code
INNER JOIN dbo.AIRPORT AS oa
    ON oa.airport_code = f.origin_airport_code
INNER JOIN dbo.CITY AS oc
    ON oc.city_code = oa.city_code
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.flight_id = f.flight_id
WHERE dc.city_code = @city_code
GROUP BY
    al.airline_name,
    f.flight_number,
    f.origin_airport_code,
    oc.city_name,
    f.destination_airport_code,
    dc.city_name
ORDER BY
    sort_duration_minutes ASC,
    f.flight_number ASC;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
  Q2.2 — Non-vegetarian meal types offered on flights
  Requirement: Display the types of non-vegetarian meals offered on flights.
*/
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    m.meal_name,
    COUNT(DISTINCT fm.flight_id) AS flights_offering
FROM dbo.FLIGHT_MEAL AS fm
INNER JOIN dbo.MEAL AS m
    ON m.meal_id = fm.meal_id
WHERE m.meal_category = N'Non-Vegetarian'
GROUP BY
    m.meal_name
ORDER BY
    m.meal_name ASC;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
  Q2.3 — Countries served
  Requirement: Show the names of countries to which TSI provides flight
    reservations. Ensure that duplicate country names are eliminated.
*/
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT DISTINCT
    co.country_name
FROM dbo.FLIGHT AS f
INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.flight_id = f.flight_id
INNER JOIN dbo.AIRPORT AS a
    ON a.airport_code = f.destination_airport_code
INNER JOIN dbo.CITY AS c
    ON c.city_code = a.city_code
INNER JOIN dbo.COUNTRY AS co
    ON co.country_id = c.country_id
ORDER BY
    co.country_name ASC;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
  Q2.4 — Scheduled flights in 2025 per airline, with ROLLUP
  Requirement: For each airline, the total number of flights scheduled in year
    2025. The result should contain both a detailed breakup and a summary for
    flights for each airline along with an overall summary.
*/
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    CASE
        WHEN GROUPING(al.airline_name) = 1 THEN N'Total'
        ELSE al.airline_name
    END AS airline_name,
    CASE
        WHEN GROUPING(al.airline_name) = 1 THEN N'All flights'
        WHEN GROUPING(f.flight_number) = 1 THEN N'All flights'
        ELSE f.flight_number
    END AS flight_number,
    COUNT(sf.scheduled_flight_id) AS scheduled_flights_2025,
    GROUPING_ID(al.airline_name, f.flight_number) AS grouping_id
FROM dbo.AIRLINE AS al
LEFT JOIN dbo.FLIGHT AS f
    ON f.airline_id = al.airline_id
LEFT JOIN dbo.SCHEDULED_FLIGHT AS sf
    ON sf.flight_id = f.flight_id
   AND YEAR(sf.departure_dt) = 2025
GROUP BY ROLLUP (al.airline_name, f.flight_number)
ORDER BY
    GROUPING(al.airline_name),
    al.airline_name,
    GROUPING(f.flight_number),
    f.flight_number;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
  Q2.5 — Meal demand by meal-service band (additional business query)
  Business value: Catering and menu planning — for each duration-based meal
    service band (REFRESHMENT / SINGLE_MEAL / MULTI_MEAL), quantify travelling
    passenger volume, meal-request take-up, category mix (Vegetarian /
    Non-Vegetarian / child meal), rank meals inside the band, and compare how
    many distinct meals are offered on that band’s flights versus how many are
    actually requested. Helps planners stock the right menus per haul length.
*/
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

;WITH sf_band AS (
    SELECT
        sf.scheduled_flight_id,
        sf.flight_id,
        msl.service_level_code,
        msl.level_name,
        DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) AS duration_minutes
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.MEAL_SERVICE_LEVEL AS msl
        ON DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) >= msl.min_duration_min
       AND (
            msl.max_duration_min IS NULL
            OR DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) < msl.max_duration_min
       )
),
band_ticket_stats AS (
    SELECT
        sb.service_level_code,
        sb.level_name,
        COUNT(*) AS travelling_tickets,
        SUM(CASE WHEN t.meal_id IS NOT NULL THEN 1 ELSE 0 END) AS tickets_with_meal_request
    FROM dbo.TICKET AS t
    INNER JOIN sf_band AS sb
        ON sb.scheduled_flight_id = t.scheduled_flight_id
    WHERE t.status_code <> N'CANCELLED'
    GROUP BY
        sb.service_level_code,
        sb.level_name
),
band_offered AS (
    SELECT
        sb.service_level_code,
        COUNT(DISTINCT fm.meal_id) AS distinct_meals_offered
    FROM sf_band AS sb
    INNER JOIN dbo.FLIGHT_MEAL AS fm
        ON fm.flight_id = sb.flight_id
    GROUP BY
        sb.service_level_code
),
band_requested_meals AS (
    SELECT
        sb.service_level_code,
        m.meal_id,
        m.meal_name,
        m.meal_category,
        m.is_child_meal,
        COUNT(*) AS request_count
    FROM dbo.TICKET AS t
    INNER JOIN sf_band AS sb
        ON sb.scheduled_flight_id = t.scheduled_flight_id
    INNER JOIN dbo.MEAL AS m
        ON m.meal_id = t.meal_id
    WHERE t.status_code <> N'CANCELLED'
      AND t.meal_id IS NOT NULL
    GROUP BY
        sb.service_level_code,
        m.meal_id,
        m.meal_name,
        m.meal_category,
        m.is_child_meal
),
band_requested_distinct AS (
    SELECT
        service_level_code,
        COUNT(DISTINCT meal_id) AS distinct_meals_requested
    FROM band_requested_meals
    GROUP BY
        service_level_code
)
SELECT
    bts.service_level_code,
    bts.level_name,
    bts.travelling_tickets,
    bts.tickets_with_meal_request,
    CAST(
        100.0 * bts.tickets_with_meal_request / NULLIF(bts.travelling_tickets, 0)
        AS DECIMAL(6, 2)
    ) AS meal_request_share_pct,
    ISNULL(bo.distinct_meals_offered, 0) AS distinct_meals_offered_on_band_flights,
    ISNULL(brd.distinct_meals_requested, 0) AS distinct_meals_requested_in_band,
    brm.meal_name,
    brm.meal_category,
    CASE WHEN brm.is_child_meal = 1 THEN N'Yes' ELSE N'No' END AS is_child_meal,
    brm.request_count,
    CAST(
        100.0 * brm.request_count
            / NULLIF(SUM(brm.request_count) OVER (PARTITION BY bts.service_level_code), 0)
        AS DECIMAL(6, 2)
    ) AS meal_share_within_band_pct,
    RANK() OVER (
        PARTITION BY bts.service_level_code
        ORDER BY brm.request_count DESC, brm.meal_name ASC
    ) AS meal_rank_within_band
FROM band_ticket_stats AS bts
LEFT JOIN band_offered AS bo
    ON bo.service_level_code = bts.service_level_code
LEFT JOIN band_requested_distinct AS brd
    ON brd.service_level_code = bts.service_level_code
LEFT JOIN band_requested_meals AS brm
    ON brm.service_level_code = bts.service_level_code
ORDER BY
    CASE bts.service_level_code
        WHEN N'REFRESHMENT' THEN 1
        WHEN N'SINGLE_MEAL' THEN 2
        WHEN N'MULTI_MEAL' THEN 3
        ELSE 4
    END,
    meal_rank_within_band,
    brm.meal_name;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO
