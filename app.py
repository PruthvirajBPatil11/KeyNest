"""KeyNest web app: a thin Flask layer over MySQL.
Every button calls a stored procedure or a query. The response also carries the exact SQL, the
triggers that fired (read from Audit_Log) and a before/after diff of the tables, which the
Inspector drawer in the browser displays."""
import datetime
import decimal
import os
import re

import mysql.connector
from flask import Flask, jsonify, render_template, request, send_file
from flask.json.provider import DefaultJSONProvider

import config
from app_meta import ACTIONS, CODE_NOTES
from queries import QUERIES

BASE = os.path.dirname(os.path.abspath(__file__))


class Provider(DefaultJSONProvider):
    @staticmethod
    def default(o):
        if isinstance(o, decimal.Decimal):
            return float(o)
        if isinstance(o, datetime.datetime):
            return o.isoformat(sep=" ")
        if isinstance(o, datetime.date):
            return o.isoformat()
        if isinstance(o, datetime.timedelta):
            return str(o)
        if isinstance(o, (set, frozenset)):          # MySQL SET columns (e.g. SHOW TRIGGERS sql_mode)
            return ",".join(sorted(o))
        if isinstance(o, (bytes, bytearray)):
            return o.decode("utf-8", "replace")
        return DefaultJSONProvider.default(o)


app = Flask(__name__)
app.json = Provider(app)

TABLES = ["Owners", "Properties", "Units", "Tenants", "Tenant_Profile", "Leases", "Rent_Invoices",
          "Payments", "Lease_Settlements", "Vendors", "Maintenance_Requests", "Audit_Log"]
PK = {"Owners": "owner_id", "Properties": "property_id", "Units": "unit_id", "Tenants": "tenant_id",
      "Tenant_Profile": "tenant_id", "Leases": "lease_id", "Rent_Invoices": "invoice_id",
      "Payments": "payment_id", "Lease_Settlements": "settlement_id", "Vendors": "vendor_id",
      "Maintenance_Requests": "request_id", "Audit_Log": "log_id"}
DIFF_TABLES = ["Units", "Tenants", "Tenant_Profile", "Leases", "Rent_Invoices", "Payments",
               "Lease_Settlements", "Maintenance_Requests"]


def conn(readonly=False):
    kw = dict(user=config.DB_USER, password=config.DB_PASSWORD, database=config.DB_NAME, autocommit=True)
    if config.DB_SOCKET:
        kw["unix_socket"] = config.DB_SOCKET
    else:
        kw.update(host=config.DB_HOST, port=config.DB_PORT)
    c = mysql.connector.connect(**kw)
    if readonly:
        c.cursor().execute("SET SESSION TRANSACTION READ ONLY")
    return c


def fetch(cur, sql, params=None):
    cur.execute(sql, params or ())
    return cur.fetchall()


def snapshot(cur):
    return {t: {r[PK[t]]: r for r in fetch(cur, f"SELECT * FROM {t}")} for t in DIFF_TABLES}


def diff(before, after):
    out = []
    for t in DIFF_TABLES:
        b, a = before[t], after[t]
        ins = [a[k] for k in a if k not in b]
        upd = []
        for k in a:
            if k in b and a[k] != b[k]:
                upd.append({"id": k, "changes": {c: [b[k][c], a[k][c]] for c in a[k] if a[k][c] != b[k][c]}})
        if ins or upd:
            out.append({"table": t, "pk": PK[t], "inserted": ins, "updated": upd})
    return out


def result_sets(cur):
    sets = []
    for res in cur.stored_results():
        cols = list(res.column_names)
        rows = [r if isinstance(r, dict) else dict(zip(cols, r)) for r in res.fetchall()]   # dict or tuple cursor
        sets.append({"columns": cols, "rows": rows})
    return sets


def run_action(kind, sql_text, work, title=None, steps=None, readonly=False):
    """Run work(cur) and wrap the outcome with the SQL text, steps, trigger log and a table diff."""
    c = conn(readonly)
    cur = c.cursor(dictionary=True)
    before = snapshot(cur)
    last = fetch(cur, "SELECT COALESCE(MAX(log_id),0) AS m FROM Audit_Log")[0]["m"]
    meta = ACTIONS[kind]
    resp = {"ok": True, "title": title or meta["title"], "routine": meta["routine"], "sql": sql_text,
            "steps": steps if steps is not None else meta["steps"]}
    try:
        resp.update(work(cur) or {})
    except mysql.connector.Error as e:
        resp.update(ok=False, error=e.msg, errno=e.errno)
    resp["diff"] = diff(before, snapshot(cur))
    resp["triggers"] = fetch(cur, "SELECT * FROM Audit_Log WHERE log_id > %s ORDER BY log_id", (last,))
    c.close()
    return resp


