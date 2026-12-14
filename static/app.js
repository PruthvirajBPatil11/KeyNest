/* KeyNest front end. Plain JavaScript, no build step.
   Every button calls the Flask API, which calls a stored procedure; the response
   (SQL, trigger log, row diff) is shown in the Inspector drawer. */
(() => {
'use strict';

/* ------------------------------------------------------------------ helpers */
const $  = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const esc = s => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const inr  = n => '₹' + Math.round(Number(n) || 0).toLocaleString('en-IN');
const inr2 = n => '₹' + (Number(n) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const parseD = s => { const [y, m, d] = String(s).slice(0, 10).split('-').map(Number); return new Date(y, m - 1, d); };
const dfmt = s => s ? parseD(s).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : '';
const todayISO = () => new Date().toLocaleDateString('en-CA');
const human = s => String(s).toLowerCase().replace(/_/g, ' ').replace(/^./, c => c.toUpperCase());
const plural = (n, one, many) => `${n} ${n === 1 ? one : many || one + 's'}`;
const UNIT_LABEL = { VACANT: 'Vacant', OCCUPIED: 'Let', MAINTENANCE: 'Under repair' };
const CHIP = { ACTIVE: 'ok', PAID: 'ok', GOOD: 'ok', COMPLETED: 'ok', OCCUPIED: 'info', VACANT: 'mute', MAINTENANCE: 'warn',
  OVERDUE: 'bad', FLAGGED: 'bad', URGENT: 'bad', PENDING: 'warn', PARTIAL: 'warn', OPEN: 'warn', HIGH: 'warn',
  IN_PROGRESS: 'info', MEDIUM: 'info', LOW: 'mute', ENDED: 'mute', TERMINATED: 'mute', SETTLED: 'mute' };
const chip = (st, label) => `<span class="chip ${CHIP[st] || 'mute'}">${esc(label || UNIT_LABEL[st] || human(st))}</span>`;

async function api(path, body) {
  const opt = body === undefined ? {} : { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) };
  const r = await fetch(path, opt);
  return r.json();
}

const KW = 'SELECT|FROM|WHERE|JOIN|LEFT|RIGHT|INNER|ON|AS|AND|OR|NOT|IN|EXISTS|GROUP BY|ORDER BY|HAVING|LIMIT|DESC|ASC|BETWEEN|CASE|WHEN|THEN|ELSE|END|COUNT|SUM|AVG|MAX|MIN|ROUND|DISTINCT|DATEDIFF|DATE_ADD|DATE_FORMAT|CURDATE|INTERVAL|CALL|INSERT INTO|VALUES|UPDATE|SET|DELETE|USE|SHOW|DESCRIBE|EXPLAIN|IS|NULL|DAY|LIKE|UNION|WITH';
const KWRE = new RegExp(`(--[^\\n]*)|('(?:[^'\\\\]|\\\\.)*')|\\b(${KW})\\b|\\b(\\d+(?:\\.\\d+)?)\\b`, 'gi');
const sqlHtml = s => esc(s).replace(KWRE, (m, c, str, kw, n) =>
  c ? `<i class="c">${c}</i>` : str ? `<i class="s">${str}</i>` : kw ? `<i class="k">${kw}</i>` : `<i class="n">${n}</i>`);

function rawTable(cols, rows) {
  if (!rows || !rows.length) return '<p class="empty">No rows.</p>';
  const cell = v => v === null || v === undefined ? '<td class="null">NULL</td>'
    : `<td class="${typeof v === 'number' ? 'num' : ''}">${esc(v)}</td>`;
  return `<div class="tablewrap"><table><thead><tr>${cols.map(c => `<th>${esc(c)}</th>`).join('')}</tr></thead>
    <tbody>${rows.map(r => `<tr>${cols.map(c => cell(r[c])).join('')}</tr>`).join('')}</tbody></table></div>`;
}

/* ------------------------------------------------------------------ state */
const S = { page: null, unit: null, units: [], props: [], unitById: {}, inv: {}, tenants: [], req: {},
  watch: localStorage.getItem('kn-watch') !== '0', leaseFilter: 'ACTIVE', rentFilter: 'open', tq: '',
  queries: [], q: 1, qres: {}, dbTab: 'tables', dbTable: 'Owners', code: [], codeSel: null, last: null };

const getState = () => api('/api/state');
const setActions = html => { $('#h-actions').innerHTML = html; };

/* ------------------------------------------------------------------ feedback: toast, tooltip, inspector */
let toastT;
function toast(msg, bad) {
  const t = $('#toast');
  t.textContent = msg; t.classList.toggle('bad', !!bad); t.classList.add('show');
  clearTimeout(toastT); toastT = setTimeout(() => t.classList.remove('show'), 3600);
}

const tip = $('#tip');
document.addEventListener('mouseover', e => {
  const w = e.target.closest('[data-tip]');
  if (!w) return;
  const u = S.unitById[w.dataset.tip];
  if (!u) return;
  tip.innerHTML = `<b>Unit ${esc(u.unit_no)}</b><span>${esc(UNIT_LABEL[u.status])}${u.tenant ? ', ' + esc(u.tenant) : ''}<br>${u.bedrooms} bed, ${inr(u.monthly_rent)} a month${u.overdue ? '<br><strong>Rent overdue</strong>' : ''}</span>`;
  const r = w.getBoundingClientRect();
  tip.style.left = Math.min(innerWidth - 280, Math.max(8, r.left + r.width / 2 - 110)) + 'px';
  tip.style.top = (r.bottom + 10) + 'px';
  tip.classList.add('show');
});
document.addEventListener('mouseout', e => { if (e.target.closest('[data-tip]')) tip.classList.remove('show'); });

const insp = $('#insp');
const openInsp = () => { insp.classList.add('open'); insp.setAttribute('aria-hidden', 'false'); };
const closeInsp = () => { insp.classList.remove('open'); insp.setAttribute('aria-hidden', 'true'); };

function valueStr(v) { return v === null || v === undefined ? 'NULL' : String(v); }

function renderInspector(r) {
  $('#insp-title').textContent = r.title || 'Database activity';
  $('#insp-routine').textContent = r.routine ? `Runs ${r.routine}` : (r.ok ? 'Read-only statement' : 'Rejected');
  let h = '';
  if (r.ok) {
    h += `<div class="verdict ok"><div>Done<small>${esc(r.message || '')}</small></div></div>`;
  } else {
    h += `<div class="verdict bad"><div>Rejected by the database<small>${esc(r.error)}</small></div></div>`;
  }
  if (r.sql) h += `<div class="isec"><h3>SQL sent</h3><pre class="code">${sqlHtml(r.sql)}</pre></div>`;
  if (r.steps && r.steps.length) h += `<div class="isec"><h3>What happens inside</h3><ol>${r.steps.map(s => `<li>${esc(s)}</li>`).join('')}</ol></div>`;

  const fires = (r.triggers || []).map(t => `<div class="fire"><code>${esc(t.source_name)}</code><span>${esc(t.message)}</span></div>`);
  if (!r.ok) {
    const m = /^(trg_\w+|sp_\w+)/.exec(r.error || '');
    if (m) fires.unshift(`<div class="fire bad"><code>${esc(m[1])}</code><span>Raised an error, so the whole transaction was rolled back.</span></div>`);
  }
  if (fires.length) h += `<div class="isec"><h3>Triggers and procedures that wrote to the log</h3>${fires.join('')}</div>`;

  if (r.results && r.results.length) {
    h += `<div class="isec insp-res"><h3>Result</h3>${r.results.map(s => rawTable(s.columns, s.rows)).join('')}</div>`;
  } else if (r.diff && r.diff.length) {
    h += `<div class="isec"><h3>Rows changed <em>(table snapshot before and after)</em></h3>` + r.diff.map(d => {
      const ins = d.inserted.map(row => `<div class="dl new"><span class="tagx">New row</span>${Object.entries(row).map(([k, v]) => `${esc(k)} <strong>${esc(valueStr(v))}</strong>`).join(', ')}</div>`);
      const upd = d.updated.map(u => `<div class="dl chg"><span class="tagx">Row ${esc(u.id)}</span>${Object.entries(u.changes).map(([k, [a, b]]) => `${esc(k)} <s>${esc(valueStr(a))}</s> → <em>${esc(valueStr(b))}</em>`).join(', ')}</div>`);
      return `<div class="diffbox"><b>${esc(d.table)}</b>${ins.join('')}${upd.join('')}</div>`;
    }).join('') + '</div>';
  } else {
    h += `<div class="isec"><h3>Rows changed</h3><p class="nochange">${r.ok ? 'No rows changed.' : 'Nothing was saved. The transaction was rolled back.'}</p></div>`;
  }
  $('#insp-body').innerHTML = h;
  $('#insp-body').scrollTop = 0;
}

function showResult(r) {
  S.last = r;
  renderInspector(r);
  toast(r.ok ? (r.message || 'Done') : r.error, !r.ok);
  if (S.watch || !r.ok) openInsp();
}

async function perform(path, body) {
  let r;
  try { r = await api(path, body); }
  catch (e) { toast('Cannot reach the server. Is app.py still running?', true); return null; }
  showResult(r);
  if (r.ok) await PAGES[S.page].load();
  return r;
}

/* ------------------------------------------------------------------ dialog helper */
function fieldHtml(f) {
  if (Array.isArray(f)) return `<div class="two">${f.map(fieldHtml).join('')}</div>`;
  const id = 'f-' + f.name;
  let ctl;
  if (f.options) {
    ctl = `<select id="${id}" name="${f.name}" ${f.required ? 'required' : ''}>${f.blank ? `<option value="">${esc(f.blank)}</option>` : ''}${f.options.map(o =>
      `<option value="${esc(o.v)}" ${String(o.v) === String(f.value) ? 'selected' : ''}>${esc(o.l)}</option>`).join('')}</select>`;
  } else if (f.type === 'textarea') {
    ctl = `<textarea id="${id}" name="${f.name}" maxlength="255">${esc(f.value || '')}</textarea>`;
  } else {
    ctl = `<input id="${id}" name="${f.name}" type="${f.type || 'text'}" value="${esc(f.value ?? '')}" ${f.step ? `step="${f.step}"` : ''}
      ${f.min !== undefined ? `min="${f.min}"` : ''} ${f.required ? 'required' : ''} ${f.placeholder ? `placeholder="${esc(f.placeholder)}"` : ''}>`;
  }
  return `<label class="field"><span>${esc(f.label)}</span>${ctl}${f.hint ? `<small>${esc(f.hint)}</small>` : ''}</label>`;
}

function modal({ title, intro, fields, submit = 'Save', danger = false, onSubmit }) {
  const dlg = $('#dlg');
  dlg.innerHTML = `<form><h2 id="dlg-title">${esc(title)}</h2>${intro ? `<p class="intro">${intro}</p>` : ''}
    ${fields.map(fieldHtml).join('')}
    <div class="actions"><button type="button" class="btn quiet" data-close>Cancel</button>
    <button type="submit" class="btn ${danger ? 'danger' : ''}">${esc(submit)}</button></div></form>`;
  const form = $('form', dlg);
  form.addEventListener('submit', async e => {
    e.preventDefault();
    const data = Object.fromEntries(new FormData(form));
    dlg.close();
    await onSubmit(data);
  });
  $('[data-close]', dlg).addEventListener('click', () => dlg.close());
  dlg.showModal();
  const first = $('input:not([type=hidden]),select,textarea', form);
  if (first) first.focus();
}

/* ------------------------------------------------------------------ skyline */
function windowBtn(u, i) {
  const cls = u.status === 'OCCUPIED' ? 'occ' : u.status === 'MAINTENANCE' ? 'mnt' : 'vac';
  const label = `Unit ${u.unit_no}, ${UNIT_LABEL[u.status]}${u.tenant ? ', ' + u.tenant : ''}${u.overdue ? ', rent overdue' : ''}`;
  return `<button class="win ${cls}${u.overdue ? ' late' : ''}${u.unit_id === S.unit && S.page === 'buildings' ? ' sel' : ''}" style="--i:${i}"
    data-act="unit" data-unit="${u.unit_id}" data-tip="${u.unit_id}" aria-label="${esc(label)}"></button>`;
}

function skyline(size) {
  let i = 0;
  const cols = S.props.map(p => {
    const us = S.units.filter(u => u.property_id === p.property_id);
    const floors = [...new Set(us.map(u => u.floor_no))].sort((a, b) => b - a);
    const rows = floors.map(f => `<div class="floor">${us.filter(u => u.floor_no === f).map(u => windowBtn(u, i++)).join('')}</div>`).join('');
    return `<div class="bldg"><div class="tower"><div class="roof"></div><div class="shaft">${rows}</div><div class="door"></div></div>
      <div class="bname"><b>${esc(p.property)}</b>${p.occupied} of ${p.total_units} let, ${esc(p.city)}</div></div>`;
  }).join('');
  const first = !S.skyShown; S.skyShown = true;      // the windows light up once per visit, not after every action
  return `<div class="sky ${size}${first ? ' first' : ''}" role="group" aria-label="Skyline of all properties, one window per unit">
    <div class="sky-row">${cols}</div>
    <div class="sky-key"><span><i style="background:var(--amber)"></i>Let</span><span><i style="background:#1C2C3B;box-shadow:inset 0 0 0 1px #3A5066"></i>Vacant</span>
    <span><i style="background:repeating-linear-gradient(135deg,#43566A 0 3px,#2B3B4C 3px 6px)"></i>Under repair</span>
    <span><i style="background:#EA5A52;width:10px;height:10px;border-radius:50%"></i>Rent overdue</span></div></div>`;
}

/* ------------------------------------------------------------------ overview */
function chartSvg(months) {
  const W = 520, H = 236, pl = 46, pr = 8, pt = 22, pb = 34;
  const max = Math.max(...months.map(m => +m.billed), 1);
  const top = Math.ceil(max / 100000) * 100000 || 100000;
  const gw = (W - pl - pr) / months.length, bw = Math.min(26, gw * .3);
  const y = v => pt + (H - pt - pb) * (1 - v / top);
  const lbl = v => v === 0 ? '0' : (v / 100000).toFixed(v % 100000 ? 1 : 0) + ' L';
  let s = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Rent billed and collected for the last six months">`;
  [0, top / 2, top].forEach(t => {
    s += `<line x1="${pl}" x2="${W - pr}" y1="${y(t)}" y2="${y(t)}" stroke="var(--line)" stroke-width="1"/><text x="${pl - 8}" y="${y(t) + 4}" text-anchor="end" font-size="12" fill="var(--ink-3)">${lbl(t)}</text>`;
  });
  months.forEach((m, i) => {
    const cx = pl + gw * i + gw / 2, pct = m.billed ? Math.round(100 * m.collected / m.billed) : 0;
    s += `<g><title>${m.label}: billed ${inr(m.billed)}, collected ${inr(m.collected)} (${pct}%)</title>
      <rect x="${cx - bw - 2}" y="${y(m.billed)}" width="${bw}" height="${y(0) - y(m.billed)}" rx="3" fill="#DCE5EE" stroke="#A9BBCB"/>
      <rect x="${cx + 2}" y="${y(m.collected)}" width="${bw}" height="${Math.max(0, y(0) - y(m.collected))}" rx="3" fill="var(--blue)"/>
      <text x="${cx}" y="${H - 12}" text-anchor="middle" font-size="12.5" fill="var(--ink-2)">${esc(m.label)}</text>
      <text x="${cx + 2 + bw / 2}" y="${y(m.collected) - 5}" text-anchor="middle" font-size="11.5" fill="var(--ink-2)" font-weight="600">${pct}%</text></g>`;
  });
  return s + '</svg>';
}

async function loadOverview() {
  const [d, b] = await Promise.all([api('/api/overview'), api('/api/buildings')]);
  S.props = b.properties; S.units = b.units; S.unitById = Object.fromEntries(b.units.map(u => [u.unit_id, u]));
  const s = d.stats;
  d.overdue.forEach(o => S.inv[o.invoice_id] = { invoice_id: o.invoice_id, tenant: o.tenant, unit_no: o.unit_no, property: o.property, month: o.month, balance: o.balance });

  const lede = `<p class="lede">
    <button class="fig" data-act="go" data-go="buildings">${s.let_units} of ${s.units}</button> homes are let${s.repair_units ? `, and ${plural(s.repair_units, 'is', 'are')} under repair` : ''}.
    <button class="fig" data-act="go" data-go="rent">${inr(s.collected_now)}</button> of ${inr(s.billed_now)} rent has come in for ${esc(s.month_label)}${s.overdue_count
      ? `, while <button class="fig bad" data-act="go" data-go="rent">${inr(s.overdue_amount)}</button> across ${plural(s.overdue_count, 'invoice')} is overdue` : ''}.
    ${s.open_repairs ? `<button class="fig" data-act="go" data-go="repairs">${s.open_repairs}</button> ${s.open_repairs === 1 ? 'repair is' : 'repairs are'} still open${s.serious_repairs ? `, ${s.serious_repairs} of them high priority` : ''}.` : 'No repairs are waiting.'}
  </p>`;

  const od = d.overdue.map(o => `<div class="row"><div class="who"><b>${esc(o.tenant)}</b><span>Unit ${esc(o.unit_no)}, ${esc(o.property)}, ${esc(o.month)}, ${o.days_late} days late</span></div>
    <div class="end"><span class="amt">${inr(o.balance)}</span><button class="btn sm ghost" data-act="pay" data-id="${o.invoice_id}">Record payment</button></div></div>`).join('');
  const ex = d.expiring.map(l => `<div class="row"><div class="who"><b>${esc(l.tenant)}</b><span>Unit ${esc(l.unit_no)}, ${esc(l.property)}</span></div>
    <div class="end"><span>Ends ${dfmt(l.end_date)}, in ${plural(l.days_left, 'day')}</span></div></div>`).join('');
  const rp = d.repairs.map(r => `<div class="row"><div class="who"><b>${esc(r.title)}</b><span>Unit ${esc(r.unit_no)}, ${esc(r.property)}</span></div>
    <div class="end">${chip(r.priority)}${chip(r.status)}</div></div>`).join('');
  const attn = (od ? `<h3>Rent overdue</h3>${od}` : '') + (ex ? `<h3>Leases ending within 60 days</h3>${ex}` : '') + (rp ? `<h3>Repairs to chase</h3>${rp}` : '');

  $('#page-overview').innerHTML = `${lede}${skyline('sm')}
    <div class="cols">
      <section class="panel"><div class="panel-h"><h2>Needs attention</h2><p>Straight from the overdue, lease and repair tables.</p></div>
        <div class="attn">${attn || '<p class="empty">Nothing needs attention right now.</p>'}</div></section>
      <section class="panel"><div class="panel-h"><h2>Rent, last six months</h2><p>Billed against collected, with the collection rate.</p></div>
        <div class="chart">${chartSvg(d.months)}</div>
        <div class="legend"><span><i style="background:#DCE5EE;border:1px solid #A9BBCB"></i>Billed</span><span><i style="background:var(--blue)"></i>Collected</span></div></section>
    </div>`;
  setActions('');
}

/* ------------------------------------------------------------------ buildings + unit sheet */
async function loadBuildings() {
  const b = await api('/api/buildings');
  S.props = b.properties; S.units = b.units; S.unitById = Object.fromEntries(b.units.map(u => [u.unit_id, u]));
  setActions(`<select id="prop-sel" aria-label="Property for the report">${S.props.map(p => `<option value="${p.property_id}">${esc(p.property)}</option>`).join('')}</select>
    <button class="btn ghost" data-act="propreport">Property report</button>`);
  $('#page-buildings').innerHTML = `<div class="split"><div>${skyline('big')}
    <p class="hint" style="margin:12px 0 22px">Click any window. A lit window is a let unit; the red dot marks overdue rent.</p>
    <section class="panel"><div class="panel-h"><h2>Properties</h2><p>From the view v_property_occupancy.</p></div><div class="tablewrap"><table>
    <thead><tr><th>Property</th><th>Owner</th><th class="num">Units</th><th>Occupancy</th><th class="num">Under repair</th></tr></thead><tbody>
    ${S.props.map(p => `<tr><td><b>${esc(p.property)}</b><span class="sub">${esc(p.address)}, ${esc(p.city)}</span></td><td>${esc(p.owner)}</td><td class="num">${p.total_units}</td>
      <td><div class="occbar"><i><b style="width:${p.occupancy_pct}%"></b></i><span>${Math.round(p.occupancy_pct)}%</span></div></td><td class="num">${p.under_repair || ''}</td></tr>`).join('')}
    </tbody></table></div></section></div>
    <aside class="panel sheet" id="sheet" aria-live="polite"></aside></div>`;
  if (S.unit && S.unitById[S.unit]) await loadSheet(S.unit);
  else $('#sheet').innerHTML = '<p class="empty-sheet">Select a window to see the unit, its lease and its repairs.</p>';
}

async function loadSheet(id) {
  S.unit = id;
  $$('.win').forEach(w => w.classList.toggle('sel', +w.dataset.unit === id));
  const [d, st] = await Promise.all([api('/api/unit/' + id), getState()]);
  const u = d.unit, l = d.lease;
  let h = `<div><div class="tags" style="margin-bottom:8px">${chip(u.status)}${l && l.standing === 'FLAGGED' ? chip('FLAGGED', 'Tenant flagged') : ''}</div>
    <h2>Unit ${esc(u.unit_no)}</h2><p class="where">${esc(u.property)}, ${esc(u.city)}</p></div>
    <dl class="facts"><div><dt>Rent</dt><dd>${inr(u.monthly_rent)} a month</dd></div><div><dt>Deposit</dt><dd>${inr(u.security_deposit)}</dd></div>
    <div><dt>Layout</dt><dd>${u.bedrooms} bed, ${u.bathrooms} bath</dd></div><div><dt>Size</dt><dd>${u.area_sqft} sq ft, floor ${u.floor_no}</dd></div></dl>`;

  if (l) {
    h += `<hr><div><h3>Current lease</h3><div class="row"><div class="who"><b>${esc(l.tenant)}</b><span>${dfmt(l.start_date)} to ${dfmt(l.end_date)}</span></div>
      <span class="amt">${inr(l.monthly_rent)}</span></div></div>
      <div><h3>Recent rent</h3><div class="mini">${d.invoices.map(i => {
        const open = ['PENDING', 'PARTIAL', 'OVERDUE'].includes(i.status);
        if (open) S.inv[i.invoice_id] = { invoice_id: i.invoice_id, tenant: l.tenant, unit_no: u.unit_no, property: u.property, month: i.month, balance: i.balance };
        return `<div class="row"><div class="who"><b>${esc(i.month)}</b>${open ? `<span>${inr2(i.balance)} to pay</span>` : ''}</div>
          <div class="end">${chip(i.status)}${open ? `<button class="btn sm ghost" data-act="pay" data-id="${i.invoice_id}">Pay</button>` : ''}</div></div>`;
      }).join('')}</div></div>
      <div class="btns"><button class="btn danger sm" data-act="endlease" data-lease="${l.lease_id}" data-tenant="${esc(l.tenant)}" data-unit-no="${esc(u.unit_no)}" data-deposit="${l.security_deposit}">End lease</button>
      <button class="btn ghost sm" data-act="statement" data-tenant-id="${l.tenant_id}">Tenant statement</button></div>`;
  } else if (u.status === 'VACANT') {
    h += `<hr><form data-form="lease" data-unit="${u.unit_id}"><h3>Start a lease</h3>
      <label class="field"><span>Tenant</span><select name="tenant_id" required>${st.tenants.map(t =>
        `<option value="${t.tenant_id}">${esc(t.name)}${t.standing === 'FLAGGED' ? ' (flagged)' : ''}${t.active_leases ? ` (${plural(t.active_leases, 'active lease')})` : ''}</option>`).join('')}</select></label>
      <div class="two"><label class="field"><span>Starts</span><input type="date" name="start_date" value="${todayISO()}" required></label>
      <label class="field"><span>Months</span><input type="number" name="months" value="11" min="0" max="60" required></label></div>
      <button class="btn" type="submit">Start lease</button>
      <p class="hint">Try a flagged tenant or a tenant who already holds two leases to watch the trigger refuse.</p></form>`;
  } else {
    h += `<hr><p class="hint">This unit is off the market while repairs are in progress. A trigger will free it when the last repair is completed.</p>`;
  }

  if (d.requests.length) h += `<hr><div><h3>Repairs</h3><div class="mini">${d.requests.map(r => `<div class="row"><div class="who"><b>${esc(r.title)}</b></div><div class="end">${chip(r.status)}</div></div>`).join('')}</div></div>`;
  if (d.history.length) h += `<div><h3>Past tenants</h3><div class="mini">${d.history.map(x => `<div class="row"><div class="who"><b>${esc(x.tenant)}</b><span>${dfmt(x.start_date)} to ${dfmt(x.end_date)}</span></div>${chip(x.status)}</div>`).join('')}</div></div>`;
  h += `<hr><form data-form="rent" data-unit="${u.unit_id}"><h3>Change listed rent</h3><div class="two">
    <input type="number" name="rent" value="${u.monthly_rent}" min="1" step="500" aria-label="New monthly rent" required><button class="btn ghost" type="submit">Update rent</button></div>
    <p class="hint">Running leases keep their rent. A trigger logs the change.</p></form>
    <div class="btns"><button class="btn ghost sm" data-act="raise" data-unit="${u.unit_id}">Report a problem</button></div>`;
  $('#sheet').innerHTML = h;
}

/* ------------------------------------------------------------------ tenants */
function tenantRows() {
  const q = S.tq.trim().toLowerCase();
  const rows = S.tenants.filter(t => !q || (t.name + t.email + (t.home || '')).toLowerCase().includes(q));
  return rows.map(t => `<tr><td><b>${esc(t.name)}</b><span class="sub">${esc(t.email)}</span></td><td>${esc(t.phone)}</td>
    <td>${t.home ? esc(t.home) : '<span class="muted">Not renting</span>'}</td><td>${chip(t.standing)}</td>
    <td class="num" style="${t.owes > 0 ? 'color:var(--bad);font-weight:700' : ''}">${t.owes > 0 ? inr2(t.owes) : '<span class="muted">Nil</span>'}</td>
    <td class="act"><button class="btn sm ghost" data-act="statement" data-tenant-id="${t.tenant_id}">Statement</button></td></tr>`).join('')
    || '<tr><td colspan="6" class="empty">No tenant matches that search.</td></tr>';
}

async function loadTenants() {
  S.tenants = await api('/api/tenants');
  setActions('<button class="btn" data-act="newtenant">Add tenant</button>');
  $('#page-tenants').innerHTML = `<div class="toolbar"><input class="grow" type="search" id="tq" placeholder="Search name, email or home" value="${esc(S.tq)}" aria-label="Search tenants">
    <span class="muted">${plural(S.tenants.length, 'tenant')}, ${S.tenants.filter(t => t.standing === 'FLAGGED').length} flagged</span></div>
    <div class="panel"><div class="tablewrap"><table><thead><tr><th>Tenant</th><th>Phone</th><th>Home</th><th>Standing</th><th class="num">Owes</th><th></th></tr></thead>
    <tbody id="tbody">${tenantRows()}</tbody></table></div></div>`;
}

/* ------------------------------------------------------------------ leases */
async function loadLeases() {
  const rows = await api('/api/leases?status=' + S.leaseFilter);
  setActions('<button class="btn" data-act="newlease">New lease</button>');
  const seg = [['ACTIVE', 'Active'], ['PAST', 'Past'], ['ALL', 'All']].map(([v, l]) => `<button data-act="lfilter" data-v="${v}" aria-pressed="${S.leaseFilter === v}">${l}</button>`).join('');
  $('#page-leases').innerHTML = `<div class="toolbar"><div class="seg" role="group" aria-label="Filter leases">${seg}</div><span class="muted">${plural(rows.length, 'lease')}</span></div>
    <div class="panel"><div class="tablewrap"><table><thead><tr><th>Lease</th><th>Tenant</th><th>Home</th><th>Term</th><th class="num">Rent</th><th class="num">Deposit</th><th>Status</th><th>Settlement</th><th></th></tr></thead><tbody>
    ${rows.map(l => `<tr><td>#${l.lease_id}</td><td><b>${esc(l.tenant)}</b></td><td>${esc(l.property)}<span class="sub">Unit ${esc(l.unit_no)}</span></td>
      <td>${dfmt(l.start_date)}<span class="sub">to ${dfmt(l.end_date)}</span></td><td class="num">${inr(l.monthly_rent)}</td><td class="num">${inr(l.security_deposit)}</td><td>${chip(l.status)}</td>
      <td>${l.refund_amount === null ? '<span class="muted">Open</span>' : l.balance_payable > 0 ? `Tenant owes ${inr(l.balance_payable)}` : `Refunded ${inr(l.refund_amount)}`}</td>
      <td class="act">${l.status === 'ACTIVE' ? `<button class="btn sm danger" data-act="endlease" data-lease="${l.lease_id}" data-tenant="${esc(l.tenant)}" data-unit-no="${esc(l.unit_no)}" data-deposit="${l.security_deposit}">End lease</button>` : ''}</td></tr>`).join('')
      || '<tr><td colspan="9" class="empty">No leases here.</td></tr>'}</tbody></table></div></div>`;
}

/* ------------------------------------------------------------------ rent */
const nextMonth = () => { const d = new Date(); d.setMonth(d.getMonth() + 1, 1); return d.toLocaleDateString('en-CA').slice(0, 7); };

async function loadRent() {
  const d = await api('/api/invoices?filter=' + S.rentFilter);
  d.invoices.forEach(i => S.inv[i.invoice_id] = { invoice_id: i.invoice_id, tenant: i.tenant, unit_no: i.unit_no, property: i.property, month: i.month, balance: i.balance });
  setActions(`<label class="field" style="grid-auto-flow:column;align-items:center;gap:8px"><span>Month</span><input type="month" id="gen-month" value="${nextMonth()}" style="width:auto"></label>
    <button class="btn" data-act="gen">Generate invoices</button><button class="btn ghost" data-act="overdue">Mark overdue</button>`);
  const seg = [['open', 'Open'], ['paid', 'Paid'], ['all', 'All']].map(([v, l]) => `<button data-act="rfilter" data-v="${v}" aria-pressed="${S.rentFilter === v}">${l}</button>`).join('');
  $('#page-rent').innerHTML = `<div class="toolbar"><div class="seg" role="group" aria-label="Filter invoices">${seg}</div><span class="muted">${plural(d.invoices.length, 'invoice')}</span></div>
    <div class="split" style="grid-template-columns:minmax(0,1fr) 330px"><div class="panel"><div class="tablewrap"><table>
    <thead><tr><th>Tenant</th><th>Month</th><th>Due</th><th class="num">Rent</th><th class="num">Late fee</th><th class="num">Paid</th><th class="num">Balance</th><th>Status</th><th></th></tr></thead><tbody>
    ${d.invoices.map(i => `<tr><td><b>${esc(i.tenant)}</b><span class="sub">${esc(i.property)}, ${esc(i.unit_no)}</span></td><td>${esc(i.month)}</td><td>${dfmt(i.due_date)}</td>
      <td class="num">${inr(i.amount_due)}</td><td class="num">${i.late_fee > 0 ? inr(i.late_fee) : ''}</td><td class="num">${i.amount_paid > 0 ? inr(i.amount_paid) : ''}</td>
      <td class="num"><b>${i.balance > 0 ? inr2(i.balance) : ''}</b></td><td>${chip(i.status)}</td>
      <td class="act">${i.balance > 0 && i.status !== 'SETTLED' ? `<button class="btn sm ghost" data-act="pay" data-id="${i.invoice_id}">Record payment</button>` : ''}</td></tr>`).join('')
      || '<tr><td colspan="9" class="empty">No invoices here.</td></tr>'}</tbody></table></div></div>
    <section class="panel"><div class="panel-h"><h2>Recent payments</h2></div><div class="attn">${d.payments.map(p => `<div class="row"><div class="who"><b>${esc(p.tenant)}</b><span>${dfmt(p.paid_on)}, ${esc(human(p.method))}</span></div><span class="amt">${inr(p.amount)}</span></div>`).join('')}</div></section></div>`;
}

/* ------------------------------------------------------------------ repairs board */
async function loadRepairs() {
  const rows = await api('/api/requests');
  S.req = Object.fromEntries(rows.map(r => [r.request_id, r]));
  setActions('<button class="btn" data-act="raise">Report a problem</button>');
  const lane = (st, title) => {
    const items = rows.filter(r => r.status === st);
    return `<section class="lane" aria-label="${title}"><h2>${title}<span>${items.length}</span></h2><div class="cards">${items.map(r => `
      <article class="card ${r.priority} ${st === 'COMPLETED' ? 'done' : ''}"><div style="display:flex;justify-content:space-between;gap:8px;align-items:start"><h3>${esc(r.title)}</h3>${chip(r.priority)}</div>
      <p class="meta">Unit ${esc(r.unit_no)}, ${esc(r.property)}</p>
      <p class="meta">${r.tenant ? 'Reported by ' + esc(r.tenant) : 'Raised by the manager'}, ${st === 'COMPLETED' ? 'done ' + dfmt(r.completed_on) : plural(r.age_days, 'day') + ' ago'}</p>
      <div class="foot"><span class="meta">${r.vendor ? esc(r.vendor) : 'No vendor yet'}${st === 'COMPLETED' ? ', ' + inr(r.cost) : ''}</span>
      ${st === 'OPEN' ? `<button class="btn sm" data-act="startwork" data-id="${r.request_id}">Start work</button>` : ''}
      ${st === 'IN_PROGRESS' ? `<button class="btn sm" data-act="finish" data-id="${r.request_id}">Mark complete</button>` : ''}</div></article>`).join('') || '<p class="empty">Nothing here.</p>'}</div></section>`;
  };
  $('#page-repairs').innerHTML = `<div class="board">${lane('OPEN', 'Open')}${lane('IN_PROGRESS', 'In progress')}${lane('COMPLETED', 'Completed')}</div>`;
}

/* ------------------------------------------------------------------ query lab */
async function loadQueries() {
  if (!S.queries.length) S.queries = await api('/api/queries');
  setActions('<a class="btn ghost" href="/download/queries.sql" download>Download all 10 as .sql</a>');
  $('#page-queries').innerHTML = `<div class="lab"><nav class="panel qlist" aria-label="Queries">${S.queries.map(q => `<button data-act="pickq" data-id="${q.id}">
    <span class="qn">Q${q.id}</span><span class="qt">${esc(q.title)}</span><span class="qs">${q.tables.map(esc).join(', ')}</span></button>`).join('')}</nav>
    <div class="qmain" id="qmain"></div></div>`;
  renderQuery();
}

function renderQuery() {
  const q = S.queries.find(x => x.id === S.q);
  $$('.qlist button').forEach(b => b.setAttribute('aria-current', +b.dataset.id === S.q));
  const r = S.qres[q.id];
  let res = '';
  if (r) {
    if (!r.ok) res = `<div class="verdict bad"><div>Error<small>${esc(r.error)}</small></div></div>`;
    else {
      const s = r.results[0];
      res = `<section class="panel"><div class="resbar"><b>Result</b><span>${esc(r.message)}</span></div>${rawTable(s.columns, s.rows)}</section>`;
      if (r.explain) res += `<section class="panel"><div class="resbar"><b>EXPLAIN</b><span>How MySQL plans to run it</span></div>${rawTable(r.explain.columns, r.explain.rows)}</section>`;
    }
  }
  $('#qmain').innerHTML = `<section class="panel qhead"><div class="qbar"><h2>Q${q.id}. ${esc(q.title)}</h2>
      <div class="qnav"><button class="btn quiet sm" data-act="qprev" ${q.id === 1 ? 'disabled' : ''}>Previous</button><button class="btn quiet sm" data-act="qnext" ${q.id === S.queries.length ? 'disabled' : ''}>Next</button></div></div>
    <p class="ask">${esc(q.question)}</p>
    <div class="tags">${q.tables.map(t => `<span class="tag t">${esc(t)}</span>`).join('')}<span class="tag">${esc(q.concept)}</span></div></section>
    <pre class="code" tabindex="0" aria-label="SQL for query ${q.id}">${sqlHtml(q.sql)}</pre>
    <div class="qbar"><div class="tools" style="display:flex;gap:10px;align-items:center"><button class="btn" data-act="runq" data-id="${q.id}">Run query</button>
      <button class="btn ghost" data-act="copyq" data-id="${q.id}">Copy SQL</button>
      <label><input type="checkbox" id="ex" ${S.explain ? 'checked' : ''}> Include EXPLAIN</label></div><span class="hint">Left and right arrow keys switch queries.</span></div>
    ${res}
    <section class="panel why"><h3>How it works</h3><ol>${q.explain.map(s => `<li>${esc(s)}</li>`).join('')}</ol></section>`;
}

/* ------------------------------------------------------------------ database page */
const TABLE_NOTES = {
  Owners: 'Landlords. One owner has many properties (1:N).',
  Properties: 'Buildings. Belongs to one owner, contains many units (1:N).',
  Units: 'Flats and villas. status is kept in step by triggers: VACANT, OCCUPIED or MAINTENANCE.',
  Tenants: 'People who rent. A trigger creates the profile row for every new tenant.',
  Tenant_Profile: '1:1 with Tenants. The primary key is also the foreign key, so each tenant has exactly one profile. standing becomes FLAGGED through a trigger.',
  Leases: 'The M:N link between Tenants and Units. A tenant can rent many units over time and a unit has many tenants over time.',
  Rent_Invoices: 'One row per lease per month (UNIQUE lease_id + billing_month). amount_paid and status are maintained by triggers.',
  Payments: 'Many payments can settle one invoice (1:N), so part-payments are possible.',
  Lease_Settlements: '1:1 with Leases. lease_id is UNIQUE, so a lease can be settled only once.',
  Vendors: 'Tradespeople who carry out repairs (1:N with requests).',
  Maintenance_Requests: 'Repair requests for a unit, optionally linked to the tenant who reported it and the vendor who fixes it.',
  Audit_Log: 'Written by triggers and procedures. Newest first here.' };

async function loadDatabase() {
  setActions('');
  const tabs = [['tables', 'Tables'], ['code', 'Triggers and procedures'], ['diagram', 'ER diagram'], ['console', 'SQL console']];
  $('#page-database').innerHTML = `<div class="seg" role="group" aria-label="Database views">${tabs.map(([v, l]) => `<button data-act="dbtab" data-v="${v}" aria-pressed="${S.dbTab === v}">${l}</button>`).join('')}</div><div id="dbbody"></div>`;
  await DBTABS[S.dbTab]();
}

const DBTABS = {
  async tables() {
    const list = await api('/api/tables');
    $('#dbbody').innerHTML = `<div class="tabsplit"><nav class="panel sidelist" aria-label="Tables">${list.map(t => `<button data-act="pickt" data-name="${t.name}" aria-current="${t.name === S.dbTable}"><span>${t.name}</span><span class="ct">${t.rows}</span></button>`).join('')}</nav><div id="tview"></div></div>`;
    await DBTABS.tview();
  },
  async tview() {
    const d = await api('/api/table/' + S.dbTable);
    $('#tview').innerHTML = `<section class="panel"><div class="note"><b>${S.dbTable}</b>, ${plural(d.rows.length, 'row')} shown. ${esc(TABLE_NOTES[S.dbTable] || '')}</div>${rawTable(d.columns, d.rows)}</section>`;
  },
  async code() {
    if (!S.code.length) S.code = await api('/api/code');
    const groups = [['trigger', 'Triggers'], ['procedure', 'Procedures'], ['function', 'Functions'], ['view', 'Views']];
    $('#dbbody').innerHTML = `<div class="tabsplit"><nav class="panel sidelist" aria-label="Database code">${groups.map(([t, l]) =>
      `<h3>${l} (${S.code.filter(i => i.type === t).length})</h3>` + S.code.filter(i => i.type === t).map(i => `<button data-act="pickc" data-name="${i.name}" aria-current="${i.name === S.codeSel}"><span>${esc(i.name)}</span></button>`).join('')).join('')}</nav>
      <div id="cview"><p class="panel empty">Pick a trigger, procedure, function or view to read its source.</p></div></div>`;
    if (S.codeSel) await DBTABS.cview();
  },
  async cview() {
    const it = S.code.find(i => i.name === S.codeSel);
    if (!it) return;
    const d = await api(`/api/source/${it.type}/${it.name}`);
    $('#cview').innerHTML = `<section class="panel"><div class="note"><b>${esc(it.name)}</b>${it.type === 'trigger' ? ', ' + esc(it.info) : ''}.<br>${esc(it.note)}</div>
      <pre class="code" style="border-radius:0 0 12px 12px">${sqlHtml(d.source)}</pre></section>`;
  },
  async diagram() {
    $('#dbbody').innerHTML = `<section class="panel diagram"><img src="/static/er_diagram.svg" alt="Entity relationship diagram of the 11 data tables and the audit log"></section>
      <div class="rels" style="margin-top:20px"><div class="panel"><b>1 : 1</b><p>Tenants and Tenant_Profile share the same key. Leases and Lease_Settlements are linked through a UNIQUE foreign key.</p></div>
      <div class="panel"><b>1 : N</b><p>Owners to Properties, Properties to Units, Leases to Rent_Invoices, Rent_Invoices to Payments, Units and Vendors to Maintenance_Requests.</p></div>
      <div class="panel"><b>M : N</b><p>Tenants and Units. The Leases table resolves it: it holds both foreign keys plus the dates, rent and deposit of each tenancy.</p></div></div>`;
  },
  async console() {
    const quick = ['SELECT * FROM v_property_occupancy', 'SHOW TRIGGERS', 'SELECT unit_no, status FROM Units WHERE status <> \'OCCUPIED\'', 'SELECT * FROM Audit_Log ORDER BY log_id DESC LIMIT 10', 'DESCRIBE Leases'];
    $('#dbbody').innerHTML = `<section class="panel console"><label class="field"><span>Type any SELECT, SHOW, DESCRIBE or EXPLAIN statement</span>
      <textarea id="sqlbox" spellcheck="false">${esc(S.consoleSql || quick[0])}</textarea></label>
      <div class="quick">${quick.map((q, i) => `<button class="btn ghost sm" data-act="quick" data-i="${i}">${esc(q.length > 44 ? q.slice(0, 41) + '...' : q)}</button>`).join('')}</div>
      <div><button class="btn" data-act="runsql">Run</button> <span class="hint">Read-only. The database itself refuses to change anything from here.</span></div><div id="cres"></div></section>`;
    S.quick = quick;
  }
};

/* ------------------------------------------------------------------ modals for each action */
async function payModal(id) {
  const i = S.inv[id];
  if (!i) return;
  modal({ title: 'Record a payment', intro: `${esc(i.tenant)}, ${esc(i.month)}, unit ${esc(i.unit_no)}. Balance due <b>${inr2(i.balance)}</b>.`, submit: 'Record payment',
    fields: [{ name: 'amount', label: 'Amount', type: 'number', value: i.balance, step: '0.01', min: 0, required: true, hint: 'Try an amount above the balance to see trg_payment_validate refuse it.' },
      [{ name: 'method', label: 'Method', options: ['UPI', 'CASH', 'CARD', 'BANK_TRANSFER', 'CHEQUE'].map(v => ({ v, l: human(v) })) },
       { name: 'paid_on', label: 'Paid on', type: 'date', value: todayISO() }],
      { name: 'reference', label: 'Reference', placeholder: 'Optional, e.g. UPI ref' }],
    onSubmit: d => perform('/api/payment', { invoice_id: id, ...d }) });
}

async function leaseModal(unitId) {
  const st = await getState();
  modal({ title: 'New lease', intro: 'The procedure starts a transaction. Triggers then check the unit is vacant and the tenant is in good standing.', submit: 'Start lease',
    fields: [{ name: 'unit_id', label: 'Unit', value: unitId, options: st.units.map(u => ({ v: u.unit_id, l: `${u.property}, ${u.unit_no} (${UNIT_LABEL[u.status].toLowerCase()})` })) },
      { name: 'tenant_id', label: 'Tenant', hint: 'Flagged tenants and let units are listed on purpose, so you can show the rejections.',
        options: st.tenants.map(t => ({ v: t.tenant_id, l: `${t.name}${t.standing === 'FLAGGED' ? ' (flagged)' : ''}${t.active_leases ? ` (${plural(t.active_leases, 'active lease')})` : ''}` })) },
      [{ name: 'start_date', label: 'Starts', type: 'date', value: todayISO() }, { name: 'months', label: 'Months', type: 'number', value: 11, min: 0 }]],
    onSubmit: d => perform('/api/lease/new', d) });
}

function endLeaseModal(el) {
  const dep = +el.dataset.deposit;
  modal({ title: 'End lease', danger: true, submit: 'End lease and settle',
    intro: `${esc(el.dataset.tenant)}, unit ${esc(el.dataset.unitNo)}. Security deposit held: <b>${inr(dep)}</b>. Unpaid rent is deducted automatically.`,
    fields: [[{ name: 'damage', label: 'Damage charges', type: 'number', value: 0, min: 0, step: '100' }, { name: 'move_out', label: 'Move-out date', type: 'date', value: todayISO() }],
      { name: 'remarks', label: 'Remarks', placeholder: 'Optional' }],
    onSubmit: d => perform('/api/lease/end', { lease_id: +el.dataset.lease, ...d }) });
}

function tenantModal() {
  modal({ title: 'Add a tenant', intro: 'A trigger will create the matching profile row for you.', submit: 'Add tenant',
    fields: [{ name: 'name', label: 'Full name', required: true }, { name: 'email', label: 'Email', type: 'email', required: true },
      [{ name: 'phone', label: 'Phone', required: true }, { name: 'occupation', label: 'Occupation' }]],
    onSubmit: d => perform('/api/tenant/new', d) });
}

async function raiseModal(unitId) {
  const st = await getState();
  modal({ title: 'Report a problem', submit: 'Raise request',
    fields: [{ name: 'unit_id', label: 'Unit', value: unitId, options: st.units.map(u => ({ v: u.unit_id, l: `${u.property}, ${u.unit_no}` })) },
      { name: 'tenant_id', label: 'Reported by', blank: 'The manager', options: st.tenants.map(t => ({ v: t.tenant_id, l: t.name })) },
      { name: 'title', label: 'What is wrong?', required: true, placeholder: 'e.g. Kitchen tap leaking' },
      { name: 'description', label: 'Details', type: 'textarea' },
      { name: 'priority', label: 'Priority', value: 'MEDIUM', options: ['LOW', 'MEDIUM', 'HIGH', 'URGENT'].map(v => ({ v, l: human(v) })) }],
    onSubmit: d => perform('/api/request/new', d) });
}

async function startWorkModal(id) {
  const st = await getState(), r = S.req[id];
  modal({ title: 'Start work', intro: `${esc(r.title)}, unit ${esc(r.unit_no)}. A vendor must be assigned first. If the unit is empty, a trigger takes it off the market.`, submit: 'Start work',
    fields: [{ name: 'vendor_id', label: 'Vendor', blank: 'Choose a vendor (leave empty to see the trigger refuse)', options: st.vendors.map(v => ({ v: v.vendor_id, l: `${v.name}, ${human(v.trade)}, rated ${v.rating}` })) }],
    onSubmit: d => perform('/api/request/update', { request_id: id, status: 'IN_PROGRESS', vendor_id: d.vendor_id }) });
}

function finishModal(id) {
  const r = S.req[id];
  modal({ title: 'Mark complete', intro: `${esc(r.title)}, unit ${esc(r.unit_no)}, with ${esc(r.vendor || 'no vendor')}.`, submit: 'Mark complete',
    fields: [{ name: 'cost', label: 'Repair cost', type: 'number', value: 0, min: 0, step: '50', required: true }],
    onSubmit: d => perform('/api/request/update', { request_id: id, status: 'COMPLETED', cost: d.cost }) });
}

/* ------------------------------------------------------------------ click + form routing */
const ACT = {
  go: el => go(el.dataset.go),
  insp: () => insp.classList.contains('open') ? closeInsp() : openInsp(),
  'insp-close': closeInsp,
  unit: el => { S.unit = +el.dataset.unit; S.page === 'buildings' ? loadSheet(S.unit) : go('buildings'); },
  pay: el => payModal(+el.dataset.id),
  newlease: () => leaseModal(),
  endlease: el => endLeaseModal(el),
  newtenant: tenantModal,
  raise: el => raiseModal(el.dataset.unit),
  startwork: el => startWorkModal(+el.dataset.id),
  finish: el => finishModal(+el.dataset.id),
  statement: el => perform('/api/report/tenant', { tenant_id: +el.dataset.tenantId }),
  propreport: () => perform('/api/report/property', { property_id: +$('#prop-sel').value }),
  lfilter: el => { S.leaseFilter = el.dataset.v; loadLeases(); },
  rfilter: el => { S.rentFilter = el.dataset.v; loadRent(); },
  gen: () => perform('/api/invoices/generate', { month: $('#gen-month').value }),
  overdue: () => perform('/api/overdue', {}),
  pickq: el => { S.q = +el.dataset.id; renderQuery(); },
  qprev: () => { if (S.q > 1) { S.q--; renderQuery(); } },
  qnext: () => { if (S.q < S.queries.length) { S.q++; renderQuery(); } },
  runq: async el => {
    S.explain = $('#ex').checked;
    el.disabled = true;
    S.qres[S.q] = await api('/api/query/' + el.dataset.id, { explain: S.explain });
    renderQuery();
  },
  copyq: async el => { try { await navigator.clipboard.writeText(S.queries.find(q => q.id === +el.dataset.id).sql); toast('SQL copied'); } catch (e) { toast('Copy is blocked by the browser', true); } },
  dbtab: el => { S.dbTab = el.dataset.v; loadDatabase(); },
  pickt: el => { S.dbTable = el.dataset.name; $$('.sidelist button').forEach(b => b.setAttribute('aria-current', b === el)); DBTABS.tview(); },
  pickc: el => { S.codeSel = el.dataset.name; $$('.sidelist button').forEach(b => b.setAttribute('aria-current', b === el)); DBTABS.cview(); },
  quick: el => { $('#sqlbox').value = S.quick[+el.dataset.i]; ACT.runsql(); },
  runsql: async () => {
    S.consoleSql = $('#sqlbox').value;
    const r = await api('/api/console', { sql: S.consoleSql });
    $('#cres').innerHTML = r.ok ? `<div class="panel" style="margin-top:6px"><div class="resbar"><b>Result</b><span>${esc(r.message)}</span></div>${rawTable(r.results[0].columns, r.results[0].rows)}</div>`
      : `<div class="verdict bad" style="margin-top:6px"><div>Error<small>${esc(r.error)}</small></div></div>`;
  }
};

document.addEventListener('click', e => {
  const el = e.target.closest('[data-act]');
  if (!el || !ACT[el.dataset.act]) return;
  e.preventDefault();
  ACT[el.dataset.act](el);
});

const FORMS = {
  lease: f => perform('/api/lease/new', { unit_id: +f.dataset.unit, ...Object.fromEntries(new FormData(f)) }),
  rent: f => perform('/api/unit/rent', { unit_id: +f.dataset.unit, rent: new FormData(f).get('rent') })
};
document.addEventListener('submit', e => {
  const f = e.target.closest('[data-form]');
  if (!f) return;
  e.preventDefault();
  FORMS[f.dataset.form](f);
});
document.addEventListener('input', e => { if (e.target.id === 'tq') { S.tq = e.target.value; $('#tbody').innerHTML = tenantRows(); } });
document.addEventListener('keydown', e => {
  if (e.key === 'Escape' && insp.classList.contains('open') && !$('#dlg').open) closeInsp();
  if (S.page === 'queries' && !/INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName)) {
    if (e.key === 'ArrowRight') ACT.qnext();
    if (e.key === 'ArrowLeft') ACT.qprev();
  }
});
$('#watch').checked = S.watch;
$('#watch').addEventListener('change', e => { S.watch = e.target.checked; localStorage.setItem('kn-watch', S.watch ? '1' : '0'); });

/* ------------------------------------------------------------------ router */
const PAGES = {
  overview:  { title: 'Overview',   sub: () => new Date().toLocaleDateString('en-IN', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' }), load: loadOverview },
  buildings: { title: 'Buildings',  sub: 'Every window is a unit. Pick one to see its lease, rent and repairs.', load: loadBuildings },
  tenants:   { title: 'Tenants',    sub: 'People who rent or want to rent, with their rent standing.', load: loadTenants },
  leases:    { title: 'Leases',     sub: 'The agreements that connect tenants to units.', load: loadLeases },
  rent:      { title: 'Rent',       sub: 'Invoices, payments and what is still owed.', load: loadRent },
  repairs:   { title: 'Repairs',    sub: 'Requests move from open, to in progress, to completed.', load: loadRepairs },
  queries:   { title: 'Query lab',  sub: 'The ten SQL queries of the project. Run each one and read how it works.', load: loadQueries },
  database:  { title: 'Database',   sub: 'Tables, triggers, procedures and the ER diagram behind everything.', load: loadDatabase }
};

async function go(page) {
  if (!PAGES[page]) page = 'overview';
  S.page = page;
  $('#toast').classList.remove('show');
  if (location.hash !== '#' + page) history.replaceState(null, '', '#' + page);
  $$('#nav button').forEach(b => b.dataset.go === page ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current'));
  $$('.page').forEach(p => { p.hidden = p.id !== 'page-' + page; });
  const P = PAGES[page];
  $('#h-title').textContent = P.title;
  $('#h-sub').textContent = typeof P.sub === 'function' ? P.sub() : P.sub;
  setActions('');
  document.title = `${P.title} | KeyNest`;
  try { await P.load(); }
  catch (e) { $('#page-' + page).innerHTML = `<p class="panel empty">Could not load this page. Is MySQL running and has setup_db.py been run?<br><small>${esc(e.message)}</small></p>`; }
}

window.addEventListener('hashchange', () => { const p = location.hash.slice(1); if (p !== S.page) go(p); });
go(location.hash.slice(1) || 'overview');
})();
