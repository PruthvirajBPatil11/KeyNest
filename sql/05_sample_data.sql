-- =====================================================================
--  File 5 of 5 : SAMPLE DATA
--  Dates are relative to today (@m0 = first day of this month), so "overdue" and
--  "expiring soon" demos always work.  Leases, invoices and payments are loaded THROUGH
--  the stored procedures and triggers, so unit status, balances and tenant standing are
--  produced by the database itself.
-- =====================================================================
USE keynest;
SET @m0 = DATE_FORMAT(CURDATE(), '%Y-%m-01');

INSERT INTO Owners (name, email, phone) VALUES
 ('Ramesh Hegde',  'ramesh.hegde@keynest.in',  '9845012345'),
 ('Sunita Shetty', 'sunita.shetty@keynest.in', '9886098860'),
 ('Vikram Rao',    'vikram.rao@keynest.in',    '9901122334');

INSERT INTO Properties (owner_id, name, property_type, address, city, floors) VALUES
 (1, 'Lakeview Residency', 'APARTMENT', '14, Hebbal Main Road',          'Bengaluru', 3),   -- 1
 (2, 'Sri Sai Nilaya',     'APARTMENT', '22, SS Puram 3rd Cross',        'Tumakuru',  3),   -- 2
 (3, 'Palm Grove Villas',  'VILLA',     '7, Vijayanagar 2nd Stage',      'Mysuru',    2),   -- 3
 (1, 'Harmony Heights',    'APARTMENT', '88, ITPL Road, Whitefield',     'Bengaluru', 3);   -- 4

INSERT INTO Units (property_id, unit_no, floor_no, bedrooms, bathrooms, area_sqft, monthly_rent, security_deposit) VALUES
 (1,'101',1,1,1, 550, 14000, 42000),   --  1
 (1,'102',1,2,2, 900, 22000, 66000),   --  2
 (1,'103',1,2,2, 950, 23000, 69000),   --  3
 (1,'201',2,1,1, 560, 14500, 43500),   --  4
 (1,'202',2,2,2, 910, 22500, 67500),   --  5
 (1,'203',2,3,3,1300, 32000, 96000),   --  6
 (1,'301',3,1,1, 570, 15000, 45000),   --  7
 (1,'302',3,2,2, 920, 23000, 69000),   --  8
 (1,'303',3,3,3,1320, 33000, 99000),   --  9
 (2,'A1', 1,1,1, 480,  8000, 24000),   -- 10
 (2,'A2', 1,2,1, 780, 11000, 33000),   -- 11
 (2,'B1', 2,1,1, 490,  8500, 25500),   -- 12
 (2,'B2', 2,2,1, 790, 11500, 34500),   -- 13
 (2,'C1', 3,1,1, 500,  9000, 27000),   -- 14
 (2,'C2', 3,2,1, 800, 12000, 36000),   -- 15
 (3,'V1', 1,3,3,1800, 38000,114000),   -- 16
 (3,'V2', 1,3,3,1850, 40000,120000),   -- 17
 (3,'V3', 2,4,4,2300, 52000,156000),   -- 18
 (3,'V4', 2,4,4,2400, 55000,165000),   -- 19
 (4,'H101',1,2,2, 850, 19000, 57000),  -- 20
 (4,'H102',1,2,2, 860, 19500, 58500),  -- 21
 (4,'H201',2,2,2, 870, 20000, 60000),  -- 22
 (4,'H202',2,3,3,1250, 28000, 84000),  -- 23
 (4,'H301',3,3,3,1260, 29000, 87000),  -- 24
 (4,'H302',3,3,3,1300, 30000, 90000);  -- 25

INSERT INTO Vendors (name, trade, phone, rating) VALUES
 ('Rajesh Plumbing Works',   'PLUMBING',     '9741011001', 4.5),   -- 1
 ('Bright Spark Electricals','ELECTRICAL',   '9741011002', 4.2),   -- 2
 ('Woodcraft Interiors',     'CARPENTRY',    '9741011003', 4.0),   -- 3
 ('ColourCoat Painters',     'PAINTING',     '9741011004', 4.6),   -- 4
 ('CoolFix Appliances',      'APPLIANCE',    '9741011005', 3.8),   -- 5
 ('SafeHome Pest Control',   'PEST_CONTROL', '9741011006', 4.4);   -- 6

