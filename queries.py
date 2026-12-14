"""The 10 complex SQL queries of the project (each uses 2 or 3 tables).
Single source of truth: the web app, sql/06_queries.sql and docs/QUERIES.md all come from here.
Run  python export_docs.py  after editing."""

QUERIES = [
 {
  "id": 1, "title": "Overdue rent and who owes it",
  "concept": "3-table JOIN, computed balance, DATEDIFF",
  "tables": ["Rent_Invoices", "Leases", "Tenants"],
  "question": "Which rent invoices are overdue, who owes them and for how many days?",
  "sql": """SELECT t.name AS tenant, l.lease_id,
       DATE_FORMAT(i.billing_month, '%b %Y') AS month,
       i.due_date,
       i.amount_due + i.late_fee - i.amount_paid AS balance,
       DATEDIFF(CURDATE(), i.due_date) AS days_overdue
FROM Rent_Invoices i
JOIN Leases  l ON l.lease_id  = i.lease_id
JOIN Tenants t ON t.tenant_id = l.tenant_id
WHERE i.status = 'OVERDUE'
ORDER BY days_overdue DESC, balance DESC;""",
  "explain": [
   "Rent_Invoices holds one row per lease per month; we start there.",
   "JOIN Leases finds the lease, and JOIN Tenants turns the lease into a tenant name.",
   "WHERE keeps only invoices already marked OVERDUE.",
   "balance = rent + late fee - amount paid; DATEDIFF counts days past the due date; the oldest debt is listed first."],
 },
 {
  "id": 2, "title": "Occupancy of each property",
  "concept": "JOIN + GROUP BY + HAVING + conditional aggregate",
  "tables": ["Properties", "Units"],
  "question": "For each property: how many units, how many are let, and the occupancy percentage?",
  "sql": """SELECT p.name AS property, p.city,
       COUNT(u.unit_id)                       AS total_units,
       SUM(u.status = 'OCCUPIED')             AS let_units,
       ROUND(100 * SUM(u.status = 'OCCUPIED') / COUNT(u.unit_id), 1) AS occupancy_pct
FROM Properties p
JOIN Units u ON u.property_id = p.property_id
GROUP BY p.property_id, p.name, p.city
HAVING COUNT(u.unit_id) >= 4
ORDER BY occupancy_pct DESC;""",
  "explain": [
   "Every unit is joined to the property it belongs to.",
   "GROUP BY gives one summary row per property.",
   "SUM(status = 'OCCUPIED') adds 1 for each let unit (a true comparison counts as 1).",
   "HAVING keeps only properties with 4 or more units; it filters groups, whereas WHERE filters rows."],
 },
 {
  "id": 3, "title": "Rent that was paid late",
  "concept": "2-table JOIN comparing a payment date with a due date",
  "tables": ["Payments", "Rent_Invoices"],
  "question": "In which months did tenants pay after the due date, and how much money was that?",
  "sql": """SELECT DATE_FORMAT(i.billing_month, '%Y-%m') AS month,
       COUNT(*)      AS late_payments,
       SUM(p.amount) AS paid_late,
       MAX(DATEDIFF(p.paid_on, i.due_date)) AS worst_delay_days
FROM Payments p
JOIN Rent_Invoices i ON i.invoice_id = p.invoice_id
WHERE p.paid_on > i.due_date
GROUP BY i.billing_month
ORDER BY i.billing_month DESC;""",
  "explain": [
   "Each payment is matched with the invoice it pays.",
   "WHERE compares two columns from different tables: paid_on is later than due_date.",
   "GROUP BY billing month counts those late payments and adds up the money.",
   "MAX(DATEDIFF(...)) shows the longest delay in each month."],
 },
 {
  "id": 4, "title": "Vacant units priced above their building's average",
  "concept": "Correlated subquery in WHERE and in SELECT",
  "tables": ["Units", "Properties"],
  "question": "Which empty units ask for more rent than the average unit of the same property?",
  "sql": """SELECT p.name AS property, u.unit_no, u.bedrooms, u.monthly_rent,
       (SELECT ROUND(AVG(u2.monthly_rent))
        FROM Units u2
        WHERE u2.property_id = u.property_id) AS property_avg
FROM Units u
JOIN Properties p ON p.property_id = u.property_id
WHERE u.status = 'VACANT'
  AND u.monthly_rent > (SELECT AVG(u2.monthly_rent)
                        FROM Units u2
                        WHERE u2.property_id = u.property_id)
ORDER BY p.name, u.monthly_rent DESC;""",
  "explain": [
   "The inner query is correlated: u2.property_id = u.property_id refers to the outer row.",
   "For each vacant unit it works out the average rent of that unit's own property.",
   "WHERE keeps the vacant units that cost more than that average.",
   "The same subquery in SELECT displays the average next to each result."],
 },
 {
  "id": 5, "title": "Tenants who have never held a lease",
  "concept": "Correlated subquery with NOT EXISTS",
  "tables": ["Tenants", "Leases"],
  "question": "Which registered tenants have never rented a unit (prospects)?",
  "sql": """SELECT t.tenant_id, t.name, t.phone, t.occupation
FROM Tenants t
WHERE NOT EXISTS (
    SELECT 1
    FROM Leases l
    WHERE l.tenant_id = t.tenant_id
);""",
  "explain": [
   "For each tenant, the inner query looks for at least one lease.",
   "It is correlated: l.tenant_id = t.tenant_id uses the outer row.",
   "NOT EXISTS is true only when the inner query finds nothing, so these tenants never rented a unit."],
 },
 {
  "id": 6, "title": "Rent earning and rent idle, per owner",
  "concept": "3-table JOIN, CASE inside SUM, COUNT DISTINCT",
  "tables": ["Owners", "Properties", "Units"],
  "question": "For each owner: how much monthly rent is earning and how much is sitting idle?",
  "sql": """SELECT o.name AS owner,
       COUNT(DISTINCT p.property_id) AS properties,
       COUNT(u.unit_id)              AS units,
       SUM(CASE WHEN u.status = 'OCCUPIED' THEN u.monthly_rent ELSE 0 END) AS rent_earning,
       SUM(CASE WHEN u.status <> 'OCCUPIED' THEN u.monthly_rent ELSE 0 END) AS rent_idle
FROM Owners o
JOIN Properties p ON p.owner_id    = o.owner_id
JOIN Units      u ON u.property_id = p.property_id
GROUP BY o.owner_id, o.name
ORDER BY rent_earning DESC;""",
  "explain": [
   "Owners -> Properties -> Units is a chain of 1:N relationships.",
   "CASE inside SUM adds a unit's rent only when it matches the condition.",
   "Let units add up to rent_earning; vacant and under-repair units add up to rent_idle.",
   "COUNT(DISTINCT property_id) avoids counting a property once per unit."],
 },
 {
  "id": 7, "title": "Vendors who billed at least Rs.1000",
  "concept": "JOIN + WHERE + GROUP BY + HAVING SUM",
  "tables": ["Vendors", "Maintenance_Requests"],
  "question": "Which vendors have completed jobs worth Rs.1000 or more, and what is their average bill?",
  "sql": """SELECT v.name AS vendor, v.trade,
       COUNT(*)           AS jobs_done,
       SUM(r.cost)        AS total_billed,
       ROUND(AVG(r.cost)) AS avg_bill
FROM Vendors v
JOIN Maintenance_Requests r ON r.vendor_id = v.vendor_id
WHERE r.status = 'COMPLETED'
GROUP BY v.vendor_id, v.name, v.trade
HAVING SUM(r.cost) >= 1000
ORDER BY total_billed DESC;""",
  "explain": [
   "WHERE removes jobs that are not completed BEFORE grouping.",
   "GROUP BY vendor, then COUNT, SUM and AVG describe their completed jobs.",
   "HAVING SUM(cost) >= 1000 removes small vendors AFTER grouping."],
 },
 {
  "id": 8, "title": "Units that keep having problems",
  "concept": "3-table JOIN, GROUP BY, HAVING, boolean SUM",
  "tables": ["Properties", "Units", "Maintenance_Requests"],
  "question": "Which units have raised two or more repair requests, and how many are still unresolved?",
  "sql": """SELECT p.name AS property, u.unit_no,
       COUNT(r.request_id)                        AS requests,
       SUM(r.status <> 'COMPLETED')               AS still_open,
       SUM(r.priority IN ('HIGH', 'URGENT'))      AS serious,
       SUM(r.cost)                                AS repair_cost
FROM Properties p
JOIN Units u                 ON u.property_id = p.property_id
JOIN Maintenance_Requests r  ON r.unit_id     = u.unit_id
GROUP BY p.property_id, p.name, u.unit_id, u.unit_no
HAVING COUNT(r.request_id) >= 2
ORDER BY requests DESC, repair_cost DESC;""",
  "explain": [
   "Property -> Unit -> Repair request: three tables joined in a chain.",
   "GROUP BY unit puts all of a unit's requests in one group.",
   "SUM of a true/false test counts the rows that pass it (still open, high priority).",
   "HAVING >= 2 keeps only units with repeated problems."],
 },
 {
  "id": 9, "title": "Leases ending in the next 60 days",
  "concept": "3-table JOIN, BETWEEN on dates, DATE_ADD",
  "tables": ["Leases", "Tenants", "Units"],
  "question": "Which active leases expire within 60 days, so the manager can start renewals?",
  "sql": """SELECT t.name AS tenant, u.unit_no, l.end_date,
       DATEDIFF(l.end_date, CURDATE()) AS days_left,
       l.monthly_rent
FROM Leases l
JOIN Tenants t ON t.tenant_id = l.tenant_id
JOIN Units   u ON u.unit_id   = l.unit_id
WHERE l.status = 'ACTIVE'
  AND l.end_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL 60 DAY)
ORDER BY l.end_date;""",
  "explain": [
   "A lease row is joined to its tenant and its unit for readable names.",
   "BETWEEN today AND today + 60 days keeps leases that end soon.",
   "DATEDIFF(end_date, CURDATE()) is the countdown; the soonest expiry is first."],
 },
 {
  "id": 10, "title": "Total dues per tenant (derived table)",
  "concept": "Derived table (subquery in FROM) + JOIN",
  "tables": ["Tenants", "Leases", "Rent_Invoices"],
  "question": "How much does each tenant owe in total, across all their unpaid invoices?",
  "sql": """SELECT t.name AS tenant, d.open_invoices, d.total_due
FROM Tenants t
JOIN (SELECT l.tenant_id,
             COUNT(*) AS open_invoices,
             SUM(i.amount_due + i.late_fee - i.amount_paid) AS total_due
      FROM Leases l
      JOIN Rent_Invoices i ON i.lease_id = l.lease_id
      WHERE i.status IN ('PENDING', 'PARTIAL', 'OVERDUE')
      GROUP BY l.tenant_id) AS d ON d.tenant_id = t.tenant_id
ORDER BY d.total_due DESC;""",
  "explain": [
   "The inner query (a derived table named d) totals the unpaid invoices of every tenant id.",
   "The outer query joins d back to Tenants to show names.",
   "Because d is built first, the outer query stays simple: no GROUP BY is needed there."],
 },
]
