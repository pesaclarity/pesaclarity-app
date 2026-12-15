// Mockup 23 (Posting gaps in Books and on the invoice), drafted 2026-12-15
// for owner approval: where ConsultingJournal.gaps() items appear and what
// each offers. Synthetic data.
const { page, render } = require('./mockkit');

const A = `<div class="title">Books</div><div class="sub">Sample Consulting · Oct–Nov 2026</div>
<div class="card new warn"><div class="cap">Not in the Books yet · 4</div>
<div class="note" style="padding-top:8px">These are left out until you give what is missing. Totals below leave them out; nothing is guessed.</div>
<div class="row"><div><div class="lbl">INV-2026-001 · withholding</div><div class="det">EUR 66.00 kept back, no KES certificate amount yet</div></div><span class="chip">Add amount</span></div>
<div class="row"><div><div class="lbl">INV-2026-002 · payment in USD</div><div class="det">A third currency with no confirmed rate to KES</div></div><span class="chip">Confirm rate</span></div>
<div class="row"><div><div class="lbl">Client credit · Northwind Sample</div><div class="det">EUR 120.00 with no confirmed KES value</div></div><span class="chip">Set KES value</span></div>
<div class="row"><div><div class="lbl">Lakeside Cloud · supplier payment</div><div class="det">USD 116.00 paid, no rate to KES on the payment</div></div><span class="chip">Add rate</span></div></div>
<div class="card new"><div class="cap">To resolve · 1</div>
<div class="row"><div><div class="lbl">Recoverable from clients</div><div class="det">Meridian Docs: paid KES 19,008.15, recovered KES 20,560.82. The KES 1,552.67 stays here until you decide.</div></div><span class="chip">Review</span></div></div>
<div class="card"><div class="row"><div class="lbl">Profit so far</div><div class="val">EUR 1,320.00</div></div>
<div class="row"><div class="det">Leaves out 4 items above</div><span class="chip verify">Partial</span></div></div>`;

const B = `<div class="title">INV-2026-001</div><div class="sub">Northwind Sample GmbH · EUR 1,569.39</div>
<div class="card"><div class="row"><div class="lbl">Paid 20 Nov</div><div class="val">EUR 1,503.39</div></div>
<div class="row"><div class="lbl">Tax withheld</div><div class="val">EUR 66.00</div></div></div>
<div class="card new warn"><div class="cap">Books need one thing</div>
<div class="note" style="padding-top:8px">The withholding is still owed in the Books: it needs the KES amount on the certificate.</div>
<div class="field"><div class="k">KES on the certificate</div><div class="input">KES 9,724.44</div></div>
<div class="note" style="padding-top:0">From the KRA certificate, not worked out by the app.</div>
<div style="padding:0 24px 16px"><span class="btn primary">Save amount</span><span class="btn secondary">Not received yet</span></div></div>
<div class="card"><div class="row"><div class="lbl">Package</div><span class="chip">Export PDF</span></div></div>`;

const C = `<div class="title" style="opacity:.35">Books</div><div style="height:20px"></div>
<div class="sheet"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Recoverable difference</div>
<div class="field"><div class="k">Meridian Docs · on behalf</div><div class="v">USD 147.35</div></div>
<div class="field"><div class="k">Paid</div><div class="v">KES 19,008.15 · 20 Oct at the payment's rate</div></div>
<div class="field"><div class="k">Recovered on INV-2026-001</div><div class="v">EUR 139.54 · KES 20,560.82 at 147.34</div></div>
<div class="field"><div class="k">Difference</div><div class="v">KES 1,552.67 more recovered than paid</div></div>
<div class="note">The app does not call this FX or income. It stays on Recoverable from clients until you choose; any choice is a dated entry with your reason, and can be undone.</div>
<div style="padding:0 24px"><span class="btn secondary">Ask my accountant (copy details)</span><span class="btn secondary">Leave it for now</span></div>
<div class="note" style="padding-top:0"><span class="chip verify">Needs a decision</span> Posting it as FX or as a charge is not offered until the owner approves a policy (doc 18 §8, policy 3).</div></div>`;

render(page({
  title: 'Posting gaps',
  lead: 'Drafted 2026-12-15 for approval: where items from <code>ConsultingJournal.gaps()</code> appear (Books and the affected invoice) and what each offers. Each action opens a flow that already exists or fills a column that already exists; nothing is guessed. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Books: not in the Books yet', body: A }, { label: 'B · On the affected invoice', body: B }, { label: 'C · A difference to resolve', body: C }],
  foot: 'Gap → place → action. Withholding without a KES certificate amount (invoice) → Books and the invoice → Add amount (the existing certificate amount on the withholding). Payment in a third currency with no rate (invoice) → Books and the invoice → Confirm rate (the existing rate confirmation). Client credit with no KES value (no invoice) → Books and the client → Set KES value. Supplier payment with no rate (no invoice) → Books and the expense → Add rate (transactions.fx_rate_micros, the payment\'s own rate). Paid vs recovered difference (no invoice, names the expense) → Books "To resolve" → Review sheet with no posting action until a policy is approved. Figures that leave gaps out are marked Partial. No schema change. No app UI built until approved.',
}), '23-posting-gaps.png');