-- Tenant_Profile rows are created automatically by trg_tenant_create_profile
INSERT INTO Tenants (name, email, phone, occupation) VALUES
 ('Aarav Nair',      'aarav.nair@mail.in',      '9880100001', 'Software engineer'),   --  1
 ('Meera Iyer',      'meera.iyer@mail.in',      '9880100002', 'Doctor'),              --  2
 ('Karthik Gowda',   'karthik.gowda@mail.in',   '9880100003', 'Architect'),           --  3
 ('Priya Menon',     'priya.menon@mail.in',     '9880100004', 'Teacher'),             --  4
 ('Sanjay Patil',    'sanjay.patil@mail.in',    '9880100005', 'Bank officer'),        --  5
 ('Divya Reddy',     'divya.reddy@mail.in',     '9880100006', 'Graphic designer'),    --  6
 ('Arjun Bhat',      'arjun.bhat@mail.in',      '9880100007', 'Chartered accountant'),--  7
 ('Neha Kulkarni',   'neha.kulkarni@mail.in',   '9880100008', 'Consultant'),          --  8
 ('Rohan Desai',     'rohan.desai@mail.in',     '9880100009', 'Sales manager'),       --  9
 ('Ananya Rao',      'ananya.rao@mail.in',      '9880100010', 'Photographer'),        -- 10
 ('Imran Sheikh',    'imran.sheikh@mail.in',    '9880100011', 'Business owner'),      -- 11
 ('Lakshmi Prasad',  'lakshmi.prasad@mail.in',  '9880100012', 'Lecturer'),            -- 12
 ('Vishal Joshi',    'vishal.joshi@mail.in',    '9880100013', 'Pilot'),               -- 13
 ('Pooja Naik',      'pooja.naik@mail.in',      '9880100014', 'Pharmacist'),          -- 14
 ('Harsha Vardhan',  'harsha.vardhan@mail.in',  '9880100015', 'Data analyst'),        -- 15
 ('Ishita Banerjee', 'ishita.banerjee@mail.in', '9880100016', 'Journalist'),          -- 16
 ('Mohan Das',       'mohan.das@mail.in',       '9880100017', 'Civil contractor'),    -- 17
 ('Rekha Pai',       'rekha.pai@mail.in',       '9880100018', 'Interior designer'),   -- 18
 ('Farhan Ali',      'farhan.ali@mail.in',      '9880100019', 'Chef'),                -- 19 (moved out)
 ('Kavya Shetty',    'kavya.shetty@mail.in',    '9880100020', 'Content writer'),      -- 20 (moved out)
 ('Suresh Kamath',   'suresh.kamath@mail.in',   '9880100021', 'Mechanical engineer'), -- 21 (looking for a home)
 ('Tanvi Murthy',    'tanvi.murthy@mail.in',    '9880100022', 'Student');             -- 22 (looking for a home)

UPDATE Tenant_Profile
SET id_proof_no       = CONCAT('XXXX-XXXX-', LPAD((tenant_id * 3719) MOD 10000, 4, '0')),
    emergency_contact = CONCAT('98450', LPAD((tenant_id * 1237) MOD 100000, 5, '0')),
    permanent_address = CONCAT('House ', tenant_id * 7, ', Gandhi Nagar, Karnataka')
WHERE tenant_id > 0;                       -- a key in WHERE keeps Workbench's Safe Updates mode happy

-- ---------------------------------------------------------------------------------
-- A. Past leases (tenants who already moved out) : invoices, payments, settlement
-- ---------------------------------------------------------------------------------
CALL sp_create_lease(19,  3, DATE_SUB(@m0, INTERVAL 10 MONTH),  7, @l);   -- lease 1 ends naturally
CALL sp_create_lease(20,  5, DATE_SUB(@m0, INTERVAL 10 MONTH), 12, @l);   -- lease 2 ends early
CALL sp_create_lease( 3, 12, DATE_SUB(@m0, INTERVAL  9 MONTH),  5, @l);   -- lease 3 (Karthik, before he moved up)

CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL 10 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL  9 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL  8 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL  7 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL  6 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL  5 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL  4 MONTH), @n);

-- A temporary table is used so the INSERT does not read Rent_Invoices while the payment
-- trigger updates it (MySQL forbids that inside one statement).
CREATE TEMPORARY TABLE tmp_pay AS
SELECT i.invoice_id, i.amount_due AS amount,
       LEAST(CURDATE(), GREATEST(l.start_date,
             DATE_ADD(i.billing_month, INTERVAL (i.invoice_id MOD 4) + 1 DAY))) AS paid_on,
       ELT(i.invoice_id MOD 3 + 1, 'UPI', 'BANK_TRANSFER', 'CASH') AS method
FROM Rent_Invoices i JOIN Leases l ON l.lease_id = i.lease_id;

