# Test Scenarios Catalogue

Hand-crafted bookings in `07a_scenarios.sql` (prefix `SC-`). Future Dec 2026+ flights left **CONFIRMED** where needed for live cancel/reschedule demos.

## SC numbering gaps

| Range | Purpose |
|-------|---------|
| **SC-009** | S07 — exactly 10 passengers (MDA `max_pax_per_booking` cap). |
| **SC-010 … SC-021** | S08 — twelve bookings that together fill Coral Skies `CSK-E190` Economy to capacity on one future departure (sold-out / R7 demo). Twelve refs keep each booking under the CSK cap of 8 while summing to aircraft Economy capacity. |
| **SC-022 … SC-039** | **Intentionally unused.** Left as a gap so sold-out fill bookings (010–021) stay visually grouped, and round-trip / multi-city scenarios can start cleanly at **SC-040**. No rows exist for these refs. |

## Scenario catalogue

| ID | booking_ref | Description | Rule / feature | Expected status |
|----|-------------|-------------|----------------|-----------------|
| S01 | SC-001 | Adult OW Economy (MDA) | Baseline booking | CONFIRMED |
| S02 | SC-002 | 2 ADT + CHD + LAP INF + SEAT INF | Family / infant seating / fares | CONFIRMED |
| S03 | SC-003 / SC-004 | 12yo with adult; 12yo UM alone (CSK) | Child with adult vs UM | CONFIRMED |
| S04 | SC-005 | 8yo mandatory UM (MDA) | R8 UM fee | CONFIRMED |
| S05 | SC-006 / SC-007 | 15yo with/without optional UM (PNE) | R8 optional UM 13–16 | CONFIRMED |
| S06 | SC-008 | 18yo alone | No UM needed | CONFIRMED |
| S07 | SC-009 | Exactly 10 pax (MDA cap) | R2 max_pax | CONFIRMED |
| S08 | SC-010…SC-021 | Fill CSK-E190 Economy to capacity | R7 sold out | CONFIRMED |
| S09 | SC-040 | Round-trip SIN–KUL | R3 RT | CONFIRMED |
| S10 | SC-041 | Multi-city 3 segments Business | R3 MC | CONFIRMED |
| S11 | SC-042 / SC-043 | Shared MC date, multiple pax, one airline | Coverage query | CONFIRMED |
| S12 | SC-044 | Age 64 ADT + age 65 SNR | Boundary ages | CONFIRMED |
| S13 | SC-045 | Wheelchair on MDA | R9 | CONFIRMED |
| S14 | SC-046 | Child meals ages 2 & 11; age 12 regular | R10 | CONFIRMED |
| S15 | SC-047 | Extra baggage 5 kg | R11 | CONFIRMED |
| S16 | SC-048 / SC-049 | Cancel >24h credit; <24h forfeit | R15 | CANCELLED |
| S17 | SC-050…SC-052, SC-057/SC-058 | Expired / partial / fully used credit | R17 | mixed |
| S18 | SC-053 / SC-054 | Reschedule once / twice | R16 | RESCHEDULED |
| S19 | SC-055 / SC-056 | Same passenger, two airlines in 2025 | Multi-airline history | CONFIRMED |

## Live demo eligibility (as-of 2026-11-24)

Eligibility rules used below:

- **Live cancel:** booking has ≥1 **CONFIRMED** ticket on a flight with `departure_dt > 2026-11-24`.
- **Live reschedule:** same as cancel, **and** there exists ≥1 alternative `SCHEDULED_FLIGHT` with same airline, origin, destination, class, remaining seat capacity, and `departure_dt` within 1 year of the ticket’s `original_departure_dt`.

### Confirmed on future flights — eligible for live cancellation

Verified after latest rebuild (`departure_dt > 2026-11-24`, status CONFIRMED):

SC-001, SC-002, SC-003, SC-004, SC-005, SC-006, SC-007, SC-008, SC-009, SC-010, SC-011, SC-012, SC-013, SC-014, SC-015, SC-016, SC-017, SC-018, SC-019, SC-020, SC-021, SC-040, SC-041, SC-042, SC-043, SC-044, SC-045, SC-046, SC-047.

Not future live-cancel: SC-052 / SC-058 (CONFIRMED but **2025** credit demos); SC-055 / SC-056 (2025 history); SC-048–051 / SC-057 (CANCELLED); SC-053 / SC-054 (RESCHEDULED).

### Confirmed on future flights — with ≥1 eligible alternative for live reschedule

Same airline + origin/destination + class, seats remaining, departure within 1 year of `original_departure_dt`. Verified after latest rebuild:

SC-001, SC-002, SC-003, SC-004, SC-005, SC-006, SC-007, SC-008, SC-009, SC-010, SC-011, SC-012, SC-013, SC-014, SC-015, SC-016, SC-017, SC-018, SC-019, SC-020, SC-021, SC-040, SC-041, SC-042, SC-043, SC-044, SC-045, SC-046, SC-047.

Note: SC-010…SC-021 fill one CSK Economy departure to capacity (R7 sold-out demo on **that** flight). Other CSK SIN–KUL Economy departures in-window still have seats, so they remain reschedule-eligible to those alternatives.

Re-confirm after each rebuild with:

```sql
-- Future CONFIRMED scenario tickets
SELECT b.booking_ref, COUNT(*) AS tix
FROM dbo.BOOKING b
JOIN dbo.TICKET t ON t.booking_id = b.booking_id
JOIN dbo.SCHEDULED_FLIGHT sf ON sf.scheduled_flight_id = t.scheduled_flight_id
WHERE b.booking_ref LIKE 'SC-%'
  AND t.status_code = 'CONFIRMED'
  AND sf.departure_dt > '2026-11-24 00:00:00 +08:00'
GROUP BY b.booking_ref
ORDER BY b.booking_ref;
```

## Candidate failure cases (NOT inserted)

Use these as expected rejects for future triggers/procedures:

| Case | Suggested data | Should reject because |
|------|----------------|----------------------|
| F1 Over cap | MDA booking with 11 distinct passengers | `max_pax_per_booking=10` |
| F2 UM-less 8yo alone | EQW (no UM) + child age 8, no adult on booking | R8 |
| F3 Late cancel as credit | Cancel 23h before dep but issue credit | R15 forfeit |
| F4 Reschedule >1 year | New departure after `original_departure_dt + 1 year` | R16 |
| F5 Expired credit | Apply CREDIT_ENTRY from SC-050 after expiry | R17 |
| F6 Overbook | Add seat-occupying ticket to sold-out SC-010 flight/class | R7 |
| F7 Airline mismatch | Booking airline MDA, ticket on CSK flight | R1 |
| F8 Lap without adult | INF LAP with `lap_adult_ticket_id` NULL | CK + R6 |
| F9 Two laps one adult | Second INF LAP pointing at same adult ticket | Filtered UQ |
| F10 Wheelchair on CSK | `wheelchair_requested=1` on Coral Skies | R9 |
