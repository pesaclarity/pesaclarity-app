// Mockup 20 (Create an engagement), drafted 2026-12-15 for owner approval.
// Fields follow engagements, contract_projects, billing_rates and
// retainer_schedules. Synthetic data.
const { page, render } = require('./mockkit');
const f = (k, v) => `<div class="field"><div class="k">${k}</div><div class="input">${v}</div></div>`;

const A = `<div class="title">New engagement</div><div class="sub">Step 1 of 2 · Client and terms</div>
<div class="card new">${f('Client', 'Acme Advisory Ltd ▾')}${f('Engagement name', 'Q4 advisory')}
${f('Currency', 'EUR ▾')}${f('Quote or budget', 'EUR 4,800.00')}
${f('Payment due', '15 days after issue')}${f('Client withholds tax', 'No ▾')}${f('Retention held back', 'None')}</div>
<div class="card"><div class="note">The client record is shared: this engagement is added to it, nothing is copied.</div></div>
<span class="btn primary">Next: projects and rate</span>`;

const B = `<div class="title">New engagement</div><div class="sub">Step 2 of 2 · Projects and rate</div>
<div class="card new"><div class="cap">Billing basis</div>
<div class="row"><span class="chip ok">Day rate</span><span class="chip">Hourly</span><span class="chip">Retainer</span><span class="chip">Fixed</span></div>
${f('Day rate', 'EUR 60.00 a day')}${f('Hours in a day', '8 h (4 h = 0.5 day)')}${f('Rate from', '1 Oct 2026')}</div>
<div class="card new"><div class="cap">Projects</div>
<div class="row"><div class="lbl">Advisory</div><span class="chip">Engagement rate</span></div>
<div class="row"><div class="lbl">Data review</div><span class="chip">Engagement rate</span></div>
<div class="row"><div class="lbl">Reporting</div><span class="chip">EUR 70 / day</span></div>
<div class="row"><div class="lbl red">+ Add project</div></div></div>
<span class="btn primary">Create engagement</span>`;

const C = `<div class="title">Retainer (optional)</div><div class="sub">Shown when Retainer is the basis or turned on</div>
<div class="card new"><div class="row"><div><div class="lbl">Monthly retainer</div><div class="det">Drafts 3 days before each month; you press Issue</div></div><span class="chip ok">On</span></div>
${f('Amount a month', 'EUR 1,200.00')}${f('First month', 'Jan 2027')}${f('Months', '6 (to Jun 2027)')}</div>
<div class="card new"><div class="cap">Schedule preview</div>
<div class="row"><div class="lbl">Jan 2027</div><div class="val">EUR 1,200.00</div></div>
<div class="row"><div class="lbl">Feb 2027</div><div class="val">EUR 1,200.00</div></div>
<div class="row"><div class="lbl">… Jun 2027</div><div class="val">EUR 1,200.00</div></div></div>
<div class="card"><div class="note">Rates are yours to set. Changing a rate later starts a new rate from its date; issued invoices keep theirs.</div></div>`;

render(page({
  title: 'Create an engagement',
  lead: 'Drafted 2026-12-15 for approval: client, projects, currency, day or hourly rate, billing basis and an optional retainer, using the fields the engagement model already has. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Client and terms', body: A }, { label: 'B · Projects and rate', body: B }, { label: 'C · Optional retainer', body: C }],
  foot: 'Depends on (no schema change): engagements (client_id, name, currency, quote_minor, due_days, withholding_rate, retention, retention_days), contract_projects (name, rate_minor, currency), billing_rates (unit day|hour|retainer|fixed, amount_minor, currency, minutes_per_day, effective_from), retainer_schedules (period, amount_minor, currency). No app UI built until approved.',
}), '20-create-engagement.png');
