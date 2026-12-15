// Mockup 09 (Tax centre), revised 2026-12-15 for owner approval: adds
// "Mark filed" and "Create instalments" (D, E). The return and VAT due
// dates stay "Verify with KRA" (owner decision 2026-12-15). Synthetic data.
const { page, render } = require('./mockkit');

const A = `<div class="title">Tax</div><div class="sub">Year of income 2026 · KES</div>
<div class="card new"><div class="cap">Coming up</div>
<div class="row"><div><div class="lbl">VAT? Not registered</div><div class="det">Turnover KES 4.1M — threshold KES 5M</div></div><span class="chip verify">Watch</span></div>
<div class="row"><div><div class="lbl">Income tax return</div><div class="det">Due date: Verify with KRA</div></div><span class="chip verify">Verify</span></div></div>
<div class="card new"><div class="cap">Income tax 2026</div>
<div class="row"><div><div class="lbl">Estimated tax</div><div class="det">on consulting + salary</div></div><div class="val">KES 612,400</div></div>
<div class="row"><div><div class="lbl">PAYE already taken</div><div class="det">by employer</div></div><div class="val">−318,000</div></div>
<div class="row"><div><div class="lbl">WHT credits</div><div class="det">8 with certificate</div></div><div class="val">−96,300</div></div>
<div class="row"><div><div class="lbl">Income in EUR</div><div class="det">2 receipts need a KES rate; not counted yet</div></div><div class="val amber">EUR 1,569.39</div></div>
<div class="row"><div class="lbl"><b>Estimated to pay</b></div><div class="val">KES 198,100</div></div></div>`;

const B = `<div class="title">Obligations</div><div class="sub">Kept with the tax pack they used</div>
<div class="card new">
<div class="row"><div><div class="lbl">Instalment tax · Dec</div><div class="det">20 Dec · tax pack 2026.12</div></div><div class="val red">KES 49,500 owed</div></div>
<div class="row"><div><div class="lbl">Instalment tax · Sep</div><div class="det">paid 18 Sep</div></div><div class="val green">Paid</div></div>
<div class="row"><div><div class="lbl">Return 2025</div><div class="det">filed 22 Jun · marked by you</div></div><div class="val green">Filed</div></div>
<div class="row"><div><div class="lbl">Turnover Tax · Nov</div><div class="det">paid 18 Dec · not filed yet</div></div><span class="chip">Mark filed</span></div></div>
<div class="card new"><div class="note" style="padding-bottom:4px">No instalments kept for 2027 yet. Estimated 2027 tax is above KES 40,000.</div>
<div style="padding:0 24px 16px"><span class="btn secondary">Create instalments</span></div></div>
<div class="card"><div style="padding:8px 24px"><span class="btn primary">Mark Dec instalment paid</span></div></div>`;

const D = `<div class="title" style="opacity:.35">Obligations</div><div style="height:220px"></div>
<div class="sheet new"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Mark Turnover Tax Nov filed</div>
<div class="field"><div class="k">Filed on</div><div class="input">18 Dec 2026</div></div>
<div class="field"><div class="k">KRA acknowledgement number (optional)</div><div class="input">e.g. KRA2026…</div></div>
<div class="field"><div class="k">Proof (optional)</div><div class="input">Attach PDF or photo</div></div>
<div class="note">What this does: records that you filed. It does not pay the obligation or change any amount. You can undo it; the undo is kept in the history.</div>
<div style="padding:0 24px"><span class="btn primary">Mark filed</span><span class="btn secondary">Cancel</span></div></div>`;

const E = `<div class="title" style="opacity:.35">Obligations</div><div style="height:40px"></div>
<div class="sheet new"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Create 2027 instalments</div>
<div class="note" style="padding-top:4px">From your 2027 estimate of KES 480,000 with tax pack 2026.12. Equal shares; the last takes the remainder.</div>
<div class="card" style="margin:0 24px;border:1px solid #e6e6e6">
<div class="row"><div><div class="lbl">20 Apr 2027</div></div><div class="val">KES 120,000</div></div>
<div class="row"><div><div class="lbl">20 Jun 2027</div></div><div class="val">KES 120,000</div></div>
<div class="row"><div><div class="lbl">20 Sep 2027</div></div><div class="val">KES 120,000</div></div>
<div class="row"><div><div class="lbl">20 Dec 2027</div></div><div class="val">KES 120,000</div></div></div>
<div class="row" style="border:none"><div class="det">Instalment dates: 20th of 4th, 6th, 9th, 12th month</div><span class="chip verify">Verify</span></div>
<div class="note">Kept amounts never change when the estimate or the pack changes; a new pack offers an explicit amendment with a reason.</div>
<div style="padding:0 24px"><span class="btn primary">Create 4 instalments</span><span class="btn secondary">Cancel</span></div></div>`;

const C = `<div class="title">What we assumed</div><div class="sub">Check these with KRA</div>
<div class="card new"><div class="cap">To verify with KRA</div>
<div class="row"><div><div class="lbl">Turnover Tax (TOT)</div><div class="det">Not used: TOT does not cover professional or consultancy income</div></div><span class="chip verify">Verify</span></div>
<div class="row"><div><div class="lbl">WHT on your fees</div><div class="det">5% (resident, professional fees)</div></div><span class="chip verify">Verify</span></div>
<div class="row"><div><div class="lbl">VAT and return due dates</div><div class="det">Not in a source we hold; not kept as obligations</div></div><span class="chip verify">Verify</span></div>
<div class="row"><div><div class="lbl">Foreign income</div><div class="det">KES at the rate you enter or confirm, per receipt</div></div><span class="chip verify">Verify</span></div></div>
<div class="card"><div class="note">This is an estimate to plan with, not tax advice. Rules change; your accountant or KRA has the final word.</div></div>`;

render(page({
  title: 'Tax centre',
  lead: 'Revised 2026-12-15 for approval: <b>Mark filed</b> (D) and <b>Create instalments</b> (E) added; the return and VAT due dates show "Verify with KRA" instead of a date (owner decision), and EUR income without a KES rate is shown apart. All amounts in KES. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [
    { label: 'A · This year', body: A },
    { label: 'B · By period', body: B },
    { label: 'C · Assumptions', body: C },
    { label: 'D · Mark filed', body: D },
    { label: 'E · Create instalments', body: E },
  ],
  foot: 'Depends on: tax_obligations (kind, period, due_on, amount_minor, pack_version, filed_at), tax_payment_allocations, transactions.tax_kes_* (schema 84). Mark filed sets filed_at only (no amount change). Create instalments keeps one row per date from the instalment rule; VAT and income return obligations are never kept while their dates are unsourced. No app UI is built for D or E until approved.',
}), '09-tax-centre.png');
