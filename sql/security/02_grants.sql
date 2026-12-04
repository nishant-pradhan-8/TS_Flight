/*
================================================================================
  TSI_DB — security/02_grants.sql
  All GRANT/DENY statements, grouped by custom role.
  Permissions are granted ONLY to roles — never directly to users.
  Does not alter tables, data, or feature objects.
================================================================================
*/
USE TSI_DB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
GO

/*============================================================================
  ROLE: rl_reservation_agent
  Business reason: Front-desk booking staff create/cancel/reschedule tickets
  only through the three procedures, and look up reference + booking data.
  Ownership chaining: usp_* and base tables are owned by dbo, so EXECUTE on
  the procedures is enough for the procs to INSERT/UPDATE those tables —
  the agent is intentionally NOT granted INSERT/UPDATE/DELETE on any table.
============================================================================*/

/* Procedures — sole write path for the agent */
GRANT EXECUTE ON dbo.usp_CreateBooking TO rl_reservation_agent;
GRANT EXECUTE ON dbo.usp_CancelTicket TO rl_reservation_agent;
GRANT EXECUTE ON dbo.usp_RescheduleTicket TO rl_reservation_agent;

/* TVP type required to declare/pass @tickets into usp_CreateBooking */
GRANT EXECUTE ON TYPE::dbo.TicketLineType TO rl_reservation_agent;

/*
  Sequence dbo.seq_booking_ref:
  Lab probe (EXECUTE AS rl_reservation_agent equivalent, NO UPDATE on sequence)
  successfully ran usp_CreateBooking end-to-end. NEXT VALUE FOR inside the
  dbo-owned procedure works for this caller without a separate sequence grant,
  so none is issued (least privilege).
*/

/* Reference / lookup / flight data needed to build a booking */
GRANT SELECT ON dbo.COUNTRY TO rl_reservation_agent;
GRANT SELECT ON dbo.CITY TO rl_reservation_agent;
GRANT SELECT ON dbo.AIRPORT TO rl_reservation_agent;
GRANT SELECT ON dbo.AIRLINE TO rl_reservation_agent;
GRANT SELECT ON dbo.AIRLINE_CLASS_POLICY TO rl_reservation_agent;
GRANT SELECT ON dbo.TRAVEL_CLASS TO rl_reservation_agent;
GRANT SELECT ON dbo.AGE_CATEGORY TO rl_reservation_agent;
GRANT SELECT ON dbo.TRIP_TYPE TO rl_reservation_agent;
GRANT SELECT ON dbo.RESERVATION_STATUS TO rl_reservation_agent;
GRANT SELECT ON dbo.PAYMENT_METHOD TO rl_reservation_agent;
GRANT SELECT ON dbo.MEAL TO rl_reservation_agent;
GRANT SELECT ON dbo.FLIGHT TO rl_reservation_agent;
GRANT SELECT ON dbo.FLIGHT_MEAL TO rl_reservation_agent;
GRANT SELECT ON dbo.SCHEDULED_FLIGHT TO rl_reservation_agent;
GRANT SELECT ON dbo.SCHEDULED_FLIGHT_FARE TO rl_reservation_agent;
GRANT SELECT ON dbo.AIRCRAFT TO rl_reservation_agent;
GRANT SELECT ON dbo.AIRCRAFT_CLASS_CAPACITY TO rl_reservation_agent;

/* Booking / credit lookup (read-only) */
GRANT SELECT ON dbo.BOOKING TO rl_reservation_agent;
GRANT SELECT ON dbo.TICKET TO rl_reservation_agent;
GRANT SELECT ON dbo.CUSTOMER TO rl_reservation_agent;
GRANT SELECT ON dbo.PASSENGER TO rl_reservation_agent;
GRANT SELECT ON dbo.PAYMENT TO rl_reservation_agent;
GRANT SELECT ON dbo.CANCELLATION TO rl_reservation_agent;
GRANT SELECT ON dbo.RESCHEDULE_LOG TO rl_reservation_agent;
GRANT SELECT ON dbo.CREDIT_ACCOUNT TO rl_reservation_agent;
GRANT SELECT ON dbo.CREDIT_ENTRY TO rl_reservation_agent;
GRANT SELECT ON dbo.CREDIT_USAGE TO rl_reservation_agent;
GO

/*============================================================================
  ROLE: rl_ops_manager
  Business reason: Operations/scheduling manager — same booking capabilities
  as the agent, plus schedule and fare maintenance (INSERT/UPDATE on
  schedule-related tables only). No DELETE; no direct DML on transactional
  booking/payment/credit tables (those change only via procedures).
  No CONTROL, ALTER, or schema-level permissions.
============================================================================*/

/* Same execute / TVP rights as the agent (no sequence grant — see agent note) */
GRANT EXECUTE ON dbo.usp_CreateBooking TO rl_ops_manager;
GRANT EXECUTE ON dbo.usp_CancelTicket TO rl_ops_manager;
GRANT EXECUTE ON dbo.usp_RescheduleTicket TO rl_ops_manager;
GRANT EXECUTE ON TYPE::dbo.TicketLineType TO rl_ops_manager;

