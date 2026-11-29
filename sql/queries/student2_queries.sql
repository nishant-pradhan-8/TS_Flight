/*
================================================================================
  TSI_DB — student2_queries.sql
  Assignment queries Q2.1 – Q2.5 (read-only SELECTs only).
  Project as-of date: 2026-11-24. Currency: SGD.
  Shared definitions:
    - Travel date = SCHEDULED_FLIGHT.departure_dt of TICKET.scheduled_flight_id
    - Travelling = TICKET.status_code <> 'CANCELLED'
    - Booking airline = BOOKING.airline_id
    - Duration = DATEDIFF(MINUTE, departure_dt, arrival_dt)
    - Meal service level = match duration to MEAL_SERVICE_LEVEL
      [min_duration_min, max_duration_min) with NULL max = open-ended
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*==============================================================================
  Q2.1 — Flights to a city, shortest duration first
  Requirement: Display the sorted details of flights to a given city code with
    the least duration flight displayed first.
  Interpretation: One row per recurring FLIGHT whose destination airport’s city
    matches @city_code. Duration is derived from each SCHEDULED_FLIGHT instance.
    Profile check: every flight in TSI_DB has a CONSTANT duration across its
    scheduled departures (MIN = MAX). The query still detects variance: when
    constant it exposes a single duration; when variable it exposes MIN / AVG /
    MAX and sorts by the average. Sort key = sort_duration_min ASC, then
    flight_number.
  Parameters (verified):
    @city_code = 'SIN'  -- 28 destination flights, many different durations
  How to explain this query:
    1. Join FLIGHT → destination AIRPORT/CITY (filter) and origin AIRPORT/CITY.
    2. Aggregate SCHEDULED_FLIGHT durations per flight (MIN/AVG/MAX + count).
    3. duration_is_constant = 1 when MIN = MAX; otherwise variable columns fill.
    4. sort_duration_min is AVG when variable, else the constant minutes.
    5. hh:mm comes from that sort duration so the list reads shortest-first.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=28, elapsed=8 ms, logical reads=3363
    (SCHEDULED_FLIGHT 3067 + AIRPORT 180 + CITY 58 + AIRLINE 56 + FLIGHT 2)
    Cross-check: PASS (subquery COUNT=28; shortest avg=70, longest avg=780)
==============================================================================*/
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

/*------------------------------------------------------------------------------
  Q2.1 cross-check (subquery durations then outer ORDER BY)
------------------------------------------------------------------------------*/
DECLARE @city_code CHAR(3) = 'SIN';

;WITH per_flight AS (
    SELECT
        f.flight_id,
        al.airline_name,
        f.flight_number,
        AVG(DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) * 1.0) AS avg_duration,
        COUNT(*) AS scheduled_departures
    FROM dbo.FLIGHT AS f
    INNER JOIN dbo.AIRLINE AS al
        ON al.airline_id = f.airline_id
    INNER JOIN dbo.AIRPORT AS da
        ON da.airport_code = f.destination_airport_code
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.flight_id = f.flight_id
    WHERE da.city_code = @city_code
    GROUP BY f.flight_id, al.airline_name, f.flight_number
)
SELECT
    COUNT(*) AS cross_check_row_count,
    MIN(avg_duration) AS shortest_avg_duration,
    MAX(avg_duration) AS longest_avg_duration
FROM per_flight;
GO


/*==============================================================================
  Q2.2 — Non-vegetarian meal types offered on flights
  Requirement: Display the types of non-vegetarian meals offered on flights.
  Interpretation: Distinct MEAL rows linked via FLIGHT_MEAL where
    meal_category = 'Non-Vegetarian', with the count of distinct flights that
    offer each meal. Sorted by meal_name.
  Parameters: none
  How to explain this query:
    1. FLIGHT_MEAL is the offer catalogue (meals on the recurring FLIGHT).
    2. Restrict MEAL to Non-Vegetarian (includes child non-veg meals).
    3. GROUP BY meal_name so each type appears once with a flight count.
    4. Alphabetical ORDER BY meal_name for a stable catalogue listing.
    5. Unused non-veg meals with no FLIGHT_MEAL link do not appear (not offered).
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=6, elapsed=0 ms (CPU=1 ms), logical reads=44
    (MEAL 30 + FLIGHT_MEAL 14)
    Cross-check: PASS (EXISTS/DISTINCT count=6; per-meal flight counts match)
==============================================================================*/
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

/*------------------------------------------------------------------------------
  Q2.2 cross-check (EXISTS / DISTINCT meal list + separate COUNT)
------------------------------------------------------------------------------*/
SELECT COUNT(*) AS cross_check_distinct_nonveg_meals
FROM (
    SELECT DISTINCT m.meal_name
    FROM dbo.MEAL AS m
    WHERE m.meal_category = N'Non-Vegetarian'
      AND EXISTS (
          SELECT 1
          FROM dbo.FLIGHT_MEAL AS fm
          WHERE fm.meal_id = m.meal_id
      )
) AS offered;