INSERT INTO Payments (invoice_id, amount, paid_on, method, reference)
SELECT invoice_id, amount, paid_on, method, CONCAT('TXN', LPAD(invoice_id, 6, '0')) FROM tmp_pay;
DROP TEMPORARY TABLE tmp_pay;

CALL sp_end_lease(1, 3000, LAST_DAY(DATE_SUB(@m0, INTERVAL 4 MONTH)), 'Wall paint damage deducted',      @r);
CALL sp_end_lease(2,    0, LAST_DAY(DATE_SUB(@m0, INTERVAL 4 MONTH)), 'Left early, flat in good order',  @r);
CALL sp_end_lease(3,    0, LAST_DAY(DATE_SUB(@m0, INTERVAL 5 MONTH)), 'Moved to a bigger flat',          @r);

-- ---------------------------------------------------------------------------------
-- B. Current leases (18 units let)
-- ---------------------------------------------------------------------------------
CALL sp_create_lease( 1,  1, DATE_SUB(@m0, INTERVAL 5 MONTH),  6, @l);   -- ends this month (expiring soon)
CALL sp_create_lease( 2,  2, DATE_SUB(@m0, INTERVAL 5 MONTH), 12, @l);
CALL sp_create_lease( 3,  6, DATE_SUB(@m0, INTERVAL 4 MONTH), 12, @l);
CALL sp_create_lease( 4,  4, DATE_SUB(@m0, INTERVAL 3 MONTH), 12, @l);
CALL sp_create_lease( 5, 10, DATE_SUB(@m0, INTERVAL 5 MONTH),  7, @l);   -- ends next month
CALL sp_create_lease( 6, 11, DATE_SUB(@m0, INTERVAL 4 MONTH), 12, @l);
CALL sp_create_lease( 7, 13, DATE_SUB(@m0, INTERVAL 3 MONTH), 12, @l);
CALL sp_create_lease( 8, 16, DATE_SUB(@m0, INTERVAL 5 MONTH), 12, @l);
CALL sp_create_lease( 9, 20, DATE_SUB(@m0, INTERVAL 5 MONTH), 12, @l);
CALL sp_create_lease(10, 22, DATE_SUB(@m0, INTERVAL 4 MONTH), 12, @l);
CALL sp_create_lease(11, 23, DATE_SUB(@m0, INTERVAL 4 MONTH), 12, @l);
CALL sp_create_lease(12,  5, DATE_SUB(@m0, INTERVAL 3 MONTH), 12, @l);
CALL sp_create_lease(13, 18, DATE_SUB(@m0, INTERVAL 2 MONTH), 12, @l);
CALL sp_create_lease(14, 24, DATE_SUB(@m0, INTERVAL 2 MONTH), 12, @l);
CALL sp_create_lease(15,  7, DATE_SUB(@m0, INTERVAL 2 MONTH), 12, @l);
CALL sp_create_lease(16, 14, DATE_SUB(@m0, INTERVAL 2 MONTH), 12, @l);
CALL sp_create_lease(17, 19, DATE_SUB(@m0, INTERVAL 1 MONTH), 12, @l);
CALL sp_create_lease(18, 21, DATE_SUB(@m0, INTERVAL 1 MONTH), 12, @l);

CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL 5 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL 4 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL 3 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL 2 MONTH), @n);
CALL sp_generate_invoices(DATE_SUB(@m0, INTERVAL 1 MONTH), @n);
CALL sp_generate_invoices(@m0, @n);

-- Who pays what:
--   tenants 9 and 10 : skipped the last two months (they will be flagged)
--   tenant 11        : paid half of last month (partial) and is OVERDUE for the rest
--   tenant 12        : missed last month only (one overdue, not flagged)
--   tenant 15        : this month's rent not paid yet
--   tenants 4 and 6  : always pay on the 10th (after the due date, but they do pay)
CREATE TEMPORARY TABLE tmp_pay AS
SELECT i.invoice_id, i.amount_due AS amount,
       LEAST(CURDATE(), GREATEST(l.start_date,
             DATE_ADD(i.billing_month, INTERVAL IF(l.tenant_id IN (4, 6), 9, (i.invoice_id MOD 4) + 1) DAY))) AS paid_on,
       ELT(i.invoice_id MOD 3 + 1, 'UPI', 'BANK_TRANSFER', 'CASH') AS method
FROM Rent_Invoices i JOIN Leases l ON l.lease_id = i.lease_id
WHERE l.status = 'ACTIVE' AND i.status = 'PENDING'
  AND NOT ( (l.tenant_id IN (9, 10)  AND i.billing_month >= DATE_SUB(@m0, INTERVAL 2 MONTH))
         OR (l.tenant_id IN (11, 12) AND i.billing_month  = DATE_SUB(@m0, INTERVAL 1 MONTH))
         OR (l.tenant_id = 15        AND i.billing_month  = @m0) );

