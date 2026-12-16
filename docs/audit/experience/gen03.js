// Experience mockup 03: Clients list and client workspace. Synthetic data.
const { page, render } = require('../mockkit');
const A = `<div class="title">Clients</div><div class="input">Search clients</div><div style="height:12px"></div>
<div class="card new">
<div class="row"><div><div class="lbl">Acme Ltd</div><div class="det">2 engagements · EUR 1,569.39 due</div></div><span class="chip red">Overdue</span></div>
<div class="row"><div><div class="lbl">Bluebird NGO</div><div class="det">1 engagement · nothing due</div></div></div>
<div class="row"><div><div class="lbl">Kito Labs</div><div class="det">No work yet</div></div><span class="chip">New</span></div></div>
<div class="row"><span class="det">Show archived (2)</span><span class="chip">Import</span></div>
<span class="btn primary">New client</span>`;
const B = `<div class="title" style="opacity:.35">Clients</div><div style="height:20px"></div>
<div class="sheet new"><div class="grab"></div><div class="title" style="font-size:32px;padding:0 24px">New client</div>
<div class="field"><div class="k">Name</div><div class="input">Kito Labs</div></div>
<div class="field"><div class="k">KRA PIN (optional)</div><div class="input">P000000000X</div></div>
<div class="field"><div class="k">Email · Phone</div><div class="input">billing@kito.example</div></div>
<div class="field"><div class="k">Currency · Due days</div><div class="input">USD · 30</div></div>
<div class="field"><div class="k">Withholds tax</div><div class="input">No</div></div>
<div style="padding:0 24px"><span class="btn primary">Save client</span></div></div>`;
const C = `<div class="title">Acme Ltd</div><div class="sub">KRA PIN P051234567Q · EUR · 30 days</div>
<div class="card"><div class="row" style="font-size:20px;gap:8px"><span class="chip ok">Overview</span><span class="chip">Work</span><span class="chip">Invoices</span><span class="chip">Expenses</span><span class="chip">Docs</span></div></div>
<div class="card"><div class="cap">Balance</div><div class="row"><span class="lbl">EUR</span><span class="val">EUR 1,569.39</span></div></div>
<div class="card"><div class="cap">Engagements</div><div class="row"><div><div class="lbl">Data audit</div><div class="det">Day rate EUR 480 · 2 projects · 3 milestones</div></div></div></div>
<div class="card"><div class="cap">Unbilled</div><div class="row"><span class="lbl">64 h time · 1 expense</span><span class="val">EUR 4,089.39</span></div></div>
<div class="card new"><div class="cap">Profitability · 2026</div><div class="row"><span class="lbl">Invoiced − attributable costs</span><span class="val green">EUR 9,120.00</span></div></div>
<div class="row"><span class="chip">Edit</span><span class="chip">Archive</span></div>`;
render(page({
  title: 'Clients and client workspace',
  lead: 'Clients can be created, searched, edited and archived directly; no sale or invoice needed. The workspace groups everything about one canonical client. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Clients tab', body: A }, { label: 'B · New client', body: B }, { label: 'C · Client workspace', body: C }],
  foot: 'Uses clients (archived_at exists), ConsultingBillingRepository.addClient, merges and clientWorkspaceProvider. No schema change.',
}), '../experience/mockups/03-clients.png');
