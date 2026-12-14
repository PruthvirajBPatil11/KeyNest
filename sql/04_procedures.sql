-- =====================================================================
--  File 4 of 5 : STORED PROCEDURES
-- =====================================================================
USE keynest;
DELIMITER $$

-- ---------------------------------------------------------------------
-- PROCEDURE 1 : start a lease (transaction; triggers validate and occupy the unit)
--   p_start NULL = today.  The first invoice is created straight away, due in 7 days.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_create_lease(
    IN  p_tenant   INT,
    IN  p_unit     INT,
    IN  p_start    DATE,
    IN  p_months   INT,
    OUT p_lease_id INT)
BEGIN
    DECLARE v_rent  DECIMAL(9,2);
    DECLARE v_dep   DECIMAL(10,2);
    DECLARE v_start DATE;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;                         -- hand the trigger's message back to the caller
    END;

    IF p_months IS NULL OR p_months < 1 OR p_months > 36 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_create_lease: lease term must be 1 to 36 months';
    END IF;
    SET v_start = COALESCE(p_start, CURDATE());

    START TRANSACTION;
        SELECT monthly_rent, security_deposit INTO v_rent, v_dep
        FROM Units WHERE unit_id = p_unit;
        IF v_rent IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_create_lease: unit does not exist';
        END IF;

        INSERT INTO Leases (unit_id, tenant_id, start_date, end_date, monthly_rent, security_deposit)
        VALUES (p_unit, p_tenant, v_start,
                DATE_SUB(DATE_ADD(v_start, INTERVAL p_months MONTH), INTERVAL 1 DAY), v_rent, v_dep);
        SET p_lease_id = LAST_INSERT_ID();

        INSERT INTO Rent_Invoices (lease_id, billing_month, amount_due, due_date)
        VALUES (p_lease_id, v_start, v_rent, DATE_ADD(v_start, INTERVAL 7 DAY));
    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 2 : end a lease and settle the security deposit
--   unpaid rent is taken from the deposit, damage charges too; whatever is left is refunded.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_end_lease(
    IN  p_lease    INT,
    IN  p_damage   DECIMAL(10,2),
    IN  p_move_out DATE,
    IN  p_remarks  VARCHAR(100),
    OUT p_refund   DECIMAL(10,2))
BEGIN
    DECLARE v_status VARCHAR(12);
    DECLARE v_dep    DECIMAL(10,2);
    DECLARE v_end    DATE;
    DECLARE v_dues   DECIMAL(10,2);
    DECLARE v_out    DATE;
    DECLARE v_damage DECIMAL(10,2);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET v_damage = COALESCE(p_damage, 0);
    SET v_out    = COALESCE(p_move_out, CURDATE());

    START TRANSACTION;
        SELECT status, security_deposit, end_date INTO v_status, v_dep, v_end
        FROM Leases WHERE lease_id = p_lease FOR UPDATE;

        IF v_status IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_end_lease: lease does not exist';
        END IF;
        IF v_status <> 'ACTIVE' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_end_lease: this lease has already ended';
        END IF;
        IF v_damage < 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_end_lease: damage charges cannot be negative';
        END IF;

        SELECT COALESCE(SUM(amount_due + late_fee - amount_paid), 0) INTO v_dues
        FROM Rent_Invoices
        WHERE lease_id = p_lease AND status IN ('PENDING','PARTIAL','OVERDUE');

        UPDATE Rent_Invoices SET status = 'SETTLED'
        WHERE lease_id = p_lease AND status IN ('PENDING','PARTIAL','OVERDUE');

        INSERT INTO Lease_Settlements
               (lease_id, moved_out_on, deposit_held, rent_dues_deducted, damage_charges,
                refund_amount, balance_payable, remarks)
        VALUES (p_lease, v_out, v_dep, v_dues, v_damage,
                GREATEST(v_dep - v_dues - v_damage, 0),
                GREATEST(v_dues + v_damage - v_dep, 0), p_remarks);

        SET p_refund = GREATEST(v_dep - v_dues - v_damage, 0);

        UPDATE Leases SET status = IF(v_out < v_end, 'TERMINATED', 'ENDED')
        WHERE lease_id = p_lease;

        INSERT INTO Audit_Log (source_name, table_name, message)
        VALUES ('sp_end_lease', 'Lease_Settlements',
                CONCAT('Lease #', p_lease, ' settled: deposit Rs.', v_dep, ', dues Rs.', v_dues,
                       ', damage Rs.', v_damage, ', refund Rs.', p_refund));
    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 3 : create the rent invoice of one month for every active lease
