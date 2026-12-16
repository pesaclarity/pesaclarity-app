// Experience mockup 07: invoices list and filters. Synthetic data.
const { page, render } = require('../mockkit');
const A = `<div class="title">Invoices</div>
<div class="card new"><div class="row" style="flex-wrap:wrap;gap:8px"><span class="chip ok">All</span><span class="chip">Draft</span><span class="chip">Issued</span><span class="chip">Part paid</span><span class="chip">Overdue</span><span class="chip">Paid</span></div>
<div class="row"><span class="chip">Client: Any ▾</span><span class="chip">EUR ▾</span><span class="chip">2026 ▾</span></div></div>
<div class="card"><div class="cap">Outstanding · EUR</div><div class="row"><span class="lbl">3 invoices</span><span class="val">EUR 2,889.39</span></div></div>
<div class="card">
<div class="row"><div><div class="lbl">INV-2026-047 · Acme</div><div class="det">Due 30 Nov · EUR 569.39 left</div></div><span class="chip red">Overdue</span></div>
<div class="row"><div><div class="lbl">INV-2026-052 · Acme</div><div class="det">Due 15 Jan</div></div><span class="chip">Issued</span></div>
<div class="row"><div><div class="lbl">Draft · Bluebird</div><div class="det">No number yet</div></div><span class="chip">Draft</span></div></div>`;
const B = `<div class="title" style="opacity:.35">Invoices</div><div style="height:20px"></div>
<div class="sheet new"><div class="grab"></div><div class="title" style="font-size:32px;padding:0 24px">Filter</div>
<div class="field"><div class="k">Client</div><div class="input">Acme Ltd</div></div>
<div class="field"><div class="k">Currency</div><div class="input">EUR</div></div>
<div class="field"><div class="k">Issued between</div><div class="input">1 Oct – 31 Dec 2026</div></div>
<div class="field"><div class="k">Search</div><div class="input">number, client or line</div></div>
<div style="padding:0 24px"><span class="btn primary">Show 4 invoices</span><span class="btn secondary">Clear</span></div></div>`;
render(page({
  title: 'Invoices list and filters',
  lead: 'The Consulting Invoices tab opens the existing billing engine list, with status chips plus client, currency, period and search. Totals stay per currency. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · List', body: A }, { label: 'B · Filter sheet', body: B }],
  foot: 'ConsultingInvoicesScreen with derived status (mockup 16). Engine, FX snapshots, packages and payment reconciliation unchanged. No schema change.',
}), '../experience/mockups/07-invoices.png');
