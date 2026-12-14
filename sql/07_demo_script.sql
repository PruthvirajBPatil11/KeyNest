-- =====================================================================
--  KeyNest : LIVE DEMO SCRIPT  (everything here is expected to SUCCEED)
--  Run it top to bottom in MySQL Workbench (Ctrl+Shift+Enter) or step by step with Ctrl+Enter.
--  Re-run  python setup_db.py  before every demo to get fresh sample data.
-- =====================================================================
USE keynest;

-- ---------------------------------------------------------------------
-- PART 1.  The structure: tables, relationships, triggers, procedures
-- ---------------------------------------------------------------------
SHOW TABLES;                                          -- 12 tables

SELECT TABLE_NAME AS child_table, COLUMN_NAME AS foreign_key,
       REFERENCED_TABLE_NAME AS parent_table, REFERENCED_COLUMN_NAME AS parent_key
FROM information_schema.KEY_COLUMN_USAGE
WHERE TABLE_SCHEMA = 'keynest' AND REFERENCED_TABLE_NAME IS NOT NULL
ORDER BY parent_table, child_table;                   -- every 1:N / 1:1 link

SELECT EVENT_OBJECT_TABLE AS on_table, TRIGGER_NAME, ACTION_TIMING AS timing, EVENT_MANIPULATION AS event
FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'keynest'
ORDER BY on_table, timing DESC;                       -- 11 triggers

SELECT ROUTINE_TYPE AS type, ROUTINE_NAME AS name
FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = 'keynest'
ORDER BY type DESC, name;                             -- 9 procedures + 3 functions

-- ---------------------------------------------------------------------
-- PART 2.  Trigger: a new tenant gets a profile automatically  (1:1)
-- ---------------------------------------------------------------------
INSERT INTO Tenants (name, email, phone, occupation)
VALUES ('Demo Student', 'demo.student@mail.in', '9000011111', 'Student');
SET @tenant = LAST_INSERT_ID();

SELECT t.tenant_id, t.name, tp.standing, tp.id_proof_type
FROM Tenants t JOIN Tenant_Profile tp ON tp.tenant_id = t.tenant_id
WHERE t.tenant_id = @tenant;                          -- profile row exists, we never inserted it

-- ---------------------------------------------------------------------
-- PART 3.  Procedure + triggers: start a lease on a vacant unit
-- ---------------------------------------------------------------------
SELECT unit_id INTO @unit FROM Units WHERE status = 'VACANT' ORDER BY unit_id LIMIT 1;
SELECT unit_id, unit_no, monthly_rent, status AS status_before FROM Units WHERE unit_id = @unit;

CALL sp_create_lease(@tenant, @unit, NULL, 11, @lease);   -- NULL start = today, 11 months

SELECT unit_id, unit_no, status AS status_after FROM Units WHERE unit_id = @unit;   -- OCCUPIED by trigger
SELECT lease_id, start_date, end_date, monthly_rent, security_deposit, status FROM Leases WHERE lease_id = @lease;
SELECT invoice_id, billing_month, amount_due, due_date, status FROM Rent_Invoices WHERE lease_id = @lease;
SELECT source_name, message FROM Audit_Log ORDER BY log_id DESC LIMIT 4;            -- what the triggers wrote

-- ---------------------------------------------------------------------
-- PART 4.  Procedure + triggers: pay rent in two instalments
-- ---------------------------------------------------------------------
SELECT invoice_id INTO @inv FROM Rent_Invoices WHERE lease_id = @lease;

CALL sp_record_payment(@inv, 2000, 'UPI', 'DEMO-001', NULL, @pay);                  -- part payment
SELECT invoice_id, amount_due, amount_paid, status FROM Rent_Invoices WHERE invoice_id = @inv;   -- PARTIAL
SELECT fn_invoice_balance(@inv) AS balance_left;                                    -- user-defined function

CALL sp_record_payment(@inv, NULL, 'CASH', 'DEMO-002', NULL, @pay);                 -- NULL = pay the rest
SELECT invoice_id, amount_due, amount_paid, status FROM Rent_Invoices WHERE invoice_id = @inv;   -- PAID
SELECT payment_id, amount, method, reference FROM Payments WHERE invoice_id = @inv;