def call_out(cur, call_sql, params, out_var):
    """CALL a procedure with an OUT parameter, then read it back with SELECT (as the UI displays)."""
    cur.execute(call_sql, params)
    while cur.nextset():
        pass
    cur.execute(f"SELECT {out_var} AS v")
    return cur.fetchone()["v"]


def lit(v):
    """Format a Python value as a SQL literal for the 'SQL sent' display."""
    if v is None or v == "":
        return "NULL"
    if isinstance(v, (int, float)):
        return str(v)
    return "'" + str(v).replace("'", "''") + "'"


def num(v, name, allow_null=False, cast=int):
    if v in (None, ""):
        if allow_null:
            return None
        raise ValueError(f"{name} is required")
    try:
        return cast(v)
    except (TypeError, ValueError):
        raise ValueError(f"{name} must be a number")


def day(v, name):
    v = str(v or "").strip()
    if not v:
        return None
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
        raise ValueError(f"{name} must look like YYYY-MM-DD")
    return v


@app.errorhandler(ValueError)
def bad_input(e):
    return jsonify(ok=False, error=str(e), title="Check the form", sql="", steps=[], diff=[], triggers=[]), 200


@app.route("/")
def index():
    return render_template("index.html")


@app.route("/download/queries.sql")
def download_queries():
    return send_file(os.path.join(BASE, "sql", "06_queries.sql"), as_attachment=True,
                     download_name="keynest_queries.sql")


# ======================================================================= reads for the pages
@app.get("/api/overview")
def overview():
    c = conn()
    cur = c.cursor(dictionary=True)
    d = {}
    d["stats"] = fetch(cur, """SELECT
        (SELECT COUNT(*) FROM Units) AS units,
        (SELECT COUNT(*) FROM Units WHERE status='OCCUPIED') AS let_units,
        (SELECT COUNT(*) FROM Units WHERE status='MAINTENANCE') AS repair_units,
        (SELECT COALESCE(SUM(amount_due),0) FROM Rent_Invoices
           WHERE billing_month = DATE_FORMAT(CURDATE(),'%Y-%m-01')) AS billed_now,
        (SELECT COALESCE(SUM(amount_paid),0) FROM Rent_Invoices
           WHERE billing_month = DATE_FORMAT(CURDATE(),'%Y-%m-01')) AS collected_now,
        (SELECT COALESCE(SUM(amount_due+late_fee-amount_paid),0) FROM Rent_Invoices WHERE status='OVERDUE') AS overdue_amount,
        (SELECT COUNT(*) FROM Rent_Invoices WHERE status='OVERDUE') AS overdue_count,
        (SELECT COUNT(*) FROM Maintenance_Requests WHERE status<>'COMPLETED') AS open_repairs,
        (SELECT COUNT(*) FROM Maintenance_Requests WHERE status<>'COMPLETED' AND priority IN ('HIGH','URGENT')) AS serious_repairs,
        (SELECT COUNT(*) FROM Tenant_Profile WHERE standing='FLAGGED') AS flagged,
        DATE_FORMAT(CURDATE(),'%M %Y') AS month_label""")[0]
    d["months"] = fetch(cur, """SELECT DATE_FORMAT(billing_month,'%b') AS label, billing_month AS month,
        SUM(amount_due) AS billed, SUM(amount_paid) AS collected
        FROM Rent_Invoices
        WHERE billing_month >= DATE_SUB(DATE_FORMAT(CURDATE(),'%Y-%m-01'), INTERVAL 5 MONTH)
        GROUP BY billing_month ORDER BY billing_month""")
    d["overdue"] = fetch(cur, """SELECT i.invoice_id, t.name AS tenant, u.unit_no, p.name AS property,
        DATE_FORMAT(i.billing_month,'%b %Y') AS month, DATEDIFF(CURDATE(), i.due_date) AS days_late,
        i.amount_due + i.late_fee - i.amount_paid AS balance
        FROM Rent_Invoices i JOIN Leases l ON l.lease_id=i.lease_id JOIN Tenants t ON t.tenant_id=l.tenant_id
        JOIN Units u ON u.unit_id=l.unit_id JOIN Properties p ON p.property_id=u.property_id
        WHERE i.status='OVERDUE' ORDER BY days_late DESC, balance DESC LIMIT 6""")
    d["expiring"] = fetch(cur, """SELECT l.lease_id, t.name AS tenant, u.unit_no, p.name AS property, l.end_date,
        DATEDIFF(l.end_date, CURDATE()) AS days_left
        FROM Leases l JOIN Tenants t ON t.tenant_id=l.tenant_id JOIN Units u ON u.unit_id=l.unit_id
        JOIN Properties p ON p.property_id=u.property_id
        WHERE l.status='ACTIVE' AND l.end_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL 60 DAY)
        ORDER BY l.end_date""")
    d["repairs"] = fetch(cur, """SELECT r.request_id, r.title, r.priority, r.status, u.unit_no, p.name AS property
        FROM Maintenance_Requests r JOIN Units u ON u.unit_id=r.unit_id JOIN Properties p ON p.property_id=u.property_id
        WHERE r.status<>'COMPLETED' AND r.priority IN ('HIGH','URGENT')
        ORDER BY FIELD(r.priority,'URGENT','HIGH'), r.raised_on LIMIT 5""")
    c.close()
    return jsonify(d)


