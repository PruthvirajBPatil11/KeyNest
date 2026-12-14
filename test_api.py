"""End-to-end test of the KeyNest API. Run after setup_db.py:   python test_api.py
It exercises every procedure, every trigger rule and all 10 queries, then resets the database."""
import subprocess
import sys

from app import app

subprocess.run([sys.executable, "setup_db.py"], check=True, stdout=subprocess.DEVNULL)   # always start from fresh sample data
c = app.test_client()
fails = []


def check(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name, "" if cond else extra)
    if not cond:
        fails.append(name)


def post(path, **j):
    return c.post(path, json=j).get_json()


def get(path):
    return c.get(path).get_json()


def tenant(name):
    return next(t for t in get("/api/tenants") if t["name"] == name)


def table(r, name):
    return next((d for d in r["diff"] if d["table"] == name), None)


# ---------- reads
ov = get("/api/overview")
check("overview: 25 units, 18 let", ov["stats"]["units"] == 25 and ov["stats"]["let_units"] == 18, ov["stats"])
check("overview: 2 flagged tenants", ov["stats"]["flagged"] == 2)
check("overview: expiring lease listed", any(x["tenant"] == "Aarav Nair" for x in ov["expiring"]))
b = get("/api/buildings")
check("buildings: 4 properties / 25 units", len(b["properties"]) == 4 and len(b["units"]) == 25)
check("unit sheet has lease + invoices", get("/api/unit/1")["lease"]["tenant"] == "Aarav Nair" and len(get("/api/unit/1")["invoices"]) > 0)

# ---------- leases : triggers accept and reject
r = post("/api/lease/new", tenant_id=21, unit_id=8, months=11)
check("lease starts", r["ok"], r.get("error"))
check("trigger made unit OCCUPIED", any(t["source_name"] == "trg_lease_occupy_unit" for t in r["triggers"]))
check("diff: Leases + Rent_Invoices inserted", table(r, "Leases") and table(r, "Rent_Invoices"))
check("diff: Units 8 VACANT -> OCCUPIED", table(r, "Units")["updated"][0]["changes"]["status"] == ["VACANT", "OCCUPIED"])

r = post("/api/lease/new", tenant_id=9, unit_id=9, months=11)
check("FLAGGED tenant rejected", (not r["ok"]) and "FLAGGED" in r["error"], r)
check("rejection rolled back (no diff)", r["diff"] == [])
r = post("/api/lease/new", tenant_id=22, unit_id=8, months=11)
check("occupied unit rejected", (not r["ok"]) and "already let" in r["error"], r)
r = post("/api/lease/new", tenant_id=22, unit_id=3, months=11)
check("unit under repair rejected", (not r["ok"]) and "under repair" in r["error"], r)
r = post("/api/lease/new", tenant_id=22, unit_id=9, months=0)
check("term 0 rejected", (not r["ok"]) and "1 to 36" in r["error"], r)
r = post("/api/lease/new", tenant_id=22, unit_id=999, months=5)
check("unknown unit rejected", (not r["ok"]) and "does not exist" in r["error"], r)
check("second lease for same tenant ok", post("/api/lease/new", tenant_id=21, unit_id=9, months=6)["ok"])
r = post("/api/lease/new", tenant_id=21, unit_id=12, months=6)
check("third active lease rejected", (not r["ok"]) and "2 active" in r["error"], r)

# ---------- payments
inv = next(i for i in get("/api/invoices?filter=open")["invoices"] if i["tenant"] == "Suresh Kamath")
r = post("/api/payment", invoice_id=inv["invoice_id"], amount=inv["balance"] + 1)
check("overpayment rejected", (not r["ok"]) and "more than the balance" in r["error"], r)
r = post("/api/payment", invoice_id=inv["invoice_id"], amount=1000, method="CASH")
check("partial payment ok", r["ok"], r.get("error"))
check("invoice PENDING -> PARTIAL", table(r, "Rent_Invoices")["updated"][0]["changes"]["status"] == ["PENDING", "PARTIAL"])
r = post("/api/payment", invoice_id=inv["invoice_id"], method="UPI")          # amount NULL = full balance
check("full balance paid", r["ok"] and table(r, "Rent_Invoices")["updated"][0]["changes"]["status"][1] == "PAID", r)
r = post("/api/payment", invoice_id=inv["invoice_id"], amount=10)
check("paying a PAID invoice rejected", (not r["ok"]) and "already fully paid" in r["error"], r)
r = post("/api/payment", invoice_id=inv["invoice_id"], amount=10, paid_on="2999-01-01")
check("future date rejected", not r["ok"])