-- ---------------------------------------------------------------------
-- PART 5.  Trigger: tenants with 2+ overdue invoices are FLAGGED, and cleared when they pay
-- ---------------------------------------------------------------------
SELECT name, standing, fn_tenant_overdue_count(tenant_id) AS overdue_invoices
FROM v_tenant_dues WHERE name = 'Rohan Desai';                                      -- FLAGGED

SELECT i.invoice_id INTO @o1
FROM Rent_Invoices i JOIN Leases l ON l.lease_id = i.lease_id JOIN Tenants t ON t.tenant_id = l.tenant_id
WHERE t.name = 'Rohan Desai' AND i.status = 'OVERDUE' ORDER BY i.billing_month LIMIT 1;
CALL sp_record_payment(@o1, NULL, 'BANK_TRANSFER', 'DEMO-003', NULL, @pay);         -- clear his oldest debt

SELECT i.invoice_id INTO @o2
FROM Rent_Invoices i JOIN Leases l ON l.lease_id = i.lease_id JOIN Tenants t ON t.tenant_id = l.tenant_id
WHERE t.name = 'Rohan Desai' AND i.status = 'OVERDUE' ORDER BY i.billing_month LIMIT 1;
CALL sp_record_payment(@o2, NULL, 'BANK_TRANSFER', 'DEMO-004', NULL, @pay);         -- and the next one

SELECT name, standing, fn_tenant_overdue_count(tenant_id) AS overdue_invoices
FROM v_tenant_dues WHERE name = 'Rohan Desai';                                      -- standing restored once < 2 overdue
SELECT source_name, message FROM Audit_Log ORDER BY log_id DESC LIMIT 3;

-- ---------------------------------------------------------------------
-- PART 6.  Procedure with OUT parameter: end the lease and settle the deposit  (1:1 settlement)
-- ---------------------------------------------------------------------
CALL sp_end_lease(@lease, 1500, NULL, 'Demo move-out, scratch on door', @refund);
SELECT @refund AS deposit_refund;
SELECT lease_id, deposit_held, rent_dues_deducted, damage_charges, refund_amount, balance_payable
FROM Lease_Settlements WHERE lease_id = @lease;
SELECT lease_id, status FROM Leases WHERE lease_id = @lease;                        -- TERMINATED (left early)
SELECT unit_id, unit_no, status FROM Units WHERE unit_id = @unit;                   -- VACANT again, by trigger

-- ---------------------------------------------------------------------
-- PART 7.  Triggers: repairs on an empty unit take it off the market
-- ---------------------------------------------------------------------
CALL sp_raise_request(@unit, NULL, 'Repaint after move-out', 'Demo request', 'LOW', @req);
CALL sp_update_request(@req, 'IN_PROGRESS', 4, NULL);                                -- vendor 4 = painter
SELECT unit_no, status FROM Units WHERE unit_id = @unit;                            -- MAINTENANCE

CALL sp_update_request(@req, 'COMPLETED', NULL, 5500);
SELECT unit_no, status FROM Units WHERE unit_id = @unit;                            -- VACANT again
SELECT request_id, title, status, cost, raised_on, completed_on FROM Maintenance_Requests WHERE request_id = @req;

-- ---------------------------------------------------------------------
-- PART 8.  Views, functions and the two report procedures
-- ---------------------------------------------------------------------
SELECT * FROM v_property_occupancy;
SELECT * FROM v_rent_roll ORDER BY outstanding DESC LIMIT 5;
CALL sp_property_report(1);          -- two result sets: summary, then unit by unit
CALL sp_tenant_statement(11);        -- two result sets: tenant, then every invoice

-- ---------------------------------------------------------------------
-- PART 9.  Everything the triggers and procedures did during this demo
-- ---------------------------------------------------------------------
SELECT log_id, source_name, table_name, message FROM Audit_Log ORDER BY log_id DESC LIMIT 20;