@app.get("/api/buildings")
def buildings():
    c = conn()
    cur = c.cursor(dictionary=True)
    props = fetch(cur, """SELECT v.property_id, v.property, v.city, v.owner, v.total_units, v.occupied, v.vacant,
        v.under_repair, v.occupancy_pct, p.property_type, p.address, p.floors
        FROM v_property_occupancy v JOIN Properties p ON p.property_id=v.property_id ORDER BY v.property_id""")
    units = fetch(cur, """SELECT u.unit_id, u.property_id, u.unit_no, u.floor_no, u.bedrooms, u.bathrooms, u.area_sqft,
        u.monthly_rent, u.security_deposit, u.status, t.name AS tenant, l.lease_id,
        EXISTS(SELECT 1 FROM Rent_Invoices i WHERE i.lease_id=l.lease_id AND i.status='OVERDUE') AS overdue
        FROM Units u LEFT JOIN Leases l ON l.unit_id=u.unit_id AND l.status='ACTIVE'
        LEFT JOIN Tenants t ON t.tenant_id=l.tenant_id ORDER BY u.property_id, u.floor_no, u.unit_no""")
    c.close()
    return jsonify({"properties": props, "units": units})


@app.get("/api/unit/<int:uid>")
def unit_sheet(uid):
    c = conn()
    cur = c.cursor(dictionary=True)
    u = fetch(cur, """SELECT u.*, p.name AS property, p.city FROM Units u JOIN Properties p ON p.property_id=u.property_id
                      WHERE u.unit_id=%s""", (uid,))
    if not u:
        c.close()
        return jsonify(error="unknown unit"), 404
    d = {"unit": u[0]}
    lease = fetch(cur, """SELECT l.*, t.name AS tenant, t.phone, tp.standing FROM Leases l
        JOIN Tenants t ON t.tenant_id=l.tenant_id JOIN Tenant_Profile tp ON tp.tenant_id=t.tenant_id
        WHERE l.unit_id=%s AND l.status='ACTIVE'""", (uid,))
    d["lease"] = lease[0] if lease else None
    d["invoices"] = fetch(cur, """SELECT i.invoice_id, DATE_FORMAT(i.billing_month,'%b %Y') AS month, i.status,
        i.amount_due + i.late_fee - i.amount_paid AS balance, i.amount_due FROM Rent_Invoices i
        WHERE i.lease_id=%s ORDER BY i.billing_month DESC LIMIT 4""", (lease[0]["lease_id"],)) if lease else []
    d["requests"] = fetch(cur, """SELECT request_id, title, priority, status FROM Maintenance_Requests
        WHERE unit_id=%s ORDER BY FIELD(status,'IN_PROGRESS','OPEN','COMPLETED'), raised_on DESC LIMIT 5""", (uid,))
    d["history"] = fetch(cur, """SELECT t.name AS tenant, l.start_date, l.end_date, l.status FROM Leases l
        JOIN Tenants t ON t.tenant_id=l.tenant_id WHERE l.unit_id=%s AND l.status<>'ACTIVE'
        ORDER BY l.start_date DESC LIMIT 3""", (uid,))
    c.close()
    return jsonify(d)


