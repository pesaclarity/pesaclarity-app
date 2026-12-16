// Experience mockup 02: Consulting Home and Add menu. Synthetic data.
const { page, render } = require('../mockkit');
const tabs = `<div class="card"><div class="row" style="justify-content:space-around;font-size:20px"><b>Home</b><span>Clients</span><span>Work</span><span>Invoices</span><span>More</span></div></div>`;
const A = `<div class="title">Home</div><div class="sub">Njeri Consulting · Wed 16 Dec</div>
<div class="card new"><div class="cap">Outstanding</div>
<div class="row"><span class="lbl">EUR</span><span class="val">EUR 2,889.39 <span class="det red">1 overdue</span></span></div>
<div class="row"><span class="lbl">KES</span><span class="val">KES 145,000.00</span></div></div>
<div class="card new"><div class="cap">Received this month</div>
<div class="row"><span class="lbl">EUR</span><span class="val green">EUR 1,000.00</span></div><div class="row"><span class="lbl">KES</span><span class="val green">KES 60,000.00</span></div></div>
<div class="card new"><div class="cap">Unbilled work</div>
<div class="row"><div><div class="lbl">Acme Ltd · Dec</div><div class="det">64 h · EUR 3,840.00</div></div><span class="chip">Invoice</span></div>
<div class="row"><div><div class="lbl">Bluebird NGO</div><div class="det">2 days · KES 40,000.00</div></div><span class="chip">Invoice</span></div></div>
<div class="card"><div class="cap">Active engagements · 3</div><div class="row"><div><div class="lbl">Acme data audit</div><div class="det">62% of budget · day rate</div></div></div></div>${tabs}`;
const B = `<div class="title" style="opacity:.35">Home</div><div style="height:20px"></div>
<div class="sheet new"><div class="grab"></div><div class="title" style="font-size:32px;padding:0 24px">Add</div>
${['Log time','New client','New engagement or contract','Create invoice','Record expense','Add milestone','New vendor','Record payment'].map(x=>`<div class="row"><span class="lbl">${x}</span><span>›</span></div>`).join('')}
<div class="cap">More ways to record</div><div class="row"><span class="det">Add a transaction · Pay yourself · Import</span></div></div>`;
const C = `<div class="title">Add (by space)</div>
<div class="card"><div class="row"><div><div class="lbl">Personal</div><div class="det">Add or import (unchanged)</div></div></div>
<div class="row"><div><div class="lbl">Retail / products</div><div class="det">Sell → amount pad (unchanged)</div></div></div>
<div class="row"><div><div class="lbl">Consulting</div><div class="det">Sheet B. Never the POS amount screen.</div></div><span class="chip ok">New</span></div></div>
<div class="note">Today Consulting opens Sell because MainAddButton checks only SpaceKind.business (add_menu.dart:91, :116).</div>`;
render(page({
  title: 'Consulting Home and Add',
  lead: 'Home leads with money owed and received, per currency, then unbilled work and active engagements. Add offers consulting actions first. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Consulting Home', body: A }, { label: 'B · Add menu', body: B }, { label: 'C · Add per space', body: C }],
  foot: 'Reuses ConsultingHomeScreen data (receivables per currency, WHT). No cross-currency totals unless a conversion basis is chosen. No schema change.',
}), '../experience/mockups/02-consulting-home-add.png');
