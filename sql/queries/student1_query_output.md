# student1_queries.sql — raw output for Q1.1 – Q1.5

- Generated: 2026-12-06 12:15 (local)
- Script: `sql/queries/student1_queries.sql` (as it currently stands in the repo, with the restored `* sff.base_adult_fare` in the Q1.1 main query, the Q1.1 cross-check and the Q1.5 cross-check)
- Database: `TSI_DB` on SQL Server 2022 (Docker container `tsi-mssql`)
- Run with: `sqlcmd -S localhost -U sa -C -I -d TSI_DB -W -s "|" < student1_queries.sql`
- Result: ran start to finish with no errors.
- Text format: columns are separated by `|`; `NULL` is a real SQL NULL.
- The script has `SET NOCOUNT ON`, so SQL Server printed no `(N rows affected)` lines. Row counts below were counted from the output.
- `SET STATISTICS IO/TIME` output is condensed to table name, scan count and logical reads (plus the CPU/elapsed line). Elapsed times vary from run to run.

## Q1.1 — Expected revenue per class and per aircraft

**Parameters** (`DECLARE` variables at the top of the query block, not typed into the query):

| Variable | Value |
|---|---|
| `@airline_code` | `'MDA'` |
| `@journey_date` | `'2025-01-01'` |

### Main query (ROLLUP) — 5 rows

```text
aircraft_code|flight_number|departure_dt|class_code|expected_revenue|grouping_id
-------------|-------------|------------|----------|----------------|-----------
MDA-B787|MDA112|2025-01-01 08:28:00 +08:00|B|8217.28|0
MDA-B787|MDA112|2025-01-01 08:28:00 +08:00|E|18921.00|0
MDA-B787|MDA112|2025-01-01 08:28:00 +08:00|F|3459.84|0
MDA-B787|MDA112|2025-01-01 08:28:00 +08:00|All classes|30598.12|1
All aircraft|All flights|NULL|Total|30598.12|15
```

```text
Table 'Worktable': scan count 0, logical reads 0
Table 'AIRLINE': scan count 0, logical reads 10
Table 'AIRCRAFT_CLASS_CAPACITY': scan count 0, logical reads 10
Table 'FLIGHT': scan count 0, logical reads 10
Table 'SCHEDULED_FLIGHT_FARE': scan count 3, logical reads 6
Table 'SCHEDULED_FLIGHT': scan count 1, logical reads 18
TOTAL logical reads = 54
CPU time = 2 ms, elapsed time = 3 ms
```

### Cross-check (no ROLLUP) — class rows

```text
aircraft_code|flight_number|departure_dt|class_code|expected_revenue
-------------|-------------|------------|----------|----------------
MDA-B787|MDA112|2025-01-01 08:28:00 +08:00|B|8217.28
MDA-B787|MDA112|2025-01-01 08:28:00 +08:00|E|18921.00
MDA-B787|MDA112|2025-01-01 08:28:00 +08:00|F|3459.84
```

### Cross-check — airline total

```text
airline_expected_revenue_check
------------------------------
30598.12
```

## Q1.2 — Passenger numbers with reservation status description

**Parameters** (`DECLARE` variable at the top of the query block):

| Variable | Value |
|---|---|
| `@airline_code` | `'MDA'` |

### Main query — 7993 rows total (first 25 shown)

