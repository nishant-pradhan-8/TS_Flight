/*
================================================================================
  TSI_DB — 07c_meal_requests.sql
  Re-runnable patch: rewrite TICKET.meal_id for bulk bookings only (booking_ref
  LIKE 'BK%'). Scenario bookings (SC-%) are snapshotted and left untouched.
  No schema changes; no other columns/tables updated.

  Deterministic: hash arithmetic on ticket_id (no NEWID / unseeded RAND).
  R10: meal must be on the ticket's CURRENT flight; child meals only ages 2–11
  (age as of original_departure_dt); infants (<2) get NULL; if no eligible meal
  is offered, meal_id stays NULL.
================================================================================
*/
USE TSI_DB;
GO
SET NOCOUNT ON;
GO

PRINT N'07c_meal_requests.sql: starting meal-request rebalance for BK% tickets...';
GO

/*--------------------------------------------------------------------------
  Snapshot SC-% meal_ids so we can prove they were not changed.
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#SC_MealSnapshot') IS NOT NULL DROP TABLE #SC_MealSnapshot;
SELECT t.ticket_id, t.meal_id
INTO #SC_MealSnapshot
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
WHERE b.booking_ref LIKE N'SC-%';

DECLARE @sc_snap_cnt INT = (SELECT COUNT(*) FROM #SC_MealSnapshot);
PRINT CONCAT(N'  SC-% ticket snapshot rows: ', @sc_snap_cnt);
GO

/*--------------------------------------------------------------------------
  How often a meal is offered (for mild inverse-frequency skew).
  Unused sampler meals are never on FLIGHT_MEAL — leave them at 0 requests.
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#MealOfferCnt') IS NOT NULL DROP TABLE #MealOfferCnt;
SELECT fm.meal_id, COUNT(*) AS offer_cnt
INTO #MealOfferCnt
FROM dbo.FLIGHT_MEAL fm
GROUP BY fm.meal_id;
GO

/*--------------------------------------------------------------------------
  Per-ticket context for bulk tickets only.
  h1 → request vs NULL by service band
  h2 → veg vs non-veg when both categories are eligible
  h3 → weighted pick among eligible meals in the chosen category
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#BulkTicket') IS NOT NULL DROP TABLE #BulkTicket;
SELECT
    t.ticket_id,
    sf.flight_id,
    a.age,
    msl.service_level_code,
    /* LCG-style deterministic hashes from ticket_id */
    ABS(CONVERT(BIGINT, t.ticket_id) * CONVERT(BIGINT, 1103515245) + 12345) % 1000 AS h1,
    ABS(CONVERT(BIGINT, t.ticket_id) * CONVERT(BIGINT, 1664525) + 1013904223) % 1000 AS h2,
    ABS(CONVERT(BIGINT, t.ticket_id) * CONVERT(BIGINT, 214013) + 2531011) % 1000000 AS h3,
    CASE
        WHEN EXISTS (
            SELECT 1
            FROM dbo.FLIGHT_MEAL fm
            INNER JOIN dbo.MEAL m ON m.meal_id = fm.meal_id
            WHERE fm.flight_id = sf.flight_id AND m.is_child_meal = 1
        ) THEN 1 ELSE 0
    END AS has_child_meal
INTO #BulkTicket
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age,
           DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) AS dur_min
) a
INNER JOIN dbo.MEAL_SERVICE_LEVEL msl
    ON a.dur_min >= msl.min_duration_min
   AND (msl.max_duration_min IS NULL OR a.dur_min < msl.max_duration_min)
WHERE b.booking_ref LIKE N'BK%';

CREATE CLUSTERED INDEX CX_BulkTicket ON #BulkTicket (ticket_id);
GO

