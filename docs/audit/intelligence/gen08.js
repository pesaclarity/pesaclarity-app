// Intelligence mockup 08: Spending priority configuration. Synthetic data.
const { page, render } = require('../mockkit');
const seg = (on) => `<span class="chip ${on === 'B' ? 'ok' : ''}">Basic</span> <span class="chip ${on === 'S' ? 'verify' : ''}">Secondary</span> <span class="chip ${on === 'L' ? 'verify' : ''}">Luxury</span>`;
const row = (n, d, on) => `<div class="row" style="flex-wrap:wrap"><div><div class="lbl">${n}</div><div class="det">${d}</div></div><div>${seg(on)}</div></div>`;
const A = `<div class="title">Spending priorities</div><div class="sub">Yours to decide · nothing preset</div><div class="card new">
${row('Food', '2 subcategories differ', 'B')}${row('Housing', '', 'B')}${row('Phone and internet', 'I work from home', 'B')}${row('Transport', '', 'S')}${row('Personal and lifestyle', '', 'L')}${row('Education', 'Not set', '')}</div>`;
const B = `<div class="title">Rules</div><div class="card"><div class="cap">Order · most specific wins</div>
<div class="row"><div class="lbl">1 · This transaction</div></div><div class="row"><div class="lbl">2 · Payee</div><span class="val">4 rules</span></div>
<div class="row"><div class="lbl">3 · Subcategory</div><span class="val">3</span></div><div class="row"><div class="lbl">4 · Category</div><span class="val">9</span></div></div>
<div class="card"><div class="cap">Example</div><div class="note">Food = Basic, Eating out = Luxury, payee Java House = Secondary → <b>Secondary</b></div></div>`;
const C = `<div class="sheet"><div class="grab"></div><div class="cap">Eating out → Luxury</div>
<div class="row"><div class="lbl"><span class="check on"></span>From today</div></div>
<div class="row"><div><div class="lbl"><span class="check"></span>Also past spending</div><div class="det">31 transactions · KES 14,920 · Jan–Dec 2026<br>Basic −14,920 · Luxury +14,920</div></div></div>
<div class="note">Transactions you set by hand keep their priority.</div><div style="padding:0 24px"><div class="btn primary">Save</div></div></div>`;
render(page({
  title: 'Spending priorities',
  lead: 'Personal spaces only. Basic needs, Secondary needs, Luxuries, Unclassified. Category, subcategory, payee and transaction levels with fixed precedence.',
  cols: [{ label: 'A · By category', body: A }, { label: 'B · Precedence', body: B }, { label: 'C · Future or history', body: C }],
  foot: 'Rules evaluated at read; transactions never rewritten. Needs SC-6 (owner approval). See 10.',
}), '../intelligence/mockups/08-spending-priority-config.png');