# ---------- standing trigger: flagged tenant 9 has 3 overdue invoices
check("Rohan starts FLAGGED", tenant("Rohan Desai")["standing"] == "FLAGGED")
over = [i for i in get("/api/invoices?filter=open")["invoices"] if i["tenant"] == "Rohan Desai" and i["status"] == "OVERDUE"]
check("Rohan has 3 overdue invoices", len(over) == 3, len(over))
post("/api/payment", invoice_id=over[-1]["invoice_id"])
check("still FLAGGED with 2 overdue", tenant("Rohan Desai")["standing"] == "FLAGGED")
r = post("/api/payment", invoice_id=over[-2]["invoice_id"])
check("trigger restores GOOD standing", tenant("Rohan Desai")["standing"] == "GOOD" and
      any(t["source_name"] == "trg_invoice_standing" for t in r["triggers"]), r["triggers"])

# ---------- invoices + overdue
r = post("/api/invoices/generate", month="2027-01")
n = int(r["message"].split()[0])
check("invoices generated for a future month", r["ok"] and n >= 18, r)
check("running it twice creates none", post("/api/invoices/generate", month="2027-01")["message"].startswith("0 "))
check("bad month rejected", not post("/api/invoices/generate", month="Jan")["ok"])
check("mark overdue runs", post("/api/overdue")["ok"])

# ---------- end a lease (Lakshmi Prasad, unit B1... find her lease)
lease = next(l for l in get("/api/leases?status=ACTIVE") if l["tenant"] == "Lakshmi Prasad")
r = post("/api/lease/end", lease_id=lease["lease_id"], damage=2000, remarks="Broken tile")
settle = table(r, "Lease_Settlements")["inserted"][0]
check("lease ended with settlement", r["ok"] and settle["damage_charges"] == 2000, r.get("error"))
check("refund = deposit - dues - damage", abs(settle["refund_amount"] - max(settle["deposit_held"] - settle["rent_dues_deducted"] - 2000, 0)) < 0.01, settle)
check("unit released to VACANT", any(t["source_name"] == "trg_lease_release_unit" for t in r["triggers"]))
check("ending twice rejected", "already ended" in post("/api/lease/end", lease_id=lease["lease_id"])["error"])

# ---------- repairs
req = {x["title"]: x for x in get("/api/requests")}
open_r = req["Bedroom window latch broken"]["request_id"]
r = post("/api/request/update", request_id=open_r, status="COMPLETED", cost=100)
check("OPEN -> COMPLETED rejected", (not r["ok"]) and ("vendor" in r["error"] or "start the work" in r["error"]), r)
r = post("/api/request/update", request_id=open_r, status="IN_PROGRESS")
check("start without vendor rejected", (not r["ok"]) and "assign a vendor" in r["error"], r)
r = post("/api/request/update", request_id=open_r, status="IN_PROGRESS", vendor_id=3)
check("start with vendor ok", r["ok"], r.get("error"))
r = post("/api/request/update", request_id=open_r, status="COMPLETED", cost=450)
check("complete stamps date", r["ok"] and table(r, "Maintenance_Requests")["updated"][0]["changes"]["completed_on"][1] is not None, r)
r = post("/api/request/update", request_id=open_r, status="OPEN")
check("reopen rejected", (not r["ok"]) and "cannot be reopened" in r["error"], r)
paint = req["Repaint walls before next tenant"]["request_id"]
r = post("/api/request/update", request_id=paint, status="COMPLETED", cost=6000)
check("finishing repair frees empty unit", r["ok"] and any("VACANT again" in t["message"] for t in r["triggers"]), r)
r = post("/api/request/new", unit_id=1, tenant_id=1, title="Doorbell dead", priority="LOW")
check("request raised", r["ok"] and table(r, "Maintenance_Requests"), r)
check("empty title rejected", not post("/api/request/new", unit_id=1, title="  ")["ok"])
r = post("/api/request/new", unit_id=999, title="x")
check("unknown unit request rejected", (not r["ok"]) and "does not exist" in r["error"], r)