--   p_month NULL = this month.  Safe to run twice (NOT EXISTS skips existing invoices).
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_generate_invoices(IN p_month DATE, OUT p_count INT)
BEGIN
    DECLARE v_day   DATE;
    DECLARE v_first DATE;

    SET v_day   = COALESCE(p_month, CURDATE());
    SET v_first = DATE_SUB(v_day, INTERVAL DAYOFMONTH(v_day) - 1 DAY);

    INSERT INTO Rent_Invoices (lease_id, billing_month, amount_due, due_date)
    SELECT l.lease_id, v_first, l.monthly_rent, DATE_ADD(v_first, INTERVAL l.rent_due_day - 1 DAY)
    FROM Leases l
    WHERE l.status = 'ACTIVE'
      AND l.start_date <= LAST_DAY(v_first)
      AND l.end_date   >= v_first
      AND NOT EXISTS (SELECT 1 FROM Rent_Invoices i
                      WHERE i.lease_id = l.lease_id AND i.billing_month = v_first);
    SET p_count = ROW_COUNT();

    INSERT INTO Audit_Log (source_name, table_name, message)
    VALUES ('sp_generate_invoices', 'Rent_Invoices',
            CONCAT(p_count, ' invoice(s) created for ', DATE_FORMAT(v_first, '%b %Y')));
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 4 : mark late invoices OVERDUE and add a 5% late fee
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_mark_overdue(OUT p_count INT)
BEGIN
    UPDATE Rent_Invoices
    SET status = 'OVERDUE', late_fee = ROUND(amount_due * 0.05, 2)
    WHERE status IN ('PENDING','PARTIAL') AND due_date < CURDATE();
    SET p_count = ROW_COUNT();

    INSERT INTO Audit_Log (source_name, table_name, message)
    VALUES ('sp_mark_overdue', 'Rent_Invoices',
            CONCAT(p_count, ' invoice(s) marked OVERDUE with a 5% late fee'));
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 5 : record a rent payment (p_amount NULL = pay the full balance)
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_record_payment(
    IN  p_invoice    INT,
    IN  p_amount     DECIMAL(9,2),
    IN  p_method     VARCHAR(15),
    IN  p_reference  VARCHAR(40),
    IN  p_date       DATE,
    OUT p_payment_id INT)
BEGIN
    DECLARE v_amount DECIMAL(9,2);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        SET v_amount = COALESCE(p_amount, fn_invoice_balance(p_invoice));
        IF v_amount <= 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_record_payment: nothing to pay on this invoice';
        END IF;

        INSERT INTO Payments (invoice_id, amount, paid_on, method, reference)
        VALUES (p_invoice, v_amount, COALESCE(p_date, CURDATE()), COALESCE(p_method, 'UPI'), p_reference);
        SET p_payment_id = LAST_INSERT_ID();
    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 6 : raise a repair request
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_raise_request(
    IN  p_unit       INT,
    IN  p_tenant     INT,
    IN  p_title      VARCHAR(80),
    IN  p_desc       VARCHAR(255),
    IN  p_priority   VARCHAR(10),
    OUT p_request_id INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_title IS NULL OR TRIM(p_title) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_raise_request: please give the problem a title';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM Units WHERE unit_id = p_unit) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_raise_request: unit does not exist';
    END IF;

    START TRANSACTION;
        INSERT INTO Maintenance_Requests (unit_id, tenant_id, title, description, priority, raised_on)
        VALUES (p_unit, p_tenant, TRIM(p_title), p_desc, COALESCE(p_priority, 'MEDIUM'), CURDATE());
        SET p_request_id = LAST_INSERT_ID();

        INSERT INTO Audit_Log (source_name, table_name, message)
        VALUES ('sp_raise_request', 'Maintenance_Requests',
                CONCAT('Request #', p_request_id, ' raised for unit #', p_unit, ': ', TRIM(p_title)));
    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 7 : move a repair request forward (OPEN -> IN_PROGRESS -> COMPLETED)
--   NULL vendor / cost keep the current values. Triggers enforce the rules.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_update_request(
    IN p_request INT,
    IN p_status  VARCHAR(12),
    IN p_vendor  INT,
    IN p_cost    DECIMAL(9,2))
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF NOT EXISTS (SELECT 1 FROM Maintenance_Requests WHERE request_id = p_request) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'sp_update_request: request does not exist';
    END IF;

    START TRANSACTION;
        UPDATE Maintenance_Requests
        SET status    = p_status,
            vendor_id = COALESCE(p_vendor, vendor_id),
            cost      = COALESCE(p_cost, cost)
        WHERE request_id = p_request;

        INSERT INTO Audit_Log (source_name, table_name, message)
        VALUES ('sp_update_request', 'Maintenance_Requests',
                CONCAT('Request #', p_request, ' is now ', p_status));
    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 8 : property report (two result sets: the summary, then unit by unit)
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_property_report(IN p_property INT)
BEGIN
    SELECT property, city, owner, total_units, occupied, vacant, under_repair,
           occupancy_pct, potential_rent, current_rent
    FROM v_property_occupancy WHERE property_id = p_property;

    SELECT u.unit_no, u.floor_no, u.bedrooms, u.monthly_rent, u.status,
           t.name AS tenant, l.end_date AS lease_ends,
           COALESCE(fn_tenant_dues(t.tenant_id), 0) AS tenant_owes
    FROM Units u
    LEFT JOIN Leases  l ON l.unit_id = u.unit_id AND l.status = 'ACTIVE'
    LEFT JOIN Tenants t ON t.tenant_id = l.tenant_id
    WHERE u.property_id = p_property
    ORDER BY u.floor_no, u.unit_no;
END$$

-- ---------------------------------------------------------------------
-- PROCEDURE 9 : tenant statement (two result sets: the tenant, then every invoice)
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_tenant_statement(IN p_tenant INT)
BEGIN
    SELECT t.name, t.phone, tp.standing, fn_tenant_dues(t.tenant_id) AS total_owed,
           fn_tenant_overdue_count(t.tenant_id) AS overdue_invoices
    FROM Tenants t JOIN Tenant_Profile tp ON tp.tenant_id = t.tenant_id
    WHERE t.tenant_id = p_tenant;

    SELECT i.invoice_id, u.unit_no, DATE_FORMAT(i.billing_month, '%b %Y') AS month,
           i.due_date, i.amount_due, i.late_fee, i.amount_paid,
           fn_invoice_balance(i.invoice_id) AS balance, i.status
    FROM Rent_Invoices i
    JOIN Leases l ON l.lease_id = i.lease_id
    JOIN Units  u ON u.unit_id  = l.unit_id
    WHERE l.tenant_id = p_tenant
    ORDER BY i.billing_month DESC;
END$$

DELIMITER ;