/* Same SELECT surface as the agent */
GRANT SELECT ON dbo.COUNTRY TO rl_ops_manager;
GRANT SELECT ON dbo.CITY TO rl_ops_manager;
GRANT SELECT ON dbo.AIRPORT TO rl_ops_manager;
GRANT SELECT ON dbo.AIRLINE TO rl_ops_manager;
GRANT SELECT ON dbo.AIRLINE_CLASS_POLICY TO rl_ops_manager;
GRANT SELECT ON dbo.TRAVEL_CLASS TO rl_ops_manager;
GRANT SELECT ON dbo.AGE_CATEGORY TO rl_ops_manager;
GRANT SELECT ON dbo.TRIP_TYPE TO rl_ops_manager;
GRANT SELECT ON dbo.RESERVATION_STATUS TO rl_ops_manager;
GRANT SELECT ON dbo.PAYMENT_METHOD TO rl_ops_manager;
GRANT SELECT ON dbo.MEAL TO rl_ops_manager;
GRANT SELECT ON dbo.FLIGHT TO rl_ops_manager;
GRANT SELECT ON dbo.FLIGHT_MEAL TO rl_ops_manager;
GRANT SELECT ON dbo.SCHEDULED_FLIGHT TO rl_ops_manager;
GRANT SELECT ON dbo.SCHEDULED_FLIGHT_FARE TO rl_ops_manager;
GRANT SELECT ON dbo.AIRCRAFT TO rl_ops_manager;
GRANT SELECT ON dbo.AIRCRAFT_CLASS_CAPACITY TO rl_ops_manager;
GRANT SELECT ON dbo.BOOKING TO rl_ops_manager;
GRANT SELECT ON dbo.TICKET TO rl_ops_manager;
GRANT SELECT ON dbo.CUSTOMER TO rl_ops_manager;
GRANT SELECT ON dbo.PASSENGER TO rl_ops_manager;
GRANT SELECT ON dbo.PAYMENT TO rl_ops_manager;
GRANT SELECT ON dbo.CANCELLATION TO rl_ops_manager;
GRANT SELECT ON dbo.RESCHEDULE_LOG TO rl_ops_manager;
GRANT SELECT ON dbo.CREDIT_ACCOUNT TO rl_ops_manager;
GRANT SELECT ON dbo.CREDIT_ENTRY TO rl_ops_manager;
GRANT SELECT ON dbo.CREDIT_USAGE TO rl_ops_manager;

/* Schedule / fare maintenance — INSERT + UPDATE only (no DELETE) */
GRANT INSERT, UPDATE ON dbo.FLIGHT TO rl_ops_manager;
GRANT INSERT, UPDATE ON dbo.SCHEDULED_FLIGHT TO rl_ops_manager;
GRANT INSERT, UPDATE ON dbo.SCHEDULED_FLIGHT_FARE TO rl_ops_manager;
GRANT INSERT, UPDATE ON dbo.FLIGHT_MEAL TO rl_ops_manager;
GRANT INSERT, UPDATE ON dbo.AIRCRAFT TO rl_ops_manager;
GRANT INSERT, UPDATE ON dbo.AIRCRAFT_CLASS_CAPACITY TO rl_ops_manager;
GO

/*============================================================================
  ROLE: rl_analyst
  Business reason: Reporting / read-only. Full-table SELECT for assignment
  queries, except personal-data columns that must stay hidden.
  Column-level DENY overrides a table-level GRANT SELECT for that column
  (SQL Server permission precedence: DENY wins).
============================================================================*/

GRANT SELECT ON dbo.COUNTRY TO rl_analyst;
GRANT SELECT ON dbo.TRAVEL_CLASS TO rl_analyst;
GRANT SELECT ON dbo.AGE_CATEGORY TO rl_analyst;
GRANT SELECT ON dbo.TRIP_TYPE TO rl_analyst;
GRANT SELECT ON dbo.RESERVATION_STATUS TO rl_analyst;
GRANT SELECT ON dbo.PAYMENT_METHOD TO rl_analyst;
GRANT SELECT ON dbo.MEAL_SERVICE_LEVEL TO rl_analyst;
GRANT SELECT ON dbo.MEAL TO rl_analyst;
GRANT SELECT ON dbo.AIRLINE TO rl_analyst;
GRANT SELECT ON dbo.CUSTOMER TO rl_analyst;
GRANT SELECT ON dbo.PASSENGER TO rl_analyst;
GRANT SELECT ON dbo.CITY TO rl_analyst;
GRANT SELECT ON dbo.AIRLINE_CLASS_POLICY TO rl_analyst;
GRANT SELECT ON dbo.AIRCRAFT TO rl_analyst;
GRANT SELECT ON dbo.CREDIT_ACCOUNT TO rl_analyst;
GRANT SELECT ON dbo.AIRPORT TO rl_analyst;
GRANT SELECT ON dbo.AIRCRAFT_CLASS_CAPACITY TO rl_analyst;
GRANT SELECT ON dbo.FLIGHT TO rl_analyst;
GRANT SELECT ON dbo.SCHEDULED_FLIGHT TO rl_analyst;
GRANT SELECT ON dbo.FLIGHT_MEAL TO rl_analyst;
GRANT SELECT ON dbo.SCHEDULED_FLIGHT_FARE TO rl_analyst;
GRANT SELECT ON dbo.BOOKING TO rl_analyst;
GRANT SELECT ON dbo.TICKET TO rl_analyst;
GRANT SELECT ON dbo.PAYMENT TO rl_analyst;
GRANT SELECT ON dbo.RESCHEDULE_LOG TO rl_analyst;
GRANT SELECT ON dbo.CANCELLATION TO rl_analyst;
GRANT SELECT ON dbo.CREDIT_ENTRY TO rl_analyst;
GRANT SELECT ON dbo.CREDIT_USAGE TO rl_analyst;

/* Indexed view — reporting only (not granted to agent/ops) */
GRANT SELECT ON dbo.vw_CreditEntryUsage TO rl_analyst;

/* Personal-data columns: DENY overrides table SELECT */
DENY SELECT ON dbo.CUSTOMER(email, phone) TO rl_analyst;
DENY SELECT ON dbo.PASSENGER(passport_number, date_of_birth) TO rl_analyst;
GO

PRINT N'02_grants.sql: role GRANT/DENY statements applied.';
GO
