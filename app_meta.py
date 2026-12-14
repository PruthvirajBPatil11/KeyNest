"""Plain-English descriptions shown in the Inspector drawer and the Database > Code tab."""

ACTIONS = {
 "lease_new": {
  "title": "Start a lease", "routine": "sp_create_lease",
  "steps": [
   "START TRANSACTION",
   "Read the unit's current rent and deposit",
   "INSERT a row into Leases (end date = start + the chosen number of months)",
   "BEFORE INSERT trigger trg_lease_validate: unit must be VACANT, tenant must not be FLAGGED, tenant may hold at most 2 active leases",
   "AFTER INSERT trigger trg_lease_occupy_unit: the unit becomes OCCUPIED",
   "INSERT the first Rent_Invoices row (trg_invoice_normalize tidies the month)",
   "COMMIT  (if any trigger rejects, the exit handler does ROLLBACK and nothing is saved)"]},
 "lease_end": {
  "title": "End a lease", "routine": "sp_end_lease",
  "steps": [
   "START TRANSACTION and lock the lease row",
   "Reject if the lease is not ACTIVE",
   "Add up unpaid rent (rent + late fee - paid) and mark those invoices SETTLED",
   "INSERT Lease_Settlements: refund = deposit - unpaid rent - damage charges (never below 0)",
   "UPDATE Leases to ENDED or TERMINATED (early move-out)",
   "AFTER UPDATE trigger trg_lease_release_unit: the unit becomes VACANT again",
   "COMMIT"]},
 "invoices": {
  "title": "Generate monthly invoices", "routine": "sp_generate_invoices",
  "steps": [
   "Find the first day of the chosen month",
   "INSERT ... SELECT one invoice for every ACTIVE lease that covers that month",
   "NOT EXISTS skips leases that already have an invoice for the month (safe to run twice)",
   "ROW_COUNT() is returned in the OUT parameter and written to Audit_Log"]},
 "overdue": {
  "title": "Mark overdue rent", "routine": "sp_mark_overdue",
  "steps": [
   "UPDATE Rent_Invoices: PENDING / PARTIAL invoices past their due date become OVERDUE with a 5% late fee",
   "AFTER UPDATE trigger trg_invoice_standing runs for each changed invoice: a tenant with 2 or more OVERDUE invoices becomes FLAGGED",
   "The number of changed rows is returned in the OUT parameter"]},
 "payment": {
  "title": "Record a payment", "routine": "sp_record_payment",
  "steps": [
   "START TRANSACTION",
   "If no amount is given, the full balance is taken from fn_invoice_balance",
   "INSERT a row into Payments",
   "BEFORE INSERT trigger trg_payment_validate: invoice exists, is not PAID / SETTLED, date not in the future, amount not above the balance",
   "AFTER INSERT trigger trg_payment_apply: amount_paid goes up and the invoice becomes PAID (or PARTIAL / stays OVERDUE)",
   "If an OVERDUE invoice is now PAID, trg_invoice_standing re-counts the tenant's overdue invoices and may restore GOOD standing",
   "COMMIT"]},
 "tenant_new": {
  "title": "Add a tenant", "routine": "trg_tenant_create_profile",
  "steps": [
   "Plain INSERT into Tenants (no procedure needed)",
   "AFTER INSERT trigger trg_tenant_create_profile creates the matching Tenant_Profile row, keeping the 1:1 relationship intact"]},
 "rent": {
  "title": "Change a unit's rent", "routine": "trg_unit_rent_audit",
  "steps": [
   "Plain UPDATE of Units.monthly_rent",
   "AFTER UPDATE trigger trg_unit_rent_audit writes the old and new rent to Audit_Log",
   "Running leases keep the rent they were signed with; only new leases use the new rent"]},
 "request_new": {
  "title": "Report a problem", "routine": "sp_raise_request",
  "steps": [
   "Check the title is not empty and the unit exists",
   "START TRANSACTION",
   "INSERT into Maintenance_Requests with status OPEN",
   "Write a line to Audit_Log, COMMIT"]},
 "request_update": {
  "title": "Update a repair", "routine": "sp_update_request",
  "steps": [
   "START TRANSACTION and UPDATE Maintenance_Requests",
   "BEFORE UPDATE trigger trg_request_validate: a vendor must be assigned, OPEN cannot jump straight to COMPLETED, completed requests cannot reopen; completion date is stamped",
   "AFTER UPDATE trigger trg_request_sync_unit: repairs on an EMPTY unit move it to MAINTENANCE and back to VACANT when all repairs finish",
   "COMMIT"]},
 "report_property": {
  "title": "Property report", "routine": "sp_property_report",
  "steps": [
   "Result set 1: the property's summary from the view v_property_occupancy",
   "Result set 2: every unit with its tenant, lease end and what the tenant owes (function fn_tenant_dues)"]},
 "report_tenant": {
  "title": "Tenant statement", "routine": "sp_tenant_statement",
  "steps": [
   "Result set 1: the tenant, their standing, total owed and number of overdue invoices (functions)",
   "Result set 2: every invoice of every lease the tenant has held, with its balance"]},
 "query":   {"title": "Run query", "routine": "", "steps": []},
 "console": {"title": "SQL console (read-only)", "routine": "", "steps": []},
}

