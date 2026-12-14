# Normalization and viva notes

## Normal forms
* **1NF**: every column holds a single value (no lists); every table has a primary key.
* **2NF**: tables with a composite candidate key (Units: property_id + unit_no, Rent_Invoices: lease_id + billing_month)
  also have a single surrogate key, and every other column depends on the whole row. Nothing depends on part of a key.
* **3NF**: no column depends on a non-key column. Tenant details live in Tenants, not in Leases; owner details live in Owners,
  not in Properties; vendor details live in Vendors, not in Maintenance_Requests.
* **Deliberate denormalization**: `Rent_Invoices.amount_paid` and `status`, and `Units.status`, could be derived from other tables,
  but are stored for speed. Triggers keep them correct, so they can never disagree with Payments or Leases.
  `Leases.monthly_rent` is copied from Units on purpose: a lease must keep the rent that was signed even if the unit's rent changes later.

## Likely questions
* **Why is Leases a table of its own?** It resolves the M:N between Tenants and Units and holds data about the relationship (dates, rent, deposit).
* **How is 1:1 implemented?** Tenant_Profile uses the tenant's id as its primary key (and foreign key). Lease_Settlements has a UNIQUE foreign key to Leases.
* **Why triggers and not application code?** They run for every client: the web app, Workbench, a script. Statement 4 in `08_rejection_demo.sql` shows a raw INSERT being refused.
* **Why a transaction in each procedure?** A lease is several writes (lease, unit status, first invoice). The EXIT HANDLER does ROLLBACK so a failure leaves nothing half-done.
* **Why `FOR UPDATE` in trg_lease_validate?** It locks the unit row, so two managers cannot let the same flat at the same moment.
* **Why can't a trigger update the table that fired it?** MySQL forbids it (error 1442). That is why the sample-data script pays invoices from a temporary table.
* **Why SIGNAL SQLSTATE '45000'?** It raises a user-defined error that aborts the statement and carries our message to the client.
* **Difference between WHERE and HAVING?** WHERE filters rows before grouping, HAVING filters groups after (Q2, Q7, Q8).
* **Correlated subquery?** The inner query uses a column of the outer row, so it runs once per outer row (Q4, Q5).
* **Derived table?** A subquery in FROM that is treated like a temporary table (Q10).

## Business rules enforced by the database
| Rule | Enforced by |
|---|---|
| A unit can only be let when VACANT | trg_lease_validate |
| FLAGGED tenants cannot take a new lease | trg_lease_validate |
| At most 2 active leases per tenant | trg_lease_validate |
| Payment cannot exceed the balance, nor be in the future, nor hit a PAID invoice | trg_payment_validate |
| 2 or more overdue invoices flag a tenant, fewer unflag | trg_invoice_standing |
| Repairs need a vendor and follow OPEN, IN_PROGRESS, COMPLETED | trg_request_validate |
| An empty unit under repair is taken off the market | trg_request_sync_unit |
| Rent changes are logged | trg_unit_rent_audit |