/*--------------------------------------------------------------------------
  Request thresholds (per 1000): REFRESHMENT < SINGLE_MEAL < MULTI_MEAL.
  Overall target ~35–45% of tickets with a meal.
    REFRESHMENT 280/1000 ≈ 28%
    SINGLE_MEAL 400/1000 ≈ 40%
    MULTI_MEAL  520/1000 ≈ 52%
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#WantMeal') IS NOT NULL DROP TABLE #WantMeal;
SELECT
    bt.*,
    CASE
        WHEN bt.age < 2 THEN 0
        WHEN bt.service_level_code = N'REFRESHMENT' AND bt.h1 < 280 THEN 1
        WHEN bt.service_level_code = N'SINGLE_MEAL' AND bt.h1 < 400 THEN 1
        WHEN bt.service_level_code = N'MULTI_MEAL'  AND bt.h1 < 520 THEN 1
        ELSE 0
    END AS wants_meal
INTO #WantMeal
FROM #BulkTicket bt;

CREATE CLUSTERED INDEX CX_WantMeal ON #WantMeal (ticket_id);
GO

/*--------------------------------------------------------------------------
  Eligible meals per wanting ticket (R10 age + offered on current flight).
  Ages 2–11: child meals when offered, else regular non-child.
  Ages 12+: non-child only.
  Never assign Unused* (not offered; also excluded by name guard).
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#Eligible') IS NOT NULL DROP TABLE #Eligible;
SELECT
    w.ticket_id,
    w.h2,
    w.h3,
    m.meal_id,
    m.meal_category,
    m.is_child_meal,
    oc.offer_cnt,
    /* Inverse-frequency weight → mild skew away from ubiquitous meals */
    CASE WHEN oc.offer_cnt < 1 THEN 1 ELSE (10000 / oc.offer_cnt) END AS wgt
INTO #Eligible
FROM #WantMeal w
INNER JOIN dbo.FLIGHT_MEAL fm ON fm.flight_id = w.flight_id
INNER JOIN dbo.MEAL m ON m.meal_id = fm.meal_id
INNER JOIN #MealOfferCnt oc ON oc.meal_id = m.meal_id
WHERE w.wants_meal = 1
  AND m.meal_name NOT LIKE N'Unused%'
  AND (
        (w.age BETWEEN 2 AND 11 AND w.has_child_meal = 1 AND m.is_child_meal = 1)
     OR (w.age BETWEEN 2 AND 11 AND w.has_child_meal = 0 AND m.is_child_meal = 0)
     OR (w.age >= 12 AND m.is_child_meal = 0)
      );

CREATE CLUSTERED INDEX CX_Eligible ON #Eligible (ticket_id, meal_id);
GO

/*--------------------------------------------------------------------------
  Category choice when both veg and non-veg are eligible.
  REFRESHMENT is veg-only (~28% of BK tickets requesting), so the mixed-band
  preference is set below 50/50 (~48% veg via h2 < 480) to land overall
  requests in the 55–65% Vegetarian / 35–45% Non-Vegetarian band.
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#CatChoice') IS NOT NULL DROP TABLE #CatChoice;
SELECT
    e.ticket_id,
    e.h2,
    e.h3,
    MAX(CASE WHEN e.meal_category = N'Vegetarian'     THEN 1 ELSE 0 END) AS has_veg,
    MAX(CASE WHEN e.meal_category = N'Non-Vegetarian' THEN 1 ELSE 0 END) AS has_nonveg
INTO #CatChoice
FROM #Eligible e
GROUP BY e.ticket_id, e.h2, e.h3;

IF OBJECT_ID(N'tempdb..#ChosenCat') IS NOT NULL DROP TABLE #ChosenCat;
SELECT
    c.ticket_id,
    c.h3,
    CASE
        WHEN c.has_veg = 1 AND c.has_nonveg = 1
            THEN CASE WHEN c.h2 < 480 THEN N'Vegetarian' ELSE N'Non-Vegetarian' END
        WHEN c.has_veg = 1 THEN N'Vegetarian'
        WHEN c.has_nonveg = 1 THEN N'Non-Vegetarian'
        ELSE NULL
    END AS meal_category
INTO #ChosenCat
FROM #CatChoice c;

CREATE CLUSTERED INDEX CX_ChosenCat ON #ChosenCat (ticket_id);
GO

/*--------------------------------------------------------------------------
  Weighted pick within chosen category (deterministic cumulative weights).
--------------------------------------------------------------------------*/
IF OBJECT_ID(N'tempdb..#Picked') IS NOT NULL DROP TABLE #Picked;
;WITH Filtered AS (
    SELECT e.ticket_id, e.meal_id, e.wgt, c.h3
    FROM #Eligible e
    INNER JOIN #ChosenCat c
        ON c.ticket_id = e.ticket_id
       AND c.meal_category = e.meal_category
),
Cum AS (
    SELECT
        f.ticket_id,
        f.meal_id,
        f.h3,
        SUM(f.wgt) OVER (
            PARTITION BY f.ticket_id
            ORDER BY f.meal_id
            ROWS UNBOUNDED PRECEDING
        ) AS cum_wgt,
        SUM(f.wgt) OVER (PARTITION BY f.ticket_id) AS tot_wgt
    FROM Filtered f
),
Ranked AS (
    SELECT
        c.ticket_id,
        c.meal_id,
        ROW_NUMBER() OVER (
            PARTITION BY c.ticket_id
            ORDER BY CASE WHEN c.cum_wgt > (c.h3 % NULLIF(c.tot_wgt, 0)) THEN 0 ELSE 1 END,
                     c.cum_wgt,
                     c.meal_id
        ) AS rn
    FROM Cum c
    WHERE c.tot_wgt > 0
)
SELECT ticket_id, meal_id
INTO #Picked
FROM Ranked
WHERE rn = 1;