CODE_NOTES = {
 "fn_invoice_balance": "Function: rent + late fee - amount paid for one invoice. Used by sp_record_payment and the statement.",
 "fn_tenant_overdue_count": "Function: number of OVERDUE invoices a tenant has. Used by trg_invoice_standing.",
 "fn_tenant_dues": "Function: total unpaid money of a tenant. Used by both report procedures.",
 "trg_tenant_create_profile": "AFTER INSERT on Tenants: creates the Tenant_Profile row (keeps the 1:1).",
 "trg_lease_validate": "BEFORE INSERT on Leases: rejects occupied or under-repair units, flagged tenants and tenants with 2 active leases.",
 "trg_lease_occupy_unit": "AFTER INSERT on Leases: the unit becomes OCCUPIED.",
 "trg_lease_release_unit": "AFTER UPDATE on Leases: when a lease ends the unit becomes VACANT (or MAINTENANCE if a repair is running).",
 "trg_invoice_normalize": "BEFORE INSERT on Rent_Invoices: forces the billing month to the 1st and the status to PENDING.",
 "trg_payment_validate": "BEFORE INSERT on Payments: rejects overpayment, paid / settled invoices and future dates.",
 "trg_payment_apply": "AFTER INSERT on Payments: adds to amount_paid and sets PAID / PARTIAL / OVERDUE.",
 "trg_invoice_standing": "AFTER UPDATE on Rent_Invoices: 2 or more overdue invoices flag the tenant, fewer unflags.",
 "trg_request_validate": "BEFORE UPDATE on Maintenance_Requests: needs a vendor, correct order of statuses, stamps the completion date.",
 "trg_request_sync_unit": "AFTER UPDATE on Maintenance_Requests: empty units go to MAINTENANCE during repairs.",
 "trg_unit_rent_audit": "AFTER UPDATE on Units: logs every rent change.",
 "sp_create_lease": "Procedure: starts a lease in a transaction and creates its first invoice.",
 "sp_end_lease": "Procedure: ends a lease, settles the deposit and writes the 1:1 Lease_Settlements row.",
 "sp_generate_invoices": "Procedure: creates one month's invoices for all active leases (OUT parameter = how many).",
 "sp_mark_overdue": "Procedure: flags late invoices OVERDUE and adds a 5% late fee.",
 "sp_record_payment": "Procedure: records a payment inside a transaction; triggers validate and apply it.",
 "sp_raise_request": "Procedure: raises a repair request.",
 "sp_update_request": "Procedure: moves a repair OPEN -> IN_PROGRESS -> COMPLETED.",
 "sp_property_report": "Procedure: two result sets, property summary and unit-by-unit rent roll.",
 "sp_tenant_statement": "Procedure: two result sets, tenant summary and all invoices.",
 "v_rent_roll": "View: active leases with what each tenant still owes.",
 "v_property_occupancy": "View: units, occupancy % and rent per property.",
 "v_tenant_dues": "View: each tenant's outstanding rent and standing.",
}