```text
passenger_id|first_name|last_name|status_code|status_description|ticket_count
------------|----------|---------|-----------|------------------|------------
1|Ben|Ong|CONFIRMED|Reservation is active and seats are held for travel.|2
2|Cora|Ong|CONFIRMED|Reservation is active and seats are held for travel.|2
3|Dan|Ong|CONFIRMED|Reservation is active and seats are held for travel.|5
4|Ella|Ong|CONFIRMED|Reservation is active and seats are held for travel.|4
5|Finn|Ong|CONFIRMED|Reservation is active and seats are held for travel.|4
6|Gina|Ong|CONFIRMED|Reservation is active and seats are held for travel.|2
8|Ivy|Ong|CONFIRMED|Reservation is active and seats are held for travel.|1
9|Jake|Ong|CONFIRMED|Reservation is active and seats are held for travel.|13
10|Kara|Ong|CANCELLED|Reservation was cancelled; value may convert to credit or be forfeited.|1
10|Kara|Ong|CONFIRMED|Reservation is active and seats are held for travel.|50
11|Leo|Ong|CONFIRMED|Reservation is active and seats are held for travel.|3
12|Ava|Koh|CONFIRMED|Reservation is active and seats are held for travel.|4
13|Ben|Koh|CONFIRMED|Reservation is active and seats are held for travel.|4
14|Cora|Koh|CONFIRMED|Reservation is active and seats are held for travel.|4
15|Dan|Koh|CONFIRMED|Reservation is active and seats are held for travel.|4
16|Ella|Koh|CONFIRMED|Reservation is active and seats are held for travel.|5
17|Finn|Koh|CONFIRMED|Reservation is active and seats are held for travel.|2
18|Gina|Koh|CONFIRMED|Reservation is active and seats are held for travel.|1
19|Hugo|Koh|CONFIRMED|Reservation is active and seats are held for travel.|2
20|Ivy|Koh|CONFIRMED|Reservation is active and seats are held for travel.|3
21|Jake|Koh|CONFIRMED|Reservation is active and seats are held for travel.|3
22|Kara|Koh|CONFIRMED|Reservation is active and seats are held for travel.|6
23|Leo|Koh|CONFIRMED|Reservation is active and seats are held for travel.|5
24|Ava|Goh|CONFIRMED|Reservation is active and seats are held for travel.|3
25|Ben|Goh|CONFIRMED|Reservation is active and seats are held for travel.|4
... (7968 more rows not shown)
```

```text
Table 'Worktable': scan count 0, logical reads 0
Table 'Workfile': scan count 0, logical reads 0
Table 'PASSENGER': scan count 1, logical reads 129
Table 'TICKET': scan count 1, logical reads 693
Table 'BOOKING': scan count 1, logical reads 13
Table 'AIRLINE': scan count 0, logical reads 2
Table 'RESERVATION_STATUS': scan count 1, logical reads 2
TOTAL logical reads = 839
CPU time = 84 ms, elapsed time = 84 ms
```

### Cross-check (COUNT of distinct passenger/status keys)

```text
cross_check_row_count
---------------------
7993
```

## Q1.3 — Airline most frequently travelled for a route

**Parameters** (`DECLARE` variables at the top of the query block):

| Variable | Value |
|---|---|
| `@origin_airport` | `'SIN'` |
| `@destination_airport` | `'KUL'` |
| `@date_from` | `'2025-01-01'` |
| `@date_to` | `'2025-12-31'` |

### Winner (`TOP (1) WITH TIES`) — 1 row

```text
airline_code|airline_name|travelling_ticket_count
------------|------------|-----------------------
MDA|Meridian Air (Fictional)|856
```

```text
Table 'Worktable': scan count 0, logical reads 0
Table 'TICKET': scan count 53, logical reads 173
Table 'SCHEDULED_FLIGHT': scan count 3, logical reads 7
Table 'AIRLINE': scan count 0, logical reads 6
Table 'FLIGHT': scan count 1, logical reads 2
TOTAL logical reads = 188
CPU time = 1 ms, elapsed time = 1 ms
```

### Supporting full ranking — 3 rows

```text
airline_code|airline_name|travelling_ticket_count|airline_rank
------------|------------|-----------------------|------------
MDA|Meridian Air (Fictional)|856|1
CSK|Coral Skies (Fictional)|702|2
HBJ|Harbour Jet (Fictional)|579|3
```

```text
Table 'Worktable': scan count 0, logical reads 0
Table 'TICKET': scan count 53, logical reads 173
Table 'SCHEDULED_FLIGHT': scan count 3, logical reads 7
Table 'AIRLINE': scan count 0, logical reads 6
Table 'FLIGHT': scan count 1, logical reads 2
TOTAL logical reads = 188
CPU time = 2 ms, elapsed time = 1 ms
```

