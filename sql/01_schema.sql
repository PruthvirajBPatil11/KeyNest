-- =====================================================================
--  KeyNest : Rental Property Management System
--  File 1 of 5 : DATABASE + TABLES (DDL)
--  Works on MySQL 8.0.16+ (CHECK constraints are enforced from 8.0.16)
-- =====================================================================
DROP DATABASE IF EXISTS keynest;
CREATE DATABASE keynest CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE keynest;

-- 1. Owners -------------------------------------------------------------
CREATE TABLE Owners (
    owner_id  INT AUTO_INCREMENT PRIMARY KEY,
    name      VARCHAR(60) NOT NULL,
    email     VARCHAR(80) NOT NULL UNIQUE,
    phone     VARCHAR(15)
) ENGINE=InnoDB;

-- 2. Properties  (Owners 1:N Properties) ----------------------------------
CREATE TABLE Properties (
    property_id    INT AUTO_INCREMENT PRIMARY KEY,
    owner_id       INT NOT NULL,
    name           VARCHAR(60)  NOT NULL,
    property_type  ENUM('APARTMENT','VILLA','COMMERCIAL') NOT NULL DEFAULT 'APARTMENT',
    address        VARCHAR(120) NOT NULL,
    city           VARCHAR(40)  NOT NULL,
    floors         TINYINT      NOT NULL CHECK (floors > 0),
    CONSTRAINT fk_prop_owner FOREIGN KEY (owner_id) REFERENCES Owners(owner_id)
) ENGINE=InnoDB;

-- 3. Units  (Properties 1:N Units) ----------------------------------------
CREATE TABLE Units (
    unit_id           INT AUTO_INCREMENT PRIMARY KEY,
    property_id       INT NOT NULL,
    unit_no           VARCHAR(10)  NOT NULL,
    floor_no          TINYINT      NOT NULL CHECK (floor_no >= 0),
    bedrooms          TINYINT      NOT NULL CHECK (bedrooms >= 0),
    bathrooms         TINYINT      NOT NULL DEFAULT 1,
    area_sqft         SMALLINT     NOT NULL CHECK (area_sqft > 0),
    monthly_rent      DECIMAL(9,2) NOT NULL CHECK (monthly_rent > 0),
    security_deposit  DECIMAL(10,2) NOT NULL CHECK (security_deposit >= 0),
    status            ENUM('VACANT','OCCUPIED','MAINTENANCE') NOT NULL DEFAULT 'VACANT',
    UNIQUE KEY uq_unit_in_property (property_id, unit_no),
    CONSTRAINT fk_unit_property FOREIGN KEY (property_id) REFERENCES Properties(property_id)
) ENGINE=InnoDB;

-- 4. Tenants ------------------------------------------------------------------
CREATE TABLE Tenants (
    tenant_id   INT AUTO_INCREMENT PRIMARY KEY,
    name        VARCHAR(60) NOT NULL,
    email       VARCHAR(80) NOT NULL UNIQUE,
    phone       VARCHAR(15) NOT NULL,
    occupation  VARCHAR(40)
) ENGINE=InnoDB;

