-- =====================================================================
--  File 3 of 5 : FUNCTIONS + TRIGGERS
--  (needs DELIMITER support: MySQL Workbench, the mysql CLI, or setup_db.py)
-- =====================================================================
USE keynest;
DELIMITER $$

-- ---------------------------------------------------------------------
-- fn_invoice_balance : what is still unpaid on one invoice (rent + late fee - paid)
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_invoice_balance(p_invoice INT) RETURNS DECIMAL(10,2)
READS SQL DATA
BEGIN
    DECLARE v_bal DECIMAL(10,2);
    SELECT amount_due + late_fee - amount_paid INTO v_bal
    FROM Rent_Invoices WHERE invoice_id = p_invoice;
    RETURN COALESCE(v_bal, 0);
END$$

-- ---------------------------------------------------------------------
-- fn_tenant_overdue_count : how many OVERDUE invoices a tenant has (across all leases)
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_tenant_overdue_count(p_tenant INT) RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_n INT;
    SELECT COUNT(*) INTO v_n
    FROM Rent_Invoices i JOIN Leases l ON l.lease_id = i.lease_id
    WHERE l.tenant_id = p_tenant AND i.status = 'OVERDUE';
    RETURN v_n;
END$$

-- ---------------------------------------------------------------------
-- fn_tenant_dues : total money a tenant still owes
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_tenant_dues(p_tenant INT) RETURNS DECIMAL(10,2)
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(10,2);
    SELECT COALESCE(SUM(i.amount_due + i.late_fee - i.amount_paid), 0) INTO v_total
    FROM Rent_Invoices i JOIN Leases l ON l.lease_id = i.lease_id
    WHERE l.tenant_id = p_tenant AND i.status IN ('PENDING','PARTIAL','OVERDUE');
    RETURN v_total;
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 1 : every new tenant automatically gets a profile row (keeps the 1:1 intact)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_tenant_create_profile
AFTER INSERT ON Tenants FOR EACH ROW
BEGIN
    INSERT INTO Tenant_Profile (tenant_id) VALUES (NEW.tenant_id);
    INSERT INTO Audit_Log (source_name, table_name, message)
    VALUES ('trg_tenant_create_profile', 'Tenant_Profile',
            CONCAT('Profile row auto-created for tenant ', NEW.name));
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 2 : validate a new lease BEFORE it is stored
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_lease_validate
BEFORE INSERT ON Leases FOR EACH ROW
BEGIN
    DECLARE v_ustatus  VARCHAR(12);
    DECLARE v_standing VARCHAR(8);
    DECLARE v_active   INT;

    -- FOR UPDATE locks the unit row so two managers cannot let the same flat together
    SELECT status INTO v_ustatus FROM Units WHERE unit_id = NEW.unit_id FOR UPDATE;
    IF v_ustatus IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_lease_validate: unit does not exist';
    END IF;
    IF v_ustatus = 'OCCUPIED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_lease_validate: this unit is already let to another tenant';
    END IF;
    IF v_ustatus = 'MAINTENANCE' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_lease_validate: this unit is under repair and cannot be let yet';
    END IF;

    SELECT standing INTO v_standing FROM Tenant_Profile WHERE tenant_id = NEW.tenant_id;
    IF v_standing IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_lease_validate: tenant does not exist';
    END IF;
    IF v_standing = 'FLAGGED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_lease_validate: tenant is FLAGGED for repeated overdue rent';
    END IF;

    SELECT COUNT(*) INTO v_active FROM Leases
    WHERE tenant_id = NEW.tenant_id AND status = 'ACTIVE';
    IF v_active >= 2 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_lease_validate: tenant already holds 2 active leases';
    END IF;

    SET NEW.status = 'ACTIVE';
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 3 : once a lease is stored, mark the unit OCCUPIED
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_lease_occupy_unit
AFTER INSERT ON Leases FOR EACH ROW
BEGIN
    UPDATE Units SET status = 'OCCUPIED' WHERE unit_id = NEW.unit_id;
    INSERT INTO Audit_Log (source_name, table_name, message)
    VALUES ('trg_lease_occupy_unit', 'Units',
            CONCAT('Unit #', NEW.unit_id, ' is now OCCUPIED (lease #', NEW.lease_id, ')'));
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 4 : when a lease ends, free the unit (or send it to repair if work is going on)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_lease_release_unit
AFTER UPDATE ON Leases FOR EACH ROW
BEGIN
    DECLARE v_busy INT;
    IF OLD.status = 'ACTIVE' AND NEW.status IN ('ENDED','TERMINATED') THEN
        SELECT COUNT(*) INTO v_busy FROM Maintenance_Requests
        WHERE unit_id = NEW.unit_id AND status = 'IN_PROGRESS';

        UPDATE Units SET status = IF(v_busy > 0, 'MAINTENANCE', 'VACANT')
        WHERE unit_id = NEW.unit_id AND status = 'OCCUPIED';

        INSERT INTO Audit_Log (source_name, table_name, message)
        VALUES ('trg_lease_release_unit', 'Units',
                CONCAT('Unit #', NEW.unit_id, ' released, lease #', NEW.lease_id, ' is ', NEW.status));
    END IF;
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 5 : tidy every invoice's billing month to the 1st of the month
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_invoice_normalize
BEFORE INSERT ON Rent_Invoices FOR EACH ROW
BEGIN
    SET NEW.billing_month = DATE_SUB(NEW.billing_month, INTERVAL DAYOFMONTH(NEW.billing_month) - 1 DAY);
    SET NEW.status = 'PENDING';
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 6 : validate a payment BEFORE it is stored
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_payment_validate
BEFORE INSERT ON Payments FOR EACH ROW
BEGIN
    DECLARE v_status VARCHAR(10);
    DECLARE v_bal    DECIMAL(10,2);
    DECLARE v_msg    VARCHAR(120);

    SELECT status, amount_due + late_fee - amount_paid INTO v_status, v_bal
    FROM Rent_Invoices WHERE invoice_id = NEW.invoice_id FOR UPDATE;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_payment_validate: invoice does not exist';
    END IF;
    IF v_status = 'PAID' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_payment_validate: this invoice is already fully paid';
    END IF;
    IF v_status = 'SETTLED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_payment_validate: this invoice was settled against the security deposit';
    END IF;
    IF NEW.paid_on > CURDATE() THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_payment_validate: payment date cannot be in the future';
    END IF;
    IF NEW.amount > v_bal THEN
        SET v_msg = CONCAT('trg_payment_validate: amount is more than the balance due (Rs.', v_bal, ')');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;      -- MESSAGE_TEXT needs a variable, not an expression
    END IF;
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 7 : after a payment, update the invoice (paid amount and PAID / PARTIAL status)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_payment_apply
AFTER INSERT ON Payments FOR EACH ROW
BEGIN
    DECLARE v_due    DECIMAL(10,2);
    DECLARE v_paid   DECIMAL(10,2);
    DECLARE v_status VARCHAR(10);
    DECLARE v_new    VARCHAR(10);

    SELECT amount_due + late_fee, amount_paid, status INTO v_due, v_paid, v_status
    FROM Rent_Invoices WHERE invoice_id = NEW.invoice_id;

    IF v_paid + NEW.amount >= v_due THEN
        SET v_new = 'PAID';
    ELSEIF v_status = 'OVERDUE' THEN
        SET v_new = 'OVERDUE';            -- still late until it is cleared in full
    ELSE
        SET v_new = 'PARTIAL';
    END IF;

    UPDATE Rent_Invoices SET amount_paid = v_paid + NEW.amount, status = v_new
    WHERE invoice_id = NEW.invoice_id;

    INSERT INTO Audit_Log (source_name, table_name, message)
    VALUES ('trg_payment_apply', 'Rent_Invoices',
            CONCAT('Invoice #', NEW.invoice_id, ' received Rs.', NEW.amount, ' and is now ', v_new));
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 8 : flag a tenant with 2+ overdue invoices, unflag when they drop below 2
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_invoice_standing
AFTER UPDATE ON Rent_Invoices FOR EACH ROW
BEGIN
    DECLARE v_tenant INT;
    DECLARE v_n      INT;

    IF NEW.status <> OLD.status AND (NEW.status = 'OVERDUE' OR OLD.status = 'OVERDUE') THEN
        SELECT tenant_id INTO v_tenant FROM Leases WHERE lease_id = NEW.lease_id;
        SET v_n = fn_tenant_overdue_count(v_tenant);

        IF v_n >= 2 THEN
            UPDATE Tenant_Profile SET standing = 'FLAGGED'
            WHERE tenant_id = v_tenant AND standing = 'GOOD';
            IF ROW_COUNT() > 0 THEN
                INSERT INTO Audit_Log (source_name, table_name, message)
                VALUES ('trg_invoice_standing', 'Tenant_Profile',
                        CONCAT('Tenant #', v_tenant, ' FLAGGED: ', v_n, ' overdue invoices'));
            END IF;
        ELSE
            UPDATE Tenant_Profile SET standing = 'GOOD'
            WHERE tenant_id = v_tenant AND standing = 'FLAGGED';
            IF ROW_COUNT() > 0 THEN
                INSERT INTO Audit_Log (source_name, table_name, message)
                VALUES ('trg_invoice_standing', 'Tenant_Profile',
                        CONCAT('Tenant #', v_tenant, ' back to GOOD standing: ', v_n, ' overdue invoice(s) left'));
            END IF;
        END IF;
    END IF;
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 9 : validate repair-request changes BEFORE they are stored
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_request_validate
BEFORE UPDATE ON Maintenance_Requests FOR EACH ROW
BEGIN
    IF OLD.status = 'COMPLETED' AND NEW.status <> 'COMPLETED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_request_validate: a completed request cannot be reopened';
    END IF;
    IF NEW.status IN ('IN_PROGRESS','COMPLETED') AND NEW.vendor_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_request_validate: assign a vendor before work starts';
    END IF;
    IF OLD.status = 'OPEN' AND NEW.status = 'COMPLETED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'trg_request_validate: start the work before marking it completed';
    END IF;
    IF OLD.status <> 'COMPLETED' AND NEW.status = 'COMPLETED' THEN
        SET NEW.completed_on = CURDATE();
    END IF;
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 10 : repairs on an EMPTY unit take it off the market until they are done
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_request_sync_unit
AFTER UPDATE ON Maintenance_Requests FOR EACH ROW
BEGIN
    DECLARE v_busy INT;

    IF NEW.status = 'IN_PROGRESS' AND OLD.status <> 'IN_PROGRESS' THEN
        UPDATE Units SET status = 'MAINTENANCE'
        WHERE unit_id = NEW.unit_id AND status = 'VACANT';
        IF ROW_COUNT() > 0 THEN
            INSERT INTO Audit_Log (source_name, table_name, message)
            VALUES ('trg_request_sync_unit', 'Units',
                    CONCAT('Unit #', NEW.unit_id, ' moved to MAINTENANCE while "', NEW.title, '" is in progress'));
        END IF;
    ELSEIF NEW.status = 'COMPLETED' AND OLD.status <> 'COMPLETED' THEN
        SELECT COUNT(*) INTO v_busy FROM Maintenance_Requests
        WHERE unit_id = NEW.unit_id AND status = 'IN_PROGRESS';
        IF v_busy = 0 THEN
            UPDATE Units SET status = 'VACANT'
            WHERE unit_id = NEW.unit_id AND status = 'MAINTENANCE';
            IF ROW_COUNT() > 0 THEN
                INSERT INTO Audit_Log (source_name, table_name, message)
                VALUES ('trg_request_sync_unit', 'Units',
                        CONCAT('Unit #', NEW.unit_id, ' is VACANT again, all repairs are completed'));
            END IF;
        END IF;
    END IF;
END$$

-- ---------------------------------------------------------------------
-- TRIGGER 11 : keep an audit trail of rent changes
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_unit_rent_audit
AFTER UPDATE ON Units FOR EACH ROW
BEGIN
    IF NEW.monthly_rent <> OLD.monthly_rent THEN
        INSERT INTO Audit_Log (source_name, table_name, message)
        VALUES ('trg_unit_rent_audit', 'Units',
                CONCAT('Unit #', NEW.unit_id, ' rent changed from Rs.', OLD.monthly_rent,
                       ' to Rs.', NEW.monthly_rent, ' (running leases keep their old rent)'));
    END IF;
END$$

DELIMITER ;