### Cross-check (MAX filter)

```text
airline_code|airline_name|travelling_ticket_count
------------|------------|-----------------------
MDA|Meridian Air (Fictional)|856
```

## Q1.4 — Age-category counts for a specified flight, 2025

**Parameters** (`DECLARE` variables at the top of the query block; the year 2025 is typed into the query):

| Variable | Value |
|---|---|
| `@airline_code` | `'MDA'` |
| `@flight_number` | `'MDA112'` |

### Main query (CUBE) — 65 rows (full output)

```text
travel_month|age_category_code|category_name|passenger_count|grouping_id|row_type
------------|-----------------|-------------|---------------|-----------|--------
1|ADT|Adult|58|0|Month × category detail
1|CHD|Child|13|0|Month × category detail
1|INF|Infant|3|0|Month × category detail
1|SNR|Senior|16|0|Month × category detail
1|All categories|All categories|90|1|Month total (all categories)
2|ADT|Adult|66|0|Month × category detail
2|CHD|Child|10|0|Month × category detail
2|INF|Infant|2|0|Month × category detail
2|SNR|Senior|6|0|Month × category detail
2|All categories|All categories|84|1|Month total (all categories)
3|ADT|Adult|84|0|Month × category detail
3|CHD|Child|7|0|Month × category detail
3|INF|Infant|2|0|Month × category detail
3|SNR|Senior|19|0|Month × category detail
3|All categories|All categories|112|1|Month total (all categories)
4|ADT|Adult|9|0|Month × category detail
4|CHD|Child|2|0|Month × category detail
4|INF|Infant|2|0|Month × category detail
4|SNR|Senior|2|0|Month × category detail
4|All categories|All categories|15|1|Month total (all categories)
5|ADT|Adult|49|0|Month × category detail
5|CHD|Child|9|0|Month × category detail
5|INF|Infant|2|0|Month × category detail
5|SNR|Senior|10|0|Month × category detail
5|All categories|All categories|70|1|Month total (all categories)
6|ADT|Adult|76|0|Month × category detail
6|CHD|Child|15|0|Month × category detail
6|INF|Infant|2|0|Month × category detail
6|SNR|Senior|5|0|Month × category detail
6|All categories|All categories|98|1|Month total (all categories)
7|ADT|Adult|108|0|Month × category detail
7|CHD|Child|11|0|Month × category detail
7|INF|Infant|3|0|Month × category detail
7|SNR|Senior|33|0|Month × category detail
7|All categories|All categories|155|1|Month total (all categories)
8|ADT|Adult|7|0|Month × category detail
8|CHD|Child|2|0|Month × category detail
8|INF|Infant|2|0|Month × category detail
8|SNR|Senior|4|0|Month × category detail
8|All categories|All categories|15|1|Month total (all categories)
9|ADT|Adult|48|0|Month × category detail
9|CHD|Child|10|0|Month × category detail
9|INF|Infant|2|0|Month × category detail
9|SNR|Senior|12|0|Month × category detail
9|All categories|All categories|72|1|Month total (all categories)
10|ADT|Adult|63|0|Month × category detail
10|CHD|Child|9|0|Month × category detail
10|INF|Infant|2|0|Month × category detail
10|SNR|Senior|5|0|Month × category detail
10|All categories|All categories|79|1|Month total (all categories)
11|ADT|Adult|65|0|Month × category detail
11|CHD|Child|4|0|Month × category detail
11|INF|Infant|1|0|Month × category detail
11|SNR|Senior|18|0|Month × category detail
11|All categories|All categories|88|1|Month total (all categories)
12|ADT|Adult|6|0|Month × category detail
12|CHD|Child|0|0|Month × category detail
12|INF|Infant|0|0|Month × category detail
12|SNR|Senior|2|0|Month × category detail
12|All categories|All categories|8|1|Month total (all categories)
All months|ADT|Adult|639|2|Category total (all months)
All months|CHD|Child|92|2|Category total (all months)
All months|INF|Infant|23|2|Category total (all months)
All months|SNR|Senior|132|2|Category total (all months)
All months|All categories|All categories|886|3|Overall total
```

