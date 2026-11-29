/*
================================================================================
  TSI_DB — student1_queries.sql
  Assignment queries Q1.1 – Q1.5 (read-only SELECTs only).
  Project as-of date: 2026-11-24. Currency: SGD.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/*==============================================================================
  Q1.1 — Expected revenue per class and per aircraft
  Requirement: Show aircraft code, class code, and expected revenue for each
    class code, along with the total revenue of each aircraft for a given
    airline in a single journey.
  Interpretation: A "single journey" = one SCHEDULED_FLIGHT. Expected revenue
    of a class on that journey = AIRCRAFT_CLASS_CAPACITY.seat_capacity
    × SCHEDULED_FLIGHT_FARE.base_adult_fare (full capacity at adult base fare).
    Filter to one airline and one departure date. Keep journeys separate when
    the same aircraft appears more than once. Include only classes that have
    both capacity and a fare. ROLLUP produces class detail, per-journey
    (aircraft) totals, and an airline grand total.
  Parameters (verified):
    @airline_code = 'MDA'
    @journey_date = '2025-01-01'  -- MDA112 on MDA-B787 with F/B/E
  How to explain this query:
    1. Restrict SCHEDULED_FLIGHT to the airline's flights departing on @journey_date.
    2. Join capacity and fare on (aircraft_code, class_code) / scheduled_flight_id
       so only classes with both seat capacity and a published fare remain.
    3. expected_revenue = seat_capacity × base_adult_fare (potential, not booked).
    4. ROLLUP on the journey composite then class_code yields detail rows, one
       total per journey/aircraft, and one airline grand total; GROUPING()
       replaces NULL labels with readable text.
    5. Data note: generation schedules at most one SF per airline per calendar
       day, so the sample date shows a single clear journey.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=5, elapsed=13 ms, logical reads=54
    (AIRLINE 10 + AIRCRAFT_CLASS_CAPACITY 10 + FLIGHT 10
     + SCHEDULED_FLIGHT_FARE 6 + SCHEDULED_FLIGHT 18)
    Cross-check: PASS (independent SUM of capacity×fare = 30598.12 matched ROLLUP)
==============================================================================*/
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
    CAST(SUM(CAST(acc.seat_capacity AS DECIMAL(12, 2)) sf.scheduled_flight_id,
                                                       sf.flight_id,
                                                       sf.aircraft_code,
                                                       sf.departure_dt,
                                                       sf.arrival_dt,
                                                       f.flight_id,
                                                       f.airline_id,
                                                       f.flight_number,
                                                       f.origin_airport_code,
                                                       f.destination_airport_code,
                                                       al.airline_id,
                                                       al.airline_code,
                                                       al.airline_name,
                                                       al.max_pax_per_booking,
                                                       al.child_fare_pct,
                                                       al.senior_fare_pct,
                                                       al.infant_lap_fare_pct,
                                                       al.offers_um_service,
                                                       al.um_fee,
                                                       al.offers_wheelchair,
                                                       al.extra_baggage_price_per_kg,
                                                       acc.aircraft_code,
                                                       acc.class_code,
                                                       acc.seat_capacity,
                                                       sff.scheduled_flight_id,
                                                       sff.class_code,
                                                       sff.base_adult_fare sff.base_adult_fare)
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

/*------------------------------------------------------------------------------
  Q1.1 cross-check (independent formulation — no ROLLUP)
  Expect: class rows match; SUM of class expected_revenue = journey total.
------------------------------------------------------------------------------*/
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


/*==============================================================================
  Q1.2 — Passenger numbers with reservation status description
  Requirement: Show all passenger numbers with their corresponding descriptions
    of reservation status for a specific airline.
  Interpretation: One row per distinct (passenger_id, status_code) for tickets
    booked with the airline (TICKET → BOOKING.airline_id → AIRLINE), joined to
    RESERVATION_STATUS for the description. Include passenger name and the
    number of tickets in that status. No TOP truncation.
  Parameters (verified):
    @airline_code = 'MDA'  -- yields thousands of passenger/status rows
  How to explain this query:
    1. Tickets are scoped to the airline via BOOKING.airline_id (one airline
       per booking).
    2. Join PASSENGER for the name and RESERVATION_STATUS for the description.
    3. GROUP BY passenger + status so a passenger with both CONFIRMED and
       CANCELLED tickets appears on two rows.
    4. ticket_count is the number of tickets for that passenger in that status.
    5. Ordered by passenger_id, status_code for a deterministic listing.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=7993, elapsed=80 ms, logical reads=1082
    (PASSENGER 129 + TICKET 936 + BOOKING 13 + AIRLINE 2
     + RESERVATION_STATUS 2)
    Cross-check: PASS (COUNT of grouped keys via subquery = 7993)
==============================================================================*/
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

/*------------------------------------------------------------------------------
  Q1.2 cross-check (COUNT of distinct passenger/status keys)
------------------------------------------------------------------------------*/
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


/*==============================================================================
  Q1.3 — Airline most frequently travelled for a route
  Requirement: Show the name of the airline that has been most frequently
    travelled through by the passengers for specified source and destination
    in a given range of dates.
  Interpretation: Count travelling tickets (status_code <> 'CANCELLED') whose
    CURRENT scheduled flight departs in [@date_from, @date_to] on the given
    origin→destination route. Airline comes from the flight (FLIGHT.airline_id).
    Return the airline(s) with the highest count; ties via TOP (1) WITH TIES.
    Supporting SELECT shows the full RANK of all airlines on that route.
  Parameters (verified — route served by 3 airlines):
    @origin_airport      = 'SIN'
    @destination_airport = 'KUL'
    @date_from           = '2025-01-01'
    @date_to             = '2025-12-31'
    Expected ranking: MDA (856) > CSK (702) > HBJ (579)
  How to explain this query:
    1. Travel date = SCHEDULED_FLIGHT.departure_dt of the ticket's current SF.
    2. Filter travelling tickets on the route and date window.
    3. Aggregate ticket counts per airline; TOP 1 WITH TIES keeps joint winners.
    4. Supporting query uses RANK() OVER (ORDER BY ticket_count DESC) so the
       winner can be justified against every competitor on the route.
    5. SIN→KUL in 2025 is served by MDA, CSK and HBJ (clear multi-carrier case).
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    winner rows=1, elapsed=10 ms, logical reads=7044
    (TICKET 7029 + SCHEDULED_FLIGHT 7 + AIRLINE 6 + FLIGHT 2)
    ranking rows=3, elapsed=7 ms, logical reads=7044 (same shape)
    Cross-check: PASS (MAX-filter subquery also returns MDA / 856)
==============================================================================*/
DECLARE @origin_airport CHAR(3) = 'SIN';
DECLARE @destination_airport CHAR(3) = 'KUL';
DECLARE @date_from DATE = '2025-01-01';
DECLARE @date_to DATE = '2025-12-31';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

/* Winner (ties retained) */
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

/*------------------------------------------------------------------------------
  Q1.3 cross-check (subquery aggregation then MAX filter)
------------------------------------------------------------------------------*/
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


/*==============================================================================
  Q1.4 — Age-category counts for a specified flight, 2025
  Requirement: For each age category, the total number of infants, children,
    adults and seniors travelling through a specified flight in a single
    journey operated by a specified airline in year 2025. The result should
    contain both a detailed breakup and a summary for the categories along
    with an overall summary.
  Interpretation: Count travelling tickets on all 2025 scheduled instances of
    (@airline_code, @flight_number). Travel month = MONTH(SF.departure_dt).
    Build a full month × AGE_CATEGORY grid (CROSS JOIN) so zero counts appear,
    then GROUP BY CUBE(month, age category) for: month×category detail,
    category totals across the year, month totals, and overall total.
    Subtotal labels via GROUPING_ID.
  Parameters (verified — all four categories present in 2025):
    @airline_code  = 'MDA'
    @flight_number = 'MDA112'
  How to explain this query:
    1. Restrict to travelling tickets on the named flight's 2025 departures.
    2. Pre-aggregate counts by month and age_category_code.
    3. CROSS JOIN months 1–12 with AGE_CATEGORY, LEFT JOIN counts → zeros kept.
    4. CUBE expands to detail, category-year totals, month totals, and grand
       total; GROUPING_ID drives readable row_type / labels.
    5. MDA112 was chosen because it carries INF/CHD/ADT/SNR in 2025.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=65, elapsed=17 ms, logical reads=2993
    (Worktable 101 + AGE_CATEGORY 2 + TICKET 2884 + SCHEDULED_FLIGHT 2
     + FLIGHT 2 + AIRLINE 2)
    Cross-check: PASS (ADT 639, CHD 92, INF 23, SNR 132; overall 886)
==============================================================================*/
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

/*------------------------------------------------------------------------------
  Q1.4 cross-check (manual category totals vs CUBE category subtotals)
------------------------------------------------------------------------------*/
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


/*==============================================================================
  Q1.5 — Realised vs expected revenue and load factor per airline per month, 2025
  Business value: Revenue-management view comparing potential (full-capacity
    adult-fare) revenue with money actually collected from travelling tickets,
    plus seat load factor. Window metrics show who leads each month (RANK),
    month-on-month realised change (LAG), and year-to-date realised (running
    SUM) so commercial teams can spot underperforming airline-months.
  Interpretation:
    - expected_revenue = Σ (seat_capacity × base_adult_fare) over each airline's
      2025 scheduled flights and classes.
    - realised_revenue = Σ (fare_paid + um_fee_charged + extra_baggage_charge)
      for travelling tickets on those flights (status <> CANCELLED).
    - load_factor = seat-occupying travelling tickets / total seat capacity of
      the airline's 2025 flights that month (lap infants excluded via
      occupies_seat = 0).
    Expected and realised are aggregated in separate CTEs keyed by
    (airline_id, year_month) so joins cannot fan out / double-count.
  Parameters: none (full 2025). Optional filter could be added later.
  How to explain this query:
    1. CTE expected: one row per SF×class → sum capacity×fare and capacity by
       airline-month (no ticket join, so no fan-out).
    2. CTE realised: travelling tickets only → sum charges and seat-occupying
       pax by airline-month (no capacity join).
    3. FULL OUTER JOIN on airline-month covers months with flights but no
       tickets (or vice versa).
    4. RANK() ranks airlines within each month by realised revenue; LAG()
       shows MoM realised change per airline; SUM() OVER gives YTD realised.
    5. Cross-check compares CTE sums to independent single-aggregate queries.
  Baseline (SET STATISTICS IO, TIME ON; measured against TSI_DB):
    rows=60, elapsed=112 ms, logical reads=1144
    (SCHEDULED_FLIGHT_FARE 23 + SCHEDULED_FLIGHT 177 + FLIGHT 4
     + AIRCRAFT_CLASS_CAPACITY 2 + TICKET 936 + AIRLINE 2)
    Cross-check: PASS
      expected 37,820,240.14 / realised 9,315,217.28 /
      capacity 173,382 / seats 44,888 matched independent aggregates;
      naive ticket×class join = 102,991 rows vs 45,769 travelling tickets
      (fan-out avoided by separate CTEs)
==============================================================================*/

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

/*------------------------------------------------------------------------------
  Q1.5 cross-check
  1) Independent expected / realised / capacity / seats totals for 2025.
  2) Fan-out probe: ticket×capacity join row count must exceed ticket count
     if naively joined — we avoid that by separate CTEs; compare CTE sums to
     the independent aggregates.
------------------------------------------------------------------------------*/
SELECT
    CAST(SUM(CAST(acc.seat_capacity AS DECIMAL(14, 2)) sf.scheduled_flight_id,
                                                       sf.flight_id,
                                                       sf.aircraft_code,
                                                       sf.departure_dt,
                                                       sf.arrival_dt,
                                                       f.flight_id,
                                                       f.airline_id,
                                                       f.flight_number,
                                                       f.origin_airport_code,
                                                       f.destination_airport_code,
                                                       acc.aircraft_code,
                                                       acc.class_code,
                                                       acc.seat_capacity,
                                                       sff.scheduled_flight_id,
                                                       sff.class_code,
                                                       sff.base_adult_fare sff.base_adult_fare)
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