# ---------- tenant + rent
r = post("/api/tenant/new", name="Test Person", email="test.person@mail.in", phone="9000000000")
check("tenant added + profile trigger", r["ok"] and table(r, "Tenant_Profile") and table(r, "Tenants"), r)
check("duplicate email rejected", not post("/api/tenant/new", name="X", email="test.person@mail.in", phone="1")["ok"])
r = post("/api/unit/rent", unit_id=15, rent=12500)
check("rent change logged by trigger", r["ok"] and any(t["source_name"] == "trg_unit_rent_audit" for t in r["triggers"]), r)
check("negative rent rejected by CHECK", not post("/api/unit/rent", unit_id=15, rent=-5)["ok"])

# ---------- reports
r = post("/api/report/property", property_id=1)
check("property report: 2 result sets", r["ok"] and len(r["results"]) == 2 and len(r["results"][1]["rows"]) == 9, r)
r = post("/api/report/tenant", tenant_id=11)
check("tenant statement: 2 result sets", r["ok"] and len(r["results"]) == 2 and r["results"][0]["rows"][0]["standing"] == "GOOD" and r["results"][0]["rows"][0]["name"] == "Imran Sheikh", r)

# ---------- queries and console
qs = get("/api/queries")
check("10 queries defined", len(qs) == 10)
for q in qs:
    r = post(f"/api/query/{q['id']}", explain=True)
    ok = r["ok"] and r["results"][0]["rows"] is not None and r["explain"]["rows"]
    check(f"Q{q['id']} runs with EXPLAIN", ok, r.get("error"))
    check(f"Q{q['id']} uses 2-3 tables", 2 <= len(q["tables"]) <= 3)
check("console runs SELECT", post("/api/console", sql="SELECT COUNT(*) AS n FROM Units")["results"][0]["rows"][0]["n"] == 25)
check("console runs SHOW TRIGGERS", post("/api/console", sql="SHOW TRIGGERS")["ok"])
check("console blocks DELETE", not post("/api/console", sql="DELETE FROM Units")["ok"])
check("console blocks 2 statements", not post("/api/console", sql="SELECT 1; DROP TABLE Units")["ok"])
check("console blocks INTO OUTFILE", not post("/api/console", sql="SELECT 1 INTO OUTFILE '/tmp/x'")["ok"])
check("console reports SQL errors", not post("/api/console", sql="SELECT * FROM nope")["ok"])

# ---------- database pages
tabs = get("/api/tables")
check("12 tables listed", len(tabs) == 12)
check("every table readable", all(get(f"/api/table/{t['name']}")["columns"] for t in tabs))
check("unknown table 404", c.get("/api/table/Nope").status_code == 404)
code = get("/api/code")
check("11 triggers, 9 procedures, 3 functions, 3 views",
      [sum(1 for i in code if i["type"] == t) for t in ("trigger", "procedure", "function", "view")] == [11, 9, 3, 3])
check("trigger source readable", "SIGNAL" in get("/api/source/trigger/trg_lease_validate")["source"])
check("query download works", c.get("/download/queries.sql").status_code == 200)
check("index page renders", c.get("/").status_code == 200)

print(f"\n{'ALL PASSED' if not fails else str(len(fails)) + ' FAILED: ' + ', '.join(fails)}")
# reset the database so it is fresh again
subprocess.run([sys.executable, "setup_db.py"], check=True, stdout=subprocess.DEVNULL)
sys.exit(1 if fails else 0)
