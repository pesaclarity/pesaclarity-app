// Experience mockup 05: Vendors. Synthetic data.
const { page, render } = require('../mockkit');
const A = `<div class="title">Vendors</div><div class="sub">More › Vendors</div><div class="input">Search vendors</div><div style="height:12px"></div>
<div class="card new">
<div class="row"><div><div class="lbl">CloudHost Inc</div><div class="det">Cloud · USD · 12 expenses 2026</div></div><span class="val">USD 540.00</span></div>
<div class="row"><div><div class="lbl">DocSuite</div><div class="det">Software subscription · monthly</div></div><span class="val">USD 180.00</span></div>
<div class="row"><div><div class="lbl">J. Otieno (subcontractor)</div><div class="det">KES · 2 payments</div></div><span class="val">KES 90,000.00</span></div></div>
<div class="row"><span class="det">Show archived</span><span class="chip">Import</span></div><span class="btn primary">New vendor</span>`;
const B = `<div class="title">CloudHost Inc</div><div class="sub">Cloud services · USD</div>
<div class="card"><div class="field"><div class="k">Website · Email</div><div class="v">cloudhost.example · billing@cloudhost.example</div></div><div class="field"><div class="k">KRA PIN</div><div class="v">—</div></div></div>
<div class="card"><div class="cap">Expenses</div><div class="row"><div><div class="lbl">Nov hosting</div><div class="det">Recharged to Acme · INV-2026-047</div></div><span class="val">USD 45.00</span></div>
<div class="row"><div><div class="lbl">Dec hosting</div><div class="det">Not recharged</div></div><span class="val">USD 45.00</span></div></div>
<div class="row"><span class="chip">Edit</span><span class="chip">Archive</span></div>`;
const C = `<div class="title" style="opacity:.35">Expense</div><div style="height:20px"></div>
<div class="sheet"><div class="grab"></div><div class="title" style="font-size:32px;padding:0 24px">Record expense</div>
<div class="field new"><div class="k">Vendor (optional)</div><div class="input">CloudHost Inc ▾</div></div>
<div class="field"><div class="k">Supplier as written</div><div class="input">CLOUDHOST INC</div></div>
<div class="field"><div class="k">Amount</div><div class="input">USD 45.00</div></div>
<div class="note">Picking a vendor fills the supplier text; old expenses keep what was written.</div></div>`;
render(page({
  title: 'Vendors',
  lead: 'Optional vendor records for subscriptions, cloud, subcontractors and other costs, linked from expenses. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Vendors list', body: A }, { label: 'B · Vendor', body: B }, { label: 'C · Link from expense', body: C }],
  foot: 'Needs V1: vendors table and reimbursable_expenses.vendor_id (nullable) — owner approval. Supplier text kept unchanged.',
}), '../experience/mockups/05-vendors.png');
