-- =====================================================================
--  KeyNest : REJECTION DEMO  (every statement below is EXPECTED TO FAIL)
--  This is the proof that the rules live inside the database, not in the web page.
--  Workbench stops a script at the first error, so run these ONE AT A TIME (Ctrl+Enter),
--  or run the whole file from a terminal with:   mysql -u root -p --force keynest < sql/08_rejection_demo.sql
-- =====================================================================
USE keynest;

SELECT tenant_id INTO @flagged   FROM Tenant_Profile WHERE standing = 'FLAGGED' LIMIT 1;
SELECT tenant_id INTO @good      FROM Tenant_Profile WHERE standing = 'GOOD' ORDER BY tenant_id DESC LIMIT 1;
SELECT unit_id   INTO @vacant    FROM Units WHERE status = 'VACANT'      ORDER BY unit_id LIMIT 1;
SELECT unit_id   INTO @occupied  FROM Units WHERE status = 'OCCUPIED'    ORDER BY unit_id LIMIT 1;
SELECT unit_id   INTO @repair    FROM Units WHERE status = 'MAINTENANCE' ORDER BY unit_id LIMIT 1;
SELECT invoice_id INTO @paid_inv FROM Rent_Invoices WHERE status = 'PAID' ORDER BY invoice_id LIMIT 1;
SELECT invoice_id INTO @open_inv FROM Rent_Invoices WHERE status = 'OVERDUE' ORDER BY invoice_id LIMIT 1;
SELECT request_id INTO @open_req FROM Maintenance_Requests WHERE status = 'OPEN' ORDER BY request_id LIMIT 1;

-- 1. A FLAGGED tenant cannot rent        -> trg_lease_validate
CALL sp_create_lease(@flagged, @vacant, NULL, 11, @l);

-- 2. An occupied unit cannot be let again -> trg_lease_validate
CALL sp_create_lease(@good, @occupied, NULL, 11, @l);

-- 3. A unit under repair cannot be let    -> trg_lease_validate
CALL sp_create_lease(@good, @repair, NULL, 11, @l);

-- 4. Even a raw INSERT that skips the procedure is stopped by the trigger
INSERT INTO Leases (unit_id, tenant_id, start_date, end_date, monthly_rent, security_deposit)
VALUES (@occupied, @good, CURDATE(), DATE_ADD(CURDATE(), INTERVAL 6 MONTH), 10000, 30000);

-- 5. Paying more than the balance         -> trg_payment_validate
CALL sp_record_payment(@open_inv, 500000, 'UPI', 'TOO-MUCH', NULL, @p);     -- far more than the invoice

-- 6. Paying an invoice that is already PAID -> trg_payment_validate
CALL sp_record_payment(@paid_inv, 100, 'UPI', 'AGAIN', NULL, @p);

-- 7. Completing a repair that never started -> trg_request_validate
CALL sp_update_request(@open_req, 'COMPLETED', 1, 500);

-- 8. Starting work without a vendor         -> trg_request_validate
CALL sp_update_request(@open_req, 'IN_PROGRESS', NULL, NULL);

-- 9. A CHECK constraint: rent must be positive
UPDATE Units SET monthly_rent = -1 WHERE unit_id = @vacant;

-- 10. A procedure's own validation: lease term out of range
CALL sp_create_lease(@good, @vacant, NULL, 99, @l);

-- 11. Nothing was saved by any of the above
SELECT COUNT(*) AS leases_for_flagged_tenant FROM Leases WHERE tenant_id = @flagged AND status = 'ACTIVE' AND unit_id = @vacant;