```text
Table 'Worktable': scan count 2, logical reads 100
Table 'AGE_CATEGORY': scan count 1, logical reads 2
Table 'TICKET': scan count 27, logical reads 2804
Table 'SCHEDULED_FLIGHT': scan count 1, logical reads 2
Table 'FLIGHT': scan count 0, logical reads 2
Table 'AIRLINE': scan count 0, logical reads 2
TOTAL logical reads = 2912
CPU time = 6 ms, elapsed time = 6 ms
```

### Cross-check — category totals

```text
age_category_code|category_total_check
-----------------|--------------------
ADT|639
CHD|92
INF|23
SNR|132
```

### Cross-check — overall total

```text
overall_total_check
-------------------
886
```

## Q1.5 — Realised vs expected revenue and load factor per airline per month, 2025

**Parameters:** none. The query covers all airlines for 2025, with the year typed into the query.

### Main query — 60 rows (full output)

```text
airline_code|airline_name|year_month|expected_revenue|realised_revenue|revenue_gap|seats_occupied|total_seat_capacity|load_factor_pct|realised_rank_in_month|realised_mom_change|realised_ytd
------------|------------|----------|----------------|----------------|-----------|--------------|-------------------|---------------|----------------------|-------------------|------------
PNE|Pacific Nest (Fictional)|202501|695414.77|343882.07|-351532.70|1321|2674|49.40|1|NULL|343882.07
MDA|Meridian Air (Fictional)|202501|1082830.92|175420.30|-907410.62|933|5166|18.06|2|NULL|175420.30
EQW|Equator Wings (Fictional)|202501|428590.47|149156.03|-279434.44|847|2272|37.28|3|NULL|149156.03
HBJ|Harbour Jet (Fictional)|202501|368337.19|115266.59|-253070.60|562|1701|33.04|4|NULL|115266.59
CSK|Coral Skies (Fictional)|202501|571546.06|860.08|-570685.98|5|2824|.18|5|NULL|860.08
MDA|Meridian Air (Fictional)|202502|1005915.60|249160.28|-756755.32|1236|4668|26.48|1|73739.98|424580.58
HBJ|Harbour Jet (Fictional)|202502|288087.11|184852.47|-103234.64|882|1293|68.21|2|69585.88|300119.06
CSK|Coral Skies (Fictional)|202502|558904.90|152699.80|-406205.10|822|2748|29.91|3|151839.72|153559.88
PNE|Pacific Nest (Fictional)|202502|686139.52|84674.96|-601464.56|312|2561|12.18|4|-259207.11|428557.03
EQW|Equator Wings (Fictional)|202502|396622.47|37183.00|-359439.47|222|2112|10.51|5|-111973.03|186339.03
MDA|Meridian Air (Fictional)|202503|1116215.46|313558.49|-802656.97|1578|5182|30.45|1|64398.21|738139.07
PNE|Pacific Nest (Fictional)|202503|750342.23|223547.41|-526794.82|877|2842|30.86|2|138872.45|652104.44
CSK|Coral Skies (Fictional)|202503|590931.26|198581.18|-392350.08|1068|2854|37.42|3|45881.38|352141.06
HBJ|Harbour Jet (Fictional)|202503|331487.06|16592.32|-314894.74|86|1542|5.58|4|-168260.15|316711.38
EQW|Equator Wings (Fictional)|202503|445043.25|2029.04|-443014.21|13|2291|.57|5|-35153.96|188368.07
PNE|Pacific Nest (Fictional)|202504|720340.86|264017.99|-456322.87|1079|2817|38.30|1|40470.58|916122.43
CSK|Coral Skies (Fictional)|202504|569279.74|243126.52|-326153.22|1296|2814|46.06|2|44545.34|595267.58
EQW|Equator Wings (Fictional)|202504|396622.47|126703.30|-269919.17|712|2112|33.71|3|124674.26|315071.37
HBJ|Harbour Jet (Fictional)|202504|302351.07|117692.51|-184658.56|558|1373|40.64|4|101100.19|434403.89
MDA|Meridian Air (Fictional)|202504|1102906.62|35816.50|-1067090.12|194|5000|3.88|5|-277741.99|773955.57
PNE|Pacific Nest (Fictional)|202505|743870.93|423562.71|-320308.22|1585|2732|58.02|1|159544.72|1339685.14
MDA|Meridian Air (Fictional)|202505|1156701.26|192811.68|-963889.58|946|5166|18.31|2|156995.18|966767.25
EQW|Equator Wings (Fictional)|202505|456264.95|181424.81|-274840.14|1079|2480|43.51|3|54721.51|496496.18
HBJ|Harbour Jet (Fictional)|202505|308431.06|128093.46|-180337.60|630|1462|43.09|4|10400.95|562497.35
CSK|Coral Skies (Fictional)|202505|612070.44|26668.55|-585401.89|158|2884|5.48|5|-216457.97|621936.13
MDA|Meridian Air (Fictional)|202506|1047446.08|240234.99|-807211.09|1253|4986|25.13|1|47423.31|1207002.24
HBJ|Harbour Jet (Fictional)|202506|292966.15|166611.18|-126354.97|826|1373|60.16|2|38517.72|729108.53
CSK|Coral Skies (Fictional)|202506|503789.60|142479.17|-361310.43|802|2602|30.82|3|115810.62|764415.30
PNE|Pacific Nest (Fictional)|202506|720543.91|52755.43|-667788.48|234|2872|8.15|4|-370807.28|1392440.57
EQW|Equator Wings (Fictional)|202506|416796.87|33898.00|-382898.87|208|2272|9.15|5|-147526.81|530394.18
MDA|Meridian Air (Fictional)|202507|1084463.98|304276.03|-780187.95|1575|5182|30.39|1|64041.04|1511278.27
CSK|Coral Skies (Fictional)|202507|688046.32|220161.80|-467884.52|1127|3182|35.42|2|77682.63|984577.10
PNE|Pacific Nest (Fictional)|202507|722824.08|219774.79|-503049.29|878|2732|32.14|3|167019.36|1612215.36
HBJ|Harbour Jet (Fictional)|202507|368337.19|28010.90|-340326.29|143|1701|8.41|4|-138600.28|757119.43
EQW|Equator Wings (Fictional)|202507|429119.67|2313.48|-426806.19|11|2291|.48|5|-31584.52|532707.66
PNE|Pacific Nest (Fictional)|202508|757206.01|275899.03|-481306.98|1130|2872|39.35|1|56124.24|1888114.39
CSK|Coral Skies (Fictional)|202508|515970.08|230763.57|-285206.51|1322|2698|49.00|2|10601.77|1215340.67
EQW|Equator Wings (Fictional)|202508|483514.95|141006.80|-342508.15|752|2461|30.56|3|138693.32|673714.46
HBJ|Harbour Jet (Fictional)|202508|318363.50|109712.83|-208650.67|527|1462|36.05|4|81701.93|866832.26
MDA|Meridian Air (Fictional)|202508|1099803.66|32060.95|-1067742.71|188|5180|3.63|5|-272215.08|1543339.22
PNE|Pacific Nest (Fictional)|202509|754636.88|417529.66|-337107.22|1571|2897|54.23|1|141630.63|2305644.05
MDA|Meridian Air (Fictional)|202509|1094641.94|179335.41|-915306.53|901|4986|18.07|2|147274.46|1722674.63
EQW|Equator Wings (Fictional)|202509|396622.47|175304.16|-221318.31|1000|2112|47.35|3|34297.36|849018.62
HBJ|Harbour Jet (Fictional)|202509|302365.51|123160.53|-179204.98|590|1373|42.97|4|13447.70|989992.79
CSK|Coral Skies (Fictional)|202509|606866.00|21280.67|-585585.33|116|2874|4.04|5|-209482.90|1236621.34
MDA|Meridian Air (Fictional)|202510|1156103.48|253277.39|-902826.09|1262|5182|24.35|1|73941.98|1975952.02
HBJ|Harbour Jet (Fictional)|202510|354058.79|191868.48|-162190.31|938|1621|57.87|2|68707.95|1181861.27
CSK|Coral Skies (Fictional)|202510|571546.06|153478.10|-418067.96|811|2824|28.72|3|132197.43|1390099.44
PNE|Pacific Nest (Fictional)|202510|695414.77|68095.15|-627319.62|247|2674|9.24|4|-349434.51|2373739.20
EQW|Equator Wings (Fictional)|202510|449216.77|43089.90|-406126.87|255|2461|10.36|5|-132214.26|892108.52
MDA|Meridian Air (Fictional)|202511|1075283.66|278388.17|-796895.49|1408|4986|28.24|1|25110.78|2254340.19
PNE|Pacific Nest (Fictional)|202511|763211.30|234539.66|-528671.64|871|2897|30.07|2|166444.51|2608278.86
CSK|Coral Skies (Fictional)|202511|569687.62|194812.29|-374875.33|1053|2844|37.03|3|41334.19|1584911.73
HBJ|Harbour Jet (Fictional)|202511|309669.44|14065.93|-295603.51|73|1372|5.32|4|-177802.55|1195927.20
EQW|Equator Wings (Fictional)|202511|421916.10|1265.22|-420650.88|9|2291|.39|5|-41824.68|893373.74
PNE|Pacific Nest (Fictional)|202512|717327.67|265205.66|-452122.01|1060|2674|39.64|1|30666.00|2873484.52
CSK|Coral Skies (Fictional)|202512|602113.34|248027.87|-354085.47|1314|2854|46.04|2|53215.58|1832939.60
EQW|Equator Wings (Fictional)|202512|435761.67|136822.98|-298938.69|772|2301|33.55|3|135557.76|1030196.72
HBJ|Harbour Jet (Fictional)|202512|324168.69|109155.75|-215012.94|547|1543|35.45|4|95089.82|1305082.95
MDA|Meridian Air (Fictional)|202512|1085188.26|19173.30|-1066014.96|113|5180|2.18|5|-259214.87|2273513.49
```