@app.get("/api/state")
def state():
    """Everything the forms need to fill their drop-downs."""
    c = conn()
    cur = c.cursor(dictionary=True)
    d = {
     "tenants": fetch(cur, """SELECT t.tenant_id, t.name, tp.standing,
         (SELECT COUNT(*) FROM Leases l WHERE l.tenant_id=t.tenant_id AND l.status='ACTIVE') AS active_leases
         FROM Tenants t JOIN Tenant_Profile tp ON tp.tenant_id=t.tenant_id ORDER BY t.name"""),
     "units": fetch(cur, """SELECT u.unit_id, u.unit_no, p.name AS property, u.status, u.monthly_rent
         FROM Units u JOIN Properties p ON p.property_id=u.property_id ORDER BY p.name, u.unit_no"""),
     "vendors": fetch(cur, "SELECT vendor_id, name, trade, rating FROM Vendors ORDER BY trade, name"),
     "properties": fetch(cur, "SELECT property_id, name FROM Properties ORDER BY name"),
    }
    c.close()
    return jsonify(d)


@app.get("/api/tenants")
def tenants():
    c = conn()
    cur = c.cursor(dictionary=True)
    rows = fetch(cur, """SELECT t.tenant_id, t.name, t.email, t.phone, t.occupation, tp.standing,
        fn_tenant_dues(t.tenant_id) AS owes,
        (SELECT CONCAT(p.name, ', ', u.unit_no) FROM Leases l JOIN Units u ON u.unit_id=l.unit_id
           JOIN Properties p ON p.property_id=u.property_id
           WHERE l.tenant_id=t.tenant_id AND l.status='ACTIVE' ORDER BY l.start_date LIMIT 1) AS home
        FROM Tenants t JOIN Tenant_Profile tp ON tp.tenant_id=t.tenant_id ORDER BY t.name""")
    c.close()
    return jsonify(rows)


@app.get("/api/leases")
def leases():
    st = request.args.get("status", "ACTIVE")
    where = {"ACTIVE": "WHERE l.status = 'ACTIVE'", "PAST": "WHERE l.status <> 'ACTIVE'"}.get(st, "")
    c = conn()
    cur = c.cursor(dictionary=True)
    rows = fetch(cur, f"""SELECT l.lease_id, t.name AS tenant, p.name AS property, u.unit_no, l.start_date, l.end_date,
        l.monthly_rent, l.security_deposit, l.status, s.refund_amount, s.balance_payable
        FROM Leases l JOIN Tenants t ON t.tenant_id=l.tenant_id JOIN Units u ON u.unit_id=l.unit_id
        JOIN Properties p ON p.property_id=u.property_id LEFT JOIN Lease_Settlements s ON s.lease_id=l.lease_id
        {where} ORDER BY l.status, l.end_date""")
    c.close()
    return jsonify(rows)


@app.get("/api/invoices")
def invoices():
    flt = request.args.get("filter", "open")
    where = {"open": "WHERE i.status IN ('PENDING','PARTIAL','OVERDUE')", "paid": "WHERE i.status='PAID'",
             "all": ""}.get(flt, "")
    c = conn()
    cur = c.cursor(dictionary=True)
    rows = fetch(cur, f"""SELECT i.invoice_id, t.name AS tenant, p.name AS property, u.unit_no,
        DATE_FORMAT(i.billing_month,'%b %Y') AS month, i.due_date, i.amount_due, i.late_fee, i.amount_paid,
        fn_invoice_balance(i.invoice_id) AS balance, i.status
        FROM Rent_Invoices i JOIN Leases l ON l.lease_id=i.lease_id JOIN Tenants t ON t.tenant_id=l.tenant_id
        JOIN Units u ON u.unit_id=l.unit_id JOIN Properties p ON p.property_id=u.property_id
        {where} ORDER BY FIELD(i.status,'OVERDUE','PARTIAL','PENDING','PAID','SETTLED'), i.billing_month DESC, t.name
        LIMIT 300""")
    pays = fetch(cur, """SELECT py.payment_id, py.paid_on, py.amount, py.method, t.name AS tenant
        FROM Payments py JOIN Rent_Invoices i ON i.invoice_id=py.invoice_id JOIN Leases l ON l.lease_id=i.lease_id
        JOIN Tenants t ON t.tenant_id=l.tenant_id ORDER BY py.paid_on DESC, py.payment_id DESC LIMIT 8""")
    c.close()
    return jsonify({"invoices": rows, "payments": pays})