SELECT
    m.meal_name,
    (SELECT COUNT(DISTINCT fm2.flight_id)
     FROM dbo.FLIGHT_MEAL AS fm2
     WHERE fm2.meal_id = m.meal_id) AS flights_offering_check
FROM dbo.MEAL AS m
WHERE m.meal_category = N'Non-Vegetarian'
  AND EXISTS (
      SELECT 1 FROM dbo.FLIGHT_MEAL AS fm WHERE fm.meal_id = m.meal_id
  )
ORDER BY m.meal_name;
GO


/*==============================================================================
  Q2.3 — Countries served
  Requirement: Show the names of countries to which TSI provides flight
    reservations. Ensure that duplicate country names are eliminated.
  Interpretation: Distinct country_name of destination airports on FLIGHTs that
    have at least one SCHEDULED_FLIGHT. Alphabetical sort.
  Parameters: none
  How to explain this query:
    1. Start from FLIGHT destinations that actually have schedule rows.
    2. Walk AIRPORT → CITY → COUNTRY to the destination country name.
    3. DISTINCT (or GROUP BY) removes repeated country names across routes.
    4. Alphabetical ORDER BY makes the served-country list easy to scan.
    5. Origin-only countries that are never a destination are excluded.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=10, elapsed=1 ms, logical reads=237
    (SCHEDULED_FLIGHT 157 + FLIGHT 30 + AIRPORT 28 + CITY 20 + COUNTRY 2)
    Cross-check: PASS (GROUP BY same 10 names; EXCEPT both ways = 0 rows)
==============================================================================*/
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

/*------------------------------------------------------------------------------
  Q2.3 cross-check A (GROUP BY) and B (EXCEPT both ways → empty)
------------------------------------------------------------------------------*/
SELECT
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
GROUP BY
    co.country_name
ORDER BY
    co.country_name ASC;

;WITH distinct_form AS (
    SELECT DISTINCT co.country_name
    FROM dbo.FLIGHT AS f
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.flight_id = f.flight_id
    INNER JOIN dbo.AIRPORT AS a
        ON a.airport_code = f.destination_airport_code
    INNER JOIN dbo.CITY AS c
        ON c.city_code = a.city_code
    INNER JOIN dbo.COUNTRY AS co
        ON co.country_id = c.country_id
),
group_form AS (
    SELECT co.country_name
    FROM dbo.FLIGHT AS f
    INNER JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.flight_id = f.flight_id
    INNER JOIN dbo.AIRPORT AS a
        ON a.airport_code = f.destination_airport_code
    INNER JOIN dbo.CITY AS c
        ON c.city_code = a.city_code
    INNER JOIN dbo.COUNTRY AS co
        ON co.country_id = c.country_id
    GROUP BY co.country_name
)
SELECT
    (SELECT COUNT(*) FROM (
        SELECT country_name FROM distinct_form
        EXCEPT
        SELECT country_name FROM group_form
    ) AS d_minus_g) AS distinct_except_group_rows,
    (SELECT COUNT(*) FROM (
        SELECT country_name FROM group_form
        EXCEPT
        SELECT country_name FROM distinct_form
    ) AS g_minus_d) AS group_except_distinct_rows;
GO


/*==============================================================================
  Q2.4 — Scheduled flights in 2025 per airline, with ROLLUP
  Requirement: For each airline, the total number of flights scheduled in year
    2025. The result should contain both a detailed breakup and a summary for
    flights for each airline along with an overall summary.
  Interpretation: Count SCHEDULED_FLIGHT rows with YEAR(departure_dt) = 2025.
    GROUP BY ROLLUP(airline_name, flight_number) → per-flight detail, per-
    airline subtotals, grand total. Readable labels via GROUPING(). LEFT JOIN
    from AIRLINE with the year filter in the ON clause so an airline with no
    2025 schedules still appears (scheduled_count = 0 at the airline level).
  Parameters: none (year fixed at 2025 by the requirement)
  How to explain this query:
    1. Start from every AIRLINE so zero-activity carriers are not dropped.
    2. Attach FLIGHT then SCHEDULED_FLIGHT only when departure year = 2025.
    3. ROLLUP expands to flight detail, airline totals, and a grand total.
    4. GROUPING() replaces NULL rollup markers with 'All flights' / 'Total'.
    5. Grand total must equal a plain COUNT(*) of 2025 scheduled flights.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=68, elapsed=2 ms, logical reads=169
    (SCHEDULED_FLIGHT 157 + FLIGHT 10 + AIRLINE 2)
    Cross-check: PASS (ROLLUP grand total 1064 = plain COUNT(*) of 2025 SF)
==============================================================================*/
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

