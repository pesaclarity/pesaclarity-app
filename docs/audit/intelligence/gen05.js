// Intelligence mockup 05: Categories. Synthetic data.
const { page, render } = require('../mockkit');
const c = (n, d, v) => `<div class="row"><div><div class="lbl">${n}</div><div class="det">${d}</div></div><span class="val">${v}</span></div>`;
const A = `<div class="title">Categories</div><div class="sub">Wanjiku personal</div>
<div class="card new"><div class="input" style="margin:20px 24px">🔍 Search categories</div></div>
<div class="card"><div class="cap">Spending</div>${c('Food', 'Groceries, Eating out, Snacks', 'KES 18,240')}${c('Housing', 'Rent, Electricity, Water', 'KES 27,600')}${c('Transport', 'Matatu and boda, Fuel', 'KES 6,830')}${c('Phone and internet', 'Airtime, Data and Wi-Fi', 'KES 2,150')}${c('Personal and lifestyle', 'Clothing, Entertainment, Betting', 'KES 7,400')}</div>
<div class="card"><div class="cap">Income</div>${c('Salary', '', 'KES 84,000')}${c('Gifts and support', 'Family support, Gifts', 'KES 3,200')}</div>
<div class="card new"><div class="cap">System · protected</div>${c('Own transfer · Savings · Loans · Fuliza · Tax · Bank and wallet charges', 'Set by how money moved, not by name', '›')}</div>
<div class="card"><div class="row"><div class="lbl">Archived · 2</div><span class="val">›</span></div></div>`;
const B = `<div class="title">Food</div><div class="card">${c('Name', 'Food', 'Rename')}${c('Type', 'Spending', '')}</div>
<div class="card"><div class="cap">Subcategories</div>${c('Groceries', '42 transactions', '⋮')}${c('Eating out', '17 transactions', '⋮')}${c('Snacks', '23 transactions', '⋮')}</div>
<div class="sheet new"><div class="grab"></div><div class="row"><div class="lbl">Move under another category</div></div><div class="row"><div class="lbl">Merge into…</div></div><div class="row"><div class="lbl">Archive</div></div><div class="row"><div class="lbl red">Delete</div><div class="det">Only when unused</div></div></div>`;
const C = `<div class="title">Merge Snacks</div><div class="card new"><div class="cap">Into</div>${c('Food › Eating out', '', '✓')}</div>
<div class="card"><div class="cap">Preview</div>${c('Transactions moved', '23', '')}${c('Payee defaults moved', '4', '')}${c('Budget lines moved', '1 (KES 2,000)', '')}${c('Food total this month', 'KES 18,240 → KES 18,240', '')}</div>
<div class="note">Undo stays available from Categories › History.</div><div class="btn primary">Merge</div>`;
render(page({
  title: 'Categories',
  lead: 'Search, create, rename, move, merge, archive and restore, per space. System categories keep accounting correct whatever the user names things. <b>Dashed green outline = new.</b>',
  cols: [{ label: 'A · List', body: A }, { label: 'B · Category', body: B }, { label: 'C · Merge preview', body: C }],
  foot: 'Archive and merge need schema SC-1, SC-5 (owner approval). Totals equal before and after. See 05–07.',
}), '../intelligence/mockups/05-categories.png');