```text
Table 'Worktable': scan count 0, logical reads 0
Table 'Workfile': scan count 0, logical reads 0
Table 'SCHEDULED_FLIGHT_FARE': scan count 1, logical reads 23
Table 'SCHEDULED_FLIGHT': scan count 63, logical reads 177
Table 'FLIGHT': scan count 2, logical reads 4
Table 'AIRCRAFT_CLASS_CAPACITY': scan count 1, logical reads 2
Table 'TICKET': scan count 1, logical reads 693
Table 'AIRLINE': scan count 1, logical reads 2
TOTAL logical reads = 901
CPU time = 91 ms, elapsed time = 92 ms
```

### Cross-check 1 — independent expected revenue and capacity (2025)

```text
expected_revenue_2025_check|total_seat_capacity_2025_check
---------------------------|------------------------------
37820240.14|173382
```

### Cross-check 2 — independent realised revenue, seats and travelling tickets (2025)

```text
realised_revenue_2025_check|seats_occupied_2025_check|travelling_tickets_2025
---------------------------|-------------------------|-----------------------
9315217.28|44888|45769
```

### Cross-check 3 — fan-out demonstration (naive ticket × class join)

```text
naive_ticket_x_class_rows|travelling_ticket_rows
-------------------------|----------------------
102991|45769
```

### Cross-check 4 — sums of the CTEs

```text
cte_expected_sum|cte_realised_sum|cte_capacity_sum|cte_seats_sum
----------------|----------------|----------------|-------------
37820240.14|9315217.28|173382|44888
```