/*------------------------------------------------------------------------------
  Q2.4 cross-check (plain COUNT(*) of 2025 SF vs ROLLUP grand total)
------------------------------------------------------------------------------*/
SELECT COUNT(*) AS plain_count_2025
FROM dbo.SCHEDULED_FLIGHT AS sf
WHERE YEAR(sf.departure_dt) = 2025;

;WITH rollup_rows AS (
    SELECT
        GROUPING_ID(al.airline_name, f.flight_number) AS grouping_id,
        COUNT(sf.scheduled_flight_id) AS scheduled_flights_2025
    FROM dbo.AIRLINE AS al
    LEFT JOIN dbo.FLIGHT AS f
        ON f.airline_id = al.airline_id
    LEFT JOIN dbo.SCHEDULED_FLIGHT AS sf
        ON sf.flight_id = f.flight_id
       AND YEAR(sf.departure_dt) = 2025
    GROUP BY ROLLUP (al.airline_name, f.flight_number)
)
SELECT
    scheduled_flights_2025 AS rollup_grand_total
FROM rollup_rows
WHERE grouping_id = 3;  -- both airline_name and flight_number grouped
GO


/*==============================================================================
  Q2.5 — Meal demand by meal-service band (additional business query)
  Business value: Catering and menu planning — for each duration-based meal
    service band (REFRESHMENT / SINGLE_MEAL / MULTI_MEAL), quantify travelling
    passenger volume, meal-request take-up, category mix (Vegetarian /
    Non-Vegetarian / child meal), rank meals inside the band, and compare how
    many distinct meals are offered on that band’s flights versus how many are
    actually requested. Helps planners stock the right menus per haul length.
  Interpretation:
    - Derive each SCHEDULED_FLIGHT’s service level by matching duration to
      MEAL_SERVICE_LEVEL ranges [min, max).
    - Travelling tickets = status_code <> 'CANCELLED' on that SF.
    - Requested meal = TICKET.meal_id IS NOT NULL; child meal = MEAL.is_child_meal.
    - Offered meals = distinct MEAL on FLIGHT_MEAL for flights that have at
      least one SF in the band.
    - Window: SUM() OVER (PARTITION BY band) for %-share; RANK within band.
  Parameters: none
  How to explain this query:
    1. CTE sf_band tags every scheduled flight with its meal-service band.
    2. Band ticket stats count travelling pax and how many requested a meal.
    3. Requested meals are aggregated per (band, meal) with category flags.
    4. Window SUM/RANK give each meal’s share and rank inside its band.
    5. Offered-vs-requested distinct counts highlight unused catalogue items.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=19, elapsed=794 ms, logical reads=8674
    (TICKET 8424 + Worktable 116 + SCHEDULED_FLIGHT 120 + MEAL_SERVICE_LEVEL 8
     + MEAL 4 + FLIGHT_MEAL 2)
    Cross-check: PASS (band travelling/with_meal match independent aggregate;
      overall distinct meals requested = 12)
  Data note: 12 distinct meals requested (≥4); unused catalogue meals stay
    off FLIGHT_MEAL / ticket requests by design.
==============================================================================*/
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

/*------------------------------------------------------------------------------
  Q2.5 cross-check (independent band travelling counts + requested totals)
------------------------------------------------------------------------------*/
;WITH sf_band AS (
    SELECT
        sf.scheduled_flight_id,
        msl.service_level_code
    FROM dbo.SCHEDULED_FLIGHT AS sf
    INNER JOIN dbo.MEAL_SERVICE_LEVEL AS msl
        ON DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) >= msl.min_duration_min
       AND (
            msl.max_duration_min IS NULL
            OR DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) < msl.max_duration_min
       )
)
SELECT
    sb.service_level_code,
    COUNT(*) AS travelling_tickets_check,
    SUM(CASE WHEN t.meal_id IS NOT NULL THEN 1 ELSE 0 END) AS with_meal_check,
    COUNT(DISTINCT t.meal_id) AS distinct_requested_check
FROM dbo.TICKET AS t
INNER JOIN sf_band AS sb
    ON sb.scheduled_flight_id = t.scheduled_flight_id
WHERE t.status_code <> N'CANCELLED'
GROUP BY
    sb.service_level_code
ORDER BY
    sb.service_level_code;

SELECT COUNT(DISTINCT meal_id) AS overall_distinct_meals_requested
FROM dbo.TICKET
WHERE status_code <> N'CANCELLED'
  AND meal_id IS NOT NULL;
GO
