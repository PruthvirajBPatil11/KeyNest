-- =====================================================================
--  File 2 of 5 : INDEXES + VIEWS
-- =====================================================================
USE keynest;

-- Foreign-key columns are indexed automatically by InnoDB. These extra indexes serve the
-- searches the application performs most often.
CREATE INDEX idx_units_property_status ON Units(property_id, status);       -- vacancy search
CREATE INDEX idx_leases_status_end     ON Leases(status, end_date);         -- expiring leases
CREATE INDEX idx_invoices_status_due   ON Rent_Invoices(status, due_date);  -- overdue search
CREATE INDEX idx_payments_paid_on      ON Payments(paid_on);                -- collection reports
CREATE INDEX idx_requests_status       ON Maintenance_Requests(status, priority);

-- View 1 : every active lease with what the tenant still owes
CREATE VIEW v_rent_roll AS
SELECT l.lease_id, p.name AS property, u.unit_no, t.name AS tenant,
       l.monthly_rent, l.start_date, l.end_date,
       COALESCE(SUM(CASE WHEN i.status IN ('PENDING','PARTIAL','OVERDUE')
                         THEN i.amount_due + i.late_fee - i.amount_paid END), 0) AS outstanding
FROM Leases l
JOIN Units      u ON u.unit_id     = l.unit_id
JOIN Properties p ON p.property_id = u.property_id
JOIN Tenants    t ON t.tenant_id   = l.tenant_id
LEFT JOIN Rent_Invoices i ON i.lease_id = l.lease_id
WHERE l.status = 'ACTIVE'
GROUP BY l.lease_id, p.name, u.unit_no, t.name, l.monthly_rent, l.start_date, l.end_date;

-- View 2 : occupancy per property
CREATE VIEW v_property_occupancy AS
SELECT p.property_id, p.name AS property, p.city, o.name AS owner,
       COUNT(u.unit_id)                                   AS total_units,
       COALESCE(SUM(u.status = 'OCCUPIED'),    0)         AS occupied,
       COALESCE(SUM(u.status = 'VACANT'),      0)         AS vacant,
       COALESCE(SUM(u.status = 'MAINTENANCE'), 0)         AS under_repair,
       ROUND(100 * COALESCE(SUM(u.status = 'OCCUPIED'), 0) / NULLIF(COUNT(u.unit_id), 0), 1) AS occupancy_pct,
       COALESCE(SUM(u.monthly_rent), 0)                   AS potential_rent,
       COALESCE(SUM(CASE WHEN u.status = 'OCCUPIED' THEN u.monthly_rent END), 0) AS current_rent
FROM Properties p
JOIN Owners o        ON o.owner_id    = p.owner_id
LEFT JOIN Units u    ON u.property_id = p.property_id
GROUP BY p.property_id, p.name, p.city, o.name;

-- View 3 : each tenant's outstanding rent and standing
CREATE VIEW v_tenant_dues AS
SELECT t.tenant_id, t.name, tp.standing,
       COALESCE(SUM(CASE WHEN i.status IN ('PENDING','PARTIAL','OVERDUE')
                         THEN i.amount_due + i.late_fee - i.amount_paid END), 0) AS outstanding
FROM Tenants t
JOIN Tenant_Profile tp      ON tp.tenant_id = t.tenant_id
LEFT JOIN Leases l          ON l.tenant_id  = t.tenant_id
LEFT JOIN Rent_Invoices i   ON i.lease_id   = l.lease_id
GROUP BY t.tenant_id, t.name, tp.standing;