@app.get("/api/requests")
def requests_board():
    c = conn()
    cur = c.cursor(dictionary=True)
    rows = fetch(cur, """SELECT r.request_id, r.title, r.description, r.priority, r.status, r.raised_on, r.completed_on,
        r.cost, DATEDIFF(CURDATE(), r.raised_on) AS age_days, u.unit_no, p.name AS property,
        t.name AS tenant, v.name AS vendor, v.trade
        FROM Maintenance_Requests r JOIN Units u ON u.unit_id=r.unit_id JOIN Properties p ON p.property_id=u.property_id
        LEFT JOIN Tenants t ON t.tenant_id=r.tenant_id LEFT JOIN Vendors v ON v.vendor_id=r.vendor_id
        ORDER BY FIELD(r.priority,'URGENT','HIGH','MEDIUM','LOW'), r.raised_on""")
    c.close()
    return jsonify(rows)


# ======================================================================= actions (procedures)
@app.post("/api/lease/new")
def lease_new():
    j = request.get_json()
    t, u = num(j.get("tenant_id"), "tenant"), num(j.get("unit_id"), "unit")
    months = num(11 if j.get("months") in (None, "") else j.get("months"), "term in months")   # 0 must reach the procedure
    start = day(j.get("start_date"), "start date")
    text = f"CALL sp_create_lease({t}, {u}, {lit(start)}, {months}, @new_lease_id);\nSELECT @new_lease_id;"

    def work(cur):
        n = call_out(cur, "CALL sp_create_lease(%s, %s, %s, %s, @new_lease_id)", (t, u, start, months), "@new_lease_id")
        return {"message": f"Lease #{n} started."}
    return jsonify(run_action("lease_new", text, work))


@app.post("/api/lease/end")
def lease_end():
    j = request.get_json()
    lid = num(j.get("lease_id"), "lease")
    dmg = num(j.get("damage") or 0, "damage charges", cast=float)
    out, rem = day(j.get("move_out"), "move-out date"), (j.get("remarks") or "").strip()[:100] or None
    text = f"CALL sp_end_lease({lid}, {dmg}, {lit(out)}, {lit(rem)}, @refund);\nSELECT @refund;"

    def work(cur):
        r = call_out(cur, "CALL sp_end_lease(%s, %s, %s, %s, @refund)", (lid, dmg, out, rem), "@refund")
        return {"message": f"Lease #{lid} ended. Deposit refund: Rs.{float(r):,.2f}."}
    return jsonify(run_action("lease_end", text, work))


@app.post("/api/invoices/generate")
def gen_invoices():
    m = (request.get_json().get("month") or "").strip()          # 'YYYY-MM' from <input type=month>
    if m and not re.fullmatch(r"\d{4}-\d{2}", m):
        raise ValueError("month must look like YYYY-MM")
    first = f"{m}-01" if m else None
    text = f"CALL sp_generate_invoices({lit(first)}, @n);\nSELECT @n;"

    def work(cur):
        n = call_out(cur, "CALL sp_generate_invoices(%s, @n)", (first,), "@n")
        return {"message": f"{n} invoice(s) created."}
    return jsonify(run_action("invoices", text, work))


@app.post("/api/overdue")
def overdue():
    def work(cur):
        n = call_out(cur, "CALL sp_mark_overdue(@n)", (), "@n")
        return {"message": f"{n} invoice(s) marked overdue."}
    return jsonify(run_action("overdue", "CALL sp_mark_overdue(@n);\nSELECT @n;", work))