-- 5. Tenant_Profile  (1:1 with Tenants) ------------------------------------------
CREATE TABLE Tenant_Profile (
    tenant_id          INT PRIMARY KEY,                  -- PK and FK together => 1:1
    id_proof_type      ENUM('AADHAAR','PASSPORT','DRIVING_LICENCE','PAN') NOT NULL DEFAULT 'AADHAAR',
    id_proof_no        VARCHAR(25),
    emergency_contact  VARCHAR(15),
    permanent_address  VARCHAR(120),
    standing           ENUM('GOOD','FLAGGED') NOT NULL DEFAULT 'GOOD',
    CONSTRAINT fk_profile_tenant FOREIGN KEY (tenant_id)
        REFERENCES Tenants(tenant_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 6. Leases  (resolves the M:N between Tenants and Units) ---------------------------
--    A tenant can rent many units over time; a unit has many tenants over time.
CREATE TABLE Leases (
    lease_id          INT AUTO_INCREMENT PRIMARY KEY,
    unit_id           INT NOT NULL,
    tenant_id         INT NOT NULL,
    start_date        DATE NOT NULL,
    end_date          DATE NOT NULL,
    monthly_rent      DECIMAL(9,2)  NOT NULL CHECK (monthly_rent > 0),
    security_deposit  DECIMAL(10,2) NOT NULL CHECK (security_deposit >= 0),
    rent_due_day      TINYINT NOT NULL DEFAULT 5 CHECK (rent_due_day BETWEEN 1 AND 28),
    status            ENUM('ACTIVE','ENDED','TERMINATED') NOT NULL DEFAULT 'ACTIVE',
    CONSTRAINT chk_lease_dates CHECK (end_date > start_date),
    CONSTRAINT fk_lease_unit   FOREIGN KEY (unit_id)   REFERENCES Units(unit_id),
    CONSTRAINT fk_lease_tenant FOREIGN KEY (tenant_id) REFERENCES Tenants(tenant_id)
) ENGINE=InnoDB;

-- 7. Rent_Invoices  (Leases 1:N Rent_Invoices, one per month) -------------------------
CREATE TABLE Rent_Invoices (
    invoice_id     INT AUTO_INCREMENT PRIMARY KEY,
    lease_id       INT NOT NULL,
    billing_month  DATE NOT NULL,                        -- always the 1st of the month
    amount_due     DECIMAL(9,2) NOT NULL CHECK (amount_due > 0),
    late_fee       DECIMAL(8,2) NOT NULL DEFAULT 0 CHECK (late_fee >= 0),
    amount_paid    DECIMAL(9,2) NOT NULL DEFAULT 0 CHECK (amount_paid >= 0),
    due_date       DATE NOT NULL,
    status         ENUM('PENDING','PARTIAL','PAID','OVERDUE','SETTLED') NOT NULL DEFAULT 'PENDING',
    UNIQUE KEY uq_invoice_month (lease_id, billing_month),
    CONSTRAINT fk_inv_lease FOREIGN KEY (lease_id) REFERENCES Leases(lease_id)
) ENGINE=InnoDB;

-- 8. Payments  (Rent_Invoices 1:N Payments : instalments are allowed) --------------------
CREATE TABLE Payments (
    payment_id  INT AUTO_INCREMENT PRIMARY KEY,
    invoice_id  INT NOT NULL,
    amount      DECIMAL(9,2) NOT NULL CHECK (amount > 0),
    paid_on     DATE NOT NULL,
    method      ENUM('UPI','CASH','CARD','BANK_TRANSFER','CHEQUE') NOT NULL DEFAULT 'UPI',
    reference   VARCHAR(40),
    CONSTRAINT fk_pay_invoice FOREIGN KEY (invoice_id) REFERENCES Rent_Invoices(invoice_id)
) ENGINE=InnoDB;

-- 9. Lease_Settlements  (1:1 with Leases : a lease is settled only once) ----------------
CREATE TABLE Lease_Settlements (
    settlement_id       INT AUTO_INCREMENT PRIMARY KEY,
    lease_id            INT NOT NULL UNIQUE,             -- UNIQUE FK => 1:1
    moved_out_on        DATE NOT NULL,
    deposit_held        DECIMAL(10,2) NOT NULL,
    rent_dues_deducted  DECIMAL(10,2) NOT NULL DEFAULT 0,
    damage_charges      DECIMAL(10,2) NOT NULL DEFAULT 0,
    refund_amount       DECIMAL(10,2) NOT NULL DEFAULT 0,
    balance_payable     DECIMAL(10,2) NOT NULL DEFAULT 0,
    remarks             VARCHAR(100),
    CONSTRAINT fk_settle_lease FOREIGN KEY (lease_id) REFERENCES Leases(lease_id)
) ENGINE=InnoDB;

-- 10. Vendors -------------------------------------------------------------------------
CREATE TABLE Vendors (
    vendor_id  INT AUTO_INCREMENT PRIMARY KEY,
    name       VARCHAR(60) NOT NULL,
    trade      ENUM('PLUMBING','ELECTRICAL','CARPENTRY','PAINTING','APPLIANCE','PEST_CONTROL') NOT NULL,
    phone      VARCHAR(15) NOT NULL,
    rating     DECIMAL(2,1) NOT NULL DEFAULT 4.0 CHECK (rating BETWEEN 1 AND 5)
) ENGINE=InnoDB;

-- 11. Maintenance_Requests  (Units 1:N requests, Vendors 1:N requests) ----------------
CREATE TABLE Maintenance_Requests (
    request_id    INT AUTO_INCREMENT PRIMARY KEY,
    unit_id       INT NOT NULL,
    tenant_id     INT NULL,                              -- NULL when the manager raised it
    vendor_id     INT NULL,                              -- assigned when work starts
    title         VARCHAR(80) NOT NULL,
    description   VARCHAR(255),
    priority      ENUM('LOW','MEDIUM','HIGH','URGENT') NOT NULL DEFAULT 'MEDIUM',
    status        ENUM('OPEN','IN_PROGRESS','COMPLETED') NOT NULL DEFAULT 'OPEN',
    raised_on     DATE NOT NULL,
    completed_on  DATE NULL,
    cost          DECIMAL(9,2) NOT NULL DEFAULT 0 CHECK (cost >= 0),
    CONSTRAINT fk_req_unit   FOREIGN KEY (unit_id)   REFERENCES Units(unit_id),
    CONSTRAINT fk_req_tenant FOREIGN KEY (tenant_id) REFERENCES Tenants(tenant_id),
    CONSTRAINT fk_req_vendor FOREIGN KEY (vendor_id) REFERENCES Vendors(vendor_id)
) ENGINE=InnoDB;

-- 12. Audit_Log  (written by triggers and procedures; the web app shows it live) --------
CREATE TABLE Audit_Log (
    log_id       INT AUTO_INCREMENT PRIMARY KEY,
    event_time   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    source_name  VARCHAR(40)  NOT NULL,
    table_name   VARCHAR(30)  NOT NULL,
    message      VARCHAR(255) NOT NULL
) ENGINE=InnoDB;