CREATE UNIQUE CLUSTERED INDEX CX_Picked ON #Picked (ticket_id);
GO

/*--------------------------------------------------------------------------
  Apply: only TICKET.meal_id, only BK% rows.
--------------------------------------------------------------------------*/
UPDATE t
SET meal_id = p.meal_id
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
LEFT JOIN #Picked p ON p.ticket_id = t.ticket_id
WHERE b.booking_ref LIKE N'BK%';

PRINT CONCAT(N'  BK% tickets updated (meal_id rewrite): ', @@ROWCOUNT);
GO

/*==========================================================================
  VERIFICATION (patch-local)
==========================================================================*/
PRINT N'=== 07c (1) Requests per meal ===';
SELECT
    m.meal_name,
    m.meal_category,
    m.is_child_meal,
    COUNT(t.ticket_id) AS request_cnt
FROM dbo.MEAL m
LEFT JOIN dbo.TICKET t ON t.meal_id = m.meal_id
GROUP BY m.meal_name, m.meal_category, m.is_child_meal
ORDER BY request_cnt DESC, m.meal_name;
GO

PRINT N'=== 07c (2) Meal share by service level ===';
SELECT
    msl.service_level_code,
    COUNT(*) AS tickets,
    SUM(CASE WHEN t.meal_id IS NOT NULL THEN 1 ELSE 0 END) AS with_meal,
    CAST(100.0 * SUM(CASE WHEN t.meal_id IS NOT NULL THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS pct_with_meal
FROM dbo.TICKET t
INNER JOIN dbo.BOOKING b ON b.booking_id = t.booking_id
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
CROSS APPLY (
    SELECT DATEDIFF(MINUTE, sf.departure_dt, sf.arrival_dt) AS dur_min
) d
INNER JOIN dbo.MEAL_SERVICE_LEVEL msl
    ON d.dur_min >= msl.min_duration_min
   AND (msl.max_duration_min IS NULL OR d.dur_min < msl.max_duration_min)
WHERE b.booking_ref LIKE N'BK%'
GROUP BY msl.service_level_code
ORDER BY msl.service_level_code;

SELECT
    COUNT(*) AS all_tickets,
    SUM(CASE WHEN t.meal_id IS NOT NULL THEN 1 ELSE 0 END) AS with_meal,
    CAST(100.0 * SUM(CASE WHEN t.meal_id IS NOT NULL THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS pct_with_meal
FROM dbo.TICKET t;
GO

PRINT N'=== 07c (3) Veg vs non-veg share of requests ===';
SELECT
    m.meal_category,
    COUNT(*) AS request_cnt,
    CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,2)) AS pct_of_requests
FROM dbo.TICKET t
INNER JOIN dbo.MEAL m ON m.meal_id = t.meal_id
GROUP BY m.meal_category
ORDER BY m.meal_category;
GO

PRINT N'=== 07c (3b) 2025 requests per meal (target ≥100 except Unused*) ===';
SELECT
    m.meal_name,
    m.meal_category,
    m.is_child_meal,
    COUNT(t.ticket_id) AS requests_2025,
    CASE
        WHEN m.meal_name LIKE N'Unused%' AND COUNT(t.ticket_id) = 0 THEN N'OK_unused_zero'
        WHEN m.meal_name LIKE N'Unused%' THEN N'FAIL_unused_nonzero'
        WHEN COUNT(t.ticket_id) >= 100 THEN N'OK_ge_100'
        ELSE N'REPORT_below_100_not_changing_FLIGHT_MEAL'
    END AS status
FROM dbo.MEAL m
LEFT JOIN dbo.TICKET t
    ON t.meal_id = m.meal_id
   AND YEAR(t.original_departure_dt) = 2025
GROUP BY m.meal_name, m.meal_category, m.is_child_meal
ORDER BY
    CASE WHEN m.meal_name LIKE N'Unused%' THEN 1 ELSE 0 END,
    requests_2025 ASC,
    m.meal_name;
GO

PRINT N'=== 07c (4) Zero-row checks (PASS/FAIL) ===';

SELECT CASE WHEN COUNT(*) = 0 THEN N'PASS' ELSE N'FAIL' END AS result,
       N'Z_meal_not_on_current_flight' AS check_name,
       CONCAT(N'expected = 0, actual = ', COUNT(*)) AS detail
FROM dbo.TICKET t
INNER JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE t.meal_id IS NOT NULL
  AND NOT EXISTS (
        SELECT 1 FROM dbo.FLIGHT_MEAL fm
        WHERE fm.flight_id = sf.flight_id AND fm.meal_id = t.meal_id
      );

SELECT CASE WHEN COUNT(*) = 0 THEN N'PASS' ELSE N'FAIL' END,
       N'Z_child_meal_wrong_age',
       CONCAT(N'expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.MEAL m ON m.meal_id = t.meal_id
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE m.is_child_meal = 1 AND (a.age < 2 OR a.age > 11);

SELECT CASE WHEN COUNT(*) = 0 THEN N'PASS' ELSE N'FAIL' END,
       N'Z_meal_on_infant_under_2',
       CONCAT(N'expected = 0, actual = ', COUNT(*))
FROM dbo.TICKET t
INNER JOIN dbo.PASSENGER p ON p.passenger_id = t.passenger_id
CROSS APPLY (
    SELECT DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.date_of_birth, CAST(t.original_departure_dt AS DATE)), p.date_of_birth)
                     > CAST(t.original_departure_dt AS DATE) THEN 1 ELSE 0 END AS age
) a
WHERE t.meal_id IS NOT NULL AND a.age < 2;

SELECT CASE WHEN COUNT(*) = 0 THEN N'PASS' ELSE N'FAIL' END,
       N'Z_SC_booking_meal_unchanged',
       CONCAT(N'expected = 0, actual = ', COUNT(*))
FROM #SC_MealSnapshot s
INNER JOIN dbo.TICKET t ON t.ticket_id = s.ticket_id
WHERE ISNULL(t.meal_id, -1) <> ISNULL(s.meal_id, -1);
GO

PRINT N'=== 07c (4b) Max meal share of all requests (target ≲20%) ===';
;WITH Req AS (
    SELECT m.meal_name, COUNT(*) AS cnt
    FROM dbo.TICKET t
    INNER JOIN dbo.MEAL m ON m.meal_id = t.meal_id
    GROUP BY m.meal_name
),
Tot AS (SELECT SUM(cnt) AS total_req FROM Req)
SELECT r.meal_name, r.cnt,
       CAST(100.0 * r.cnt / t.total_req AS DECIMAL(5,2)) AS pct_of_requests
FROM Req r CROSS JOIN Tot t
ORDER BY r.cnt DESC;
GO

PRINT N'07c_meal_requests.sql: complete.';
GO