INSERT INTO Payments (invoice_id, amount, paid_on, method, reference)
SELECT invoice_id, amount, paid_on, method, CONCAT('TXN', LPAD(invoice_id, 6, '0')) FROM tmp_pay;
DROP TEMPORARY TABLE tmp_pay;

SELECT i.invoice_id, i.amount_due / 2 INTO @inv11, @half11
FROM Rent_Invoices i JOIN Leases l ON l.lease_id = i.lease_id
WHERE l.tenant_id = 11 AND i.billing_month = DATE_SUB(@m0, INTERVAL 1 MONTH);
CALL sp_record_payment(@inv11, @half11, 'CHEQUE', 'CHQ-004512', NULL, @p);

CALL sp_mark_overdue(@n);

-- ---------------------------------------------------------------------------------
-- C. Repair requests (raised, assigned and completed through the procedures)
-- ---------------------------------------------------------------------------------
CALL sp_raise_request( 1,  1, 'Kitchen tap leaking',           'Slow drip under the sink',               'MEDIUM', @r1);
CALL sp_raise_request( 2,  2, 'Geyser not heating',            'Water stays cold even after an hour',    'HIGH',   @r2);
CALL sp_raise_request(10,  5, 'Power socket sparking',         'Socket near the fridge sparks',          'URGENT', @r3);
CALL sp_raise_request( 4,  4, 'Bedroom window latch broken',   NULL,                                     'LOW',    @r4);
CALL sp_raise_request(20,  9, 'Seepage on bathroom ceiling',   'Damp patch is spreading',                'HIGH',   @r5);
CALL sp_raise_request(16,  8, 'AC servicing due',              'Yearly service for two split ACs',       'MEDIUM', @r6);
CALL sp_raise_request( 3, NULL, 'Repaint walls before next tenant', 'Previous tenant left marks',        'LOW',    @r7);
CALL sp_raise_request(22, 10, 'Wardrobe door off its hinge',   NULL,                                     'LOW',    @r8);
CALL sp_raise_request( 6,  3, 'Low water pressure in kitchen', 'Only in the kitchen tap',                'MEDIUM', @r9);
CALL sp_raise_request(20,  9, 'Ceiling fan is noisy',          NULL,                                     'LOW',    @r10);
CALL sp_raise_request(11,  6, 'Cockroach infestation',         'Kitchen and utility area',               'HIGH',   @r11);
CALL sp_raise_request(13,  7, 'Main door lock jammed',         'Key turns but the latch does not move',  'URGENT', @r12);
CALL sp_raise_request( 1,  1, 'Ceiling light flickering',      NULL,                                     'LOW',    @r13);
CALL sp_raise_request( 2,  2, 'Balcony door sticks',           NULL,                                     'LOW',    @r14);

CALL sp_update_request(@r1,  'IN_PROGRESS', 1, NULL);  CALL sp_update_request(@r1,  'COMPLETED', NULL,  800);
CALL sp_update_request(@r2,  'IN_PROGRESS', 5, NULL);  CALL sp_update_request(@r2,  'COMPLETED', NULL, 2400);
CALL sp_update_request(@r3,  'IN_PROGRESS', 2, NULL);  CALL sp_update_request(@r3,  'COMPLETED', NULL,  650);
CALL sp_update_request(@r10, 'IN_PROGRESS', 2, NULL);  CALL sp_update_request(@r10, 'COMPLETED', NULL,  450);
CALL sp_update_request(@r11, 'IN_PROGRESS', 6, NULL);  CALL sp_update_request(@r11, 'COMPLETED', NULL, 1500);
CALL sp_update_request(@r13, 'IN_PROGRESS', 2, NULL);  CALL sp_update_request(@r13, 'COMPLETED', NULL,  350);
CALL sp_update_request(@r5,  'IN_PROGRESS', 1, NULL);                       -- still being fixed
CALL sp_update_request(@r7,  'IN_PROGRESS', 4, NULL);                       -- empty unit => MAINTENANCE

-- spread the request dates so the board looks lived-in
UPDATE Maintenance_Requests
SET raised_on = DATE_SUB(CURDATE(), INTERVAL ((request_id * 4) MOD 50 + 2) DAY)
WHERE request_id > 0;
UPDATE Maintenance_Requests
SET completed_on = DATE_ADD(raised_on, INTERVAL 2 DAY) WHERE request_id > 0 AND status = 'COMPLETED';
