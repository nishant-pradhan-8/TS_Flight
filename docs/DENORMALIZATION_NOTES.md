# Denormalization Notes

Deliberate snapshots / computed columns and why they remain compatible with 3NF reasoning (derived from a known point-in-time fact, not an update anomaly across entities).

| Column | Why stored | Consistency rule | 3NF rationale |
|--------|------------|------------------|---------------|
| `TICKET.age_category_code` | Age band at booking time drives fare; must not change if DOB or calendar later changes | Set from DOB vs **original** segment departure date at booking | Snapshot of a derived attribute at event time; not a competing determinant of passenger |
| `TICKET.original_departure_dt` | Reschedule changes current flight; cancellation/credit windows and “within 1 year” need the original | Never updated after insert | Immutable booking fact; current schedule is `scheduled_flight_id` |
| `TICKET.fare_paid` | Price charged for the seat/lap product after age rules | Equals original base × airline age % at booking | Monetary fact of the ticket sale; not recomputed from live fares |
| `TICKET.um_fee_charged` | UM fee locked at booking | 0 unless `um_service_booked=1`; equals airline.um_fee when booked | Sale component snapshot |
| `TICKET.extra_baggage_charge` | Charge locked at booking | `kg × airline.extra_baggage_price_per_kg` | Sale component snapshot |
| `CANCELLATION.credit_issued` / `forfeited_amount` | Outcome of 24h rule; no cash refund | XOR; sum = ticket value (+ reschedule fees) | Event outcome; credit ledger references cancellation |
| `TICKET.occupies_seat` (persisted) | Capacity counting without repeating LAP logic | `0` iff `infant_seating='LAP'` | Deterministic from same-row attribute (not a separate FD) |
| `CREDIT_ENTRY.expiry_date` (persisted) | 1-year validity for usage checks | `DATEADD(YEAR,1,issue_date)` | Deterministic from `issue_date` |
