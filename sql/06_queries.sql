-- =====================================================================
--  The 10 complex queries of KeyNest (generated from queries.py)
--  Workbench: run the whole file (Ctrl+Shift+Enter) and open the result tabs one by one,
--  or put the cursor inside one query and press Ctrl+Enter to run only that query.
-- =====================================================================
USE keynest;

-- Q1. Overdue rent and who owes it   [3-table JOIN, computed balance, DATEDIFF]
-- Tables: Rent_Invoices, Leases, Tenants
-- Which rent invoices are overdue, who owes them and for how many days?
SELECT t.name AS tenant, l.lease_id,
       DATE_FORMAT(i.billing_month, '%b %Y') AS month,
       i.due_date,
       i.amount_due + i.late_fee - i.amount_paid AS balance,
       DATEDIFF(CURDATE(), i.due_date) AS days_overdue
FROM Rent_Invoices i
JOIN Leases  l ON l.lease_id  = i.lease_id
JOIN Tenants t ON t.tenant_id = l.tenant_id
WHERE i.status = 'OVERDUE'
ORDER BY days_overdue DESC, balance DESC;

-- Q2. Occupancy of each property   [JOIN + GROUP BY + HAVING + conditional aggregate]
-- Tables: Properties, Units
-- For each property: how many units, how many are let, and the occupancy percentage?
SELECT p.name AS property, p.city,
       COUNT(u.unit_id)                       AS total_units,
       SUM(u.status = 'OCCUPIED')             AS let_units,
       ROUND(100 * SUM(u.status = 'OCCUPIED') / COUNT(u.unit_id), 1) AS occupancy_pct
FROM Properties p
JOIN Units u ON u.property_id = p.property_id
GROUP BY p.property_id, p.name, p.city
HAVING COUNT(u.unit_id) >= 4
ORDER BY occupancy_pct DESC;

-- Q3. Rent that was paid late   [2-table JOIN comparing a payment date with a due date]
-- Tables: Payments, Rent_Invoices
-- In which months did tenants pay after the due date, and how much money was that?
SELECT DATE_FORMAT(i.billing_month, '%Y-%m') AS month,
       COUNT(*)      AS late_payments,
       SUM(p.amount) AS paid_late,
       MAX(DATEDIFF(p.paid_on, i.due_date)) AS worst_delay_days
FROM Payments p
JOIN Rent_Invoices i ON i.invoice_id = p.invoice_id
WHERE p.paid_on > i.due_date
GROUP BY i.billing_month
ORDER BY i.billing_month DESC;

-- Q4. Vacant units priced above their building's average   [Correlated subquery in WHERE and in SELECT]
-- Tables: Units, Properties
-- Which empty units ask for more rent than the average unit of the same property?
SELECT p.name AS property, u.unit_no, u.bedrooms, u.monthly_rent,
       (SELECT ROUND(AVG(u2.monthly_rent))
        FROM Units u2
        WHERE u2.property_id = u.property_id) AS property_avg
FROM Units u
JOIN Properties p ON p.property_id = u.property_id
WHERE u.status = 'VACANT'
  AND u.monthly_rent > (SELECT AVG(u2.monthly_rent)
                        FROM Units u2
                        WHERE u2.property_id = u.property_id)
ORDER BY p.name, u.monthly_rent DESC;

-- Q5. Tenants who have never held a lease   [Correlated subquery with NOT EXISTS]
-- Tables: Tenants, Leases
-- Which registered tenants have never rented a unit (prospects)?
SELECT t.tenant_id, t.name, t.phone, t.occupation
FROM Tenants t
WHERE NOT EXISTS (
    SELECT 1
    FROM Leases l
    WHERE l.tenant_id = t.tenant_id
);

-- Q6. Rent earning and rent idle, per owner   [3-table JOIN, CASE inside SUM, COUNT DISTINCT]
-- Tables: Owners, Properties, Units
-- For each owner: how much monthly rent is earning and how much is sitting idle?
SELECT o.name AS owner,
       COUNT(DISTINCT p.property_id) AS properties,
       COUNT(u.unit_id)              AS units,
       SUM(CASE WHEN u.status = 'OCCUPIED' THEN u.monthly_rent ELSE 0 END) AS rent_earning,
       SUM(CASE WHEN u.status <> 'OCCUPIED' THEN u.monthly_rent ELSE 0 END) AS rent_idle
FROM Owners o
JOIN Properties p ON p.owner_id    = o.owner_id
JOIN Units      u ON u.property_id = p.property_id
GROUP BY o.owner_id, o.name
ORDER BY rent_earning DESC;

-- Q7. Vendors who billed at least Rs.1000   [JOIN + WHERE + GROUP BY + HAVING SUM]
-- Tables: Vendors, Maintenance_Requests
-- Which vendors have completed jobs worth Rs.1000 or more, and what is their average bill?
SELECT v.name AS vendor, v.trade,
       COUNT(*)           AS jobs_done,
       SUM(r.cost)        AS total_billed,
       ROUND(AVG(r.cost)) AS avg_bill
FROM Vendors v
JOIN Maintenance_Requests r ON r.vendor_id = v.vendor_id
WHERE r.status = 'COMPLETED'
GROUP BY v.vendor_id, v.name, v.trade
HAVING SUM(r.cost) >= 1000
ORDER BY total_billed DESC;

-- Q8. Units that keep having problems   [3-table JOIN, GROUP BY, HAVING, boolean SUM]
-- Tables: Properties, Units, Maintenance_Requests
-- Which units have raised two or more repair requests, and how many are still unresolved?
SELECT p.name AS property, u.unit_no,
       COUNT(r.request_id)                        AS requests,
       SUM(r.status <> 'COMPLETED')               AS still_open,
       SUM(r.priority IN ('HIGH', 'URGENT'))      AS serious,
       SUM(r.cost)                                AS repair_cost
FROM Properties p
JOIN Units u                 ON u.property_id = p.property_id
JOIN Maintenance_Requests r  ON r.unit_id     = u.unit_id
GROUP BY p.property_id, p.name, u.unit_id, u.unit_no
HAVING COUNT(r.request_id) >= 2
ORDER BY requests DESC, repair_cost DESC;

-- Q9. Leases ending in the next 60 days   [3-table JOIN, BETWEEN on dates, DATE_ADD]
-- Tables: Leases, Tenants, Units
-- Which active leases expire within 60 days, so the manager can start renewals?
SELECT t.name AS tenant, u.unit_no, l.end_date,
       DATEDIFF(l.end_date, CURDATE()) AS days_left,
       l.monthly_rent
FROM Leases l
JOIN Tenants t ON t.tenant_id = l.tenant_id
JOIN Units   u ON u.unit_id   = l.unit_id
WHERE l.status = 'ACTIVE'
  AND l.end_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL 60 DAY)
ORDER BY l.end_date;

-- Q10. Total dues per tenant (derived table)   [Derived table (subquery in FROM) + JOIN]
-- Tables: Tenants, Leases, Rent_Invoices
-- How much does each tenant owe in total, across all their unpaid invoices?
SELECT t.name AS tenant, d.open_invoices, d.total_due
FROM Tenants t
JOIN (SELECT l.tenant_id,
             COUNT(*) AS open_invoices,
             SUM(i.amount_due + i.late_fee - i.amount_paid) AS total_due
      FROM Leases l
      JOIN Rent_Invoices i ON i.lease_id = l.lease_id
      WHERE i.status IN ('PENDING', 'PARTIAL', 'OVERDUE')
      GROUP BY l.tenant_id) AS d ON d.tenant_id = t.tenant_id
ORDER BY d.total_due DESC;