@app.post("/api/payment")
def payment():
    j = request.get_json()
    inv = num(j.get("invoice_id"), "invoice")
    amt = num(j.get("amount"), "amount", allow_null=True, cast=float)
    method, ref = j.get("method") or "UPI", (j.get("reference") or "").strip()[:40] or None
    paid_on = day(j.get("paid_on"), "payment date")
    text = f"CALL sp_record_payment({inv}, {lit(amt)}, {lit(method)}, {lit(ref)}, {lit(paid_on)}, @payment_id);\nSELECT @payment_id;"

    def work(cur):
        n = call_out(cur, "CALL sp_record_payment(%s, %s, %s, %s, %s, @payment_id)",
                     (inv, amt, method, ref, paid_on), "@payment_id")
        return {"message": f"Payment #{n} recorded."}
    return jsonify(run_action("payment", text, work))


@app.post("/api/tenant/new")
def tenant_new():
    j = request.get_json()
    vals = [(j.get(k) or "").strip() for k in ("name", "email", "phone")]
    if not all(vals):
        raise ValueError("name, email and phone are required")
    occ = (j.get("occupation") or "").strip() or None
    text = ("INSERT INTO Tenants (name, email, phone, occupation)\n"
            f"VALUES ({', '.join(lit(v) for v in vals)}, {lit(occ)});")

    def work(cur):
        cur.execute("INSERT INTO Tenants (name, email, phone, occupation) VALUES (%s,%s,%s,%s)", (*vals, occ))
        return {"message": f"{vals[0]} added."}
    return jsonify(run_action("tenant_new", text, work))


@app.post("/api/unit/rent")
def unit_rent():
    j = request.get_json()
    uid, rent = num(j.get("unit_id"), "unit"), num(j.get("rent"), "rent", cast=float)
    text = f"UPDATE Units SET monthly_rent = {rent} WHERE unit_id = {uid};"

    def work(cur):
        cur.execute("UPDATE Units SET monthly_rent = %s WHERE unit_id = %s", (rent, uid))
        return {"message": f"Rent updated to Rs.{rent:,.0f}."}
    return jsonify(run_action("rent", text, work))


@app.post("/api/request/new")
def request_new():
    j = request.get_json()
    uid = num(j.get("unit_id"), "unit")
    tid = num(j.get("tenant_id"), "tenant", allow_null=True)
    title, desc = (j.get("title") or "").strip(), (j.get("description") or "").strip() or None
    pr = j.get("priority") or "MEDIUM"
    text = f"CALL sp_raise_request({uid}, {lit(tid)}, {lit(title)}, {lit(desc)}, {lit(pr)}, @request_id);\nSELECT @request_id;"

    def work(cur):
        n = call_out(cur, "CALL sp_raise_request(%s, %s, %s, %s, %s, @request_id)", (uid, tid, title, desc, pr), "@request_id")
        return {"message": f"Request #{n} raised."}
    return jsonify(run_action("request_new", text, work))


@app.post("/api/request/update")
def request_update():
    j = request.get_json()
    rid, st = num(j.get("request_id"), "request"), j.get("status")
    vid = num(j.get("vendor_id"), "vendor", allow_null=True)
    cost = num(j.get("cost"), "cost", allow_null=True, cast=float)
    text = f"CALL sp_update_request({rid}, {lit(st)}, {lit(vid)}, {lit(cost)});"

    def work(cur):
        cur.callproc("sp_update_request", (rid, st, vid, cost))
        return {"message": f"Request #{rid} is now {st.replace('_', ' ').lower()}."}
    return jsonify(run_action("request_update", text, work))


@app.post("/api/report/property")
def report_property():
    pid = num(request.get_json().get("property_id"), "property")

    def work(cur):
        cur.callproc("sp_property_report", (pid,))
        return {"results": result_sets(cur), "message": "Read-only report."}
    return jsonify(run_action("report_property", f"CALL sp_property_report({pid});", work))


@app.post("/api/report/tenant")
def report_tenant():
    tid = num(request.get_json().get("tenant_id"), "tenant")

    def work(cur):
        cur.callproc("sp_tenant_statement", (tid,))
        return {"results": result_sets(cur), "message": "Read-only report."}
    return jsonify(run_action("report_tenant", f"CALL sp_tenant_statement({tid});", work))


# ======================================================================= queries, console, tables, code
def result_payload(cur, sql, explain):
    cur.execute(sql)
    cols = [d[0] for d in cur.description]
    rows = cur.fetchmany(500)
    cur.fetchall()
    out = {"results": [{"columns": cols, "rows": rows}], "message": f"{len(rows)} row(s)."}
    if explain:
        cur.execute("EXPLAIN " + sql)
        out["explain"] = {"columns": [d[0] for d in cur.description], "rows": cur.fetchall()}
    return out


