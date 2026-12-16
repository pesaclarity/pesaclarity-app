// Intelligence mockup 09: Transaction classification. Synthetic data.
const { page, render } = require('../mockkit');
const f = (k, v) => `<div class="field"><div class="k">${k}</div><div class="v">${v}</div></div>`;
const A = `<div class="title">KPLC prepaid</div><div class="sub">Paybill 888880 · 14 Dec 09:12</div>
<div class="card">${f('Amount', 'KES 3,200')}${f('Transaction cost', 'KES 34 · financial cost')}${f('Category', 'Housing › Electricity')}${f('Treatment', 'Spending (from how money moved)')}</div>
<div class="card new">${f('Priority', 'Basic · from category')}${f('Leakage', 'Part: Late fee KES 200 · confirmed')}</div>`;
const B = `<div class="title">Split parts</div><div class="card new">
<div class="row"><div><div class="lbl">Electricity</div><div class="det">Basic</div></div><span class="val">KES 3,000</span></div>
<div class="row"><div><div class="lbl">Late fee</div><div class="det">Penalty · leakage confirmed</div></div><span class="val">KES 200</span></div>
<div class="row"><div class="lbl">Total</div><span class="val">KES 3,200</span></div></div>
<div class="note">Parts must add up to the amount. Nothing is split unless you enter it.</div>`;
const C = `<div class="sheet"><div class="grab"></div><div class="cap">Priority for this payment</div>
<div class="row"><div class="lbl">Basic needs</div><span class="val red">●</span></div><div class="row"><div class="lbl">Secondary needs</div></div><div class="row"><div class="lbl">Luxuries</div></div><div class="row"><div class="lbl">Use the category's (Basic)</div></div>
<div class="row"><div class="lbl"><span class="check"></span>Every payment to KPLC</div></div><div style="padding:0 24px"><div class="btn primary">Save</div></div></div>`;
render(page({
  title: 'Transaction classification',
  lead: 'Category, accounting treatment, priority and leakage shown side by side; each set independently. A part can carry its own priority and leakage.',
  cols: [{ label: 'A · Transaction', body: A }, { label: 'B · Parts', body: B }, { label: 'C · Priority sheet', body: C }],
  foot: 'Treatment is read-only here: it comes from how money moved and the category type. Reuses transaction_sheet.dart and transaction_parts.',
}), '../intelligence/mockups/09-transaction-classification.png');