@app.get("/api/queries")
def queries():
    return jsonify(QUERIES)


@app.post("/api/query/<int:qid>")
def run_query(qid):
    q = next((x for x in QUERIES if x["id"] == qid), None)
    if not q:
        return jsonify(ok=False, error="No such query"), 404
    explain = bool((request.get_json(silent=True, force=True) or {}).get("explain"))
    return jsonify(run_action("query", q["sql"], lambda cur: result_payload(cur, q["sql"], explain),
                              title=f"Query {qid}: {q['title']}", steps=q["explain"], readonly=True))


READONLY = re.compile(r"^\s*(select|show|describe|desc|explain|with)\b", re.I)


@app.post("/api/console")
def console():
    sql = (request.get_json().get("sql") or "").strip().rstrip(";").strip()
    if not sql or ";" in sql or not READONLY.match(sql) or re.search(r"\binto\b", sql, re.I):
        return jsonify(ok=False, title="SQL console (read-only)", sql=sql, steps=[], diff=[], triggers=[],
                       error="Only a single SELECT, SHOW, DESCRIBE or EXPLAIN statement is allowed here.")
    return jsonify(run_action("console", sql + ";", lambda cur: result_payload(cur, sql, False), readonly=True))


@app.get("/api/tables")
def tables():
    c = conn()
    cur = c.cursor(dictionary=True)
    out = [{"name": t, "rows": fetch(cur, f"SELECT COUNT(*) AS n FROM {t}")[0]["n"]} for t in TABLES]
    c.close()
    return jsonify(out)


@app.get("/api/table/<name>")
def table(name):
    if name not in TABLES:
        return jsonify(error="unknown table"), 404
    c = conn()
    cur = c.cursor()
    order = PK[name] + (" DESC" if name == "Audit_Log" else "")
    cur.execute(f"SELECT * FROM {name} ORDER BY {order} LIMIT 300")
    cols = [d[0] for d in cur.description]
    rows = [dict(zip(cols, r)) for r in cur.fetchall()]
    c.close()
    return jsonify({"columns": cols, "rows": rows})


@app.get("/api/code")
def code_list():
    c = conn()
    cur = c.cursor(dictionary=True)
    items = []
    for r in fetch(cur, """SELECT TRIGGER_NAME AS name, EVENT_OBJECT_TABLE AS tbl, ACTION_TIMING AS timing,
                 EVENT_MANIPULATION AS ev FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA=DATABASE() ORDER BY name"""):
        items.append({"type": "trigger", "name": r["name"], "info": f"{r['timing']} {r['ev']} on {r['tbl']}"})
    for r in fetch(cur, """SELECT ROUTINE_NAME AS name, ROUTINE_TYPE AS t FROM information_schema.ROUTINES
                 WHERE ROUTINE_SCHEMA=DATABASE() ORDER BY t DESC, name"""):
        items.append({"type": r["t"].lower(), "name": r["name"], "info": r["t"].lower()})
    for r in fetch(cur, "SELECT TABLE_NAME AS name FROM information_schema.VIEWS WHERE TABLE_SCHEMA=DATABASE() ORDER BY name"):
        items.append({"type": "view", "name": r["name"], "info": "view"})
    for it in items:
        it["note"] = CODE_NOTES.get(it["name"], "")
    c.close()
    return jsonify(items)


@app.get("/api/source/<kind>/<name>")
def source(kind, name):
    idx = {"trigger": 2, "procedure": 2, "function": 2, "view": 1}
    if kind not in idx or not re.fullmatch(r"[A-Za-z0-9_]+", name):
        return jsonify(error="bad request"), 400
    c = conn()
    cur = c.cursor()
    cur.execute(f"SHOW CREATE {kind.upper()} {name}")
    row = cur.fetchone()
    c.close()
    src = row[idx[kind]] if row else ""
    return jsonify({"name": name, "source": re.sub(r"DEFINER=`[^`]*`@`[^`]*`\s*", "", src)})


if __name__ == "__main__":
    print("KeyNest is running at http://127.0.0.1:5000")
    app.run(debug=False, port=5000)
