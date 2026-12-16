// Intelligence mockup 14: Budget performance. Synthetic data.
const { page, render } = require('../mockkit');
const r = (l, d, v, c = '') => `<div class="row"><div><div class="lbl">${l}</div><div class="det">${d}</div></div><span class="val ${c}">${v}</span></div>`;
const A = `<div class="title">Budget</div><div class="sub">November 2026</div><div class="card new">
${r('Planned', '', 'KES 70,000')}${r('Actual in budgeted categories', '', 'KES 77,000')}${r('Remaining', 'in categories under plan', 'KES 2,000', 'green')}${r('Overspending', 'in categories over plan', 'KES 9,000', 'red')}${r('Utilisation', '77,000 / 70,000', '110%')}${r('Unbudgeted', '1 category', 'KES 3,000')}${r('Total expenditure', '', 'KES 80,000')}</div>
<div class="card"><div class="cap">Categories</div>${r('Food', '10,000 planned · 140%', '+KES 4,000', 'red')}${r('Health', '2,000 · emergency', '+KES 5,000', 'red')}${r('Transport', '8,000 planned · 75%', 'KES 2,000 left', 'green')}${r('Gifts', 'No budget', 'KES 3,000')}</div>`;
const B = `<div class="title">Food</div><div class="card">${r('Planned', 'original 9,000 · revised 12 Nov', 'KES 10,000')}${r('Actual', 'incl. subcategories', 'KES 14,000')}${r('Overspending', '', 'KES 4,000', 'red')}${r('Utilisation', '', '140%')}</div>
<div class="card"><div class="cap">Subcategories</div>${r('Groceries', '7,000 planned', 'KES 9,200')}${r('Eating out', '3,000 planned', 'KES 4,800')}</div>
<div class="card"><div class="cap">Across views</div>${r('Luxury part', 'Eating out', 'KES 4,800')}${r('Confirmed leakage', 'separate, not added', 'KES 0')}</div>`;
const C = `<div class="title">Zero budget</div><div class="card">${r('Planned', '', 'KES 0')}${r('Actual', '', 'KES 500')}${r('Overspending', '', 'KES 500', 'red')}${r('Utilisation', 'today shows 100%', '—')}</div>
<div class="card"><div class="cap">Last 6 months · Food</div><div class="note">Jun 96% · Jul 112% · Aug 101% · Sep 118% · Oct 104% · Nov 140%</div></div>
<div class="note">Overspending and leakage are never added together.</div>`;
render(page({
  title: 'Budget performance',
  lead: 'Planned, actual, remaining, overspending and utilisation per period and category, with history. Overspending is not leakage; an emergency stays an emergency.',
  cols: [{ label: 'A · Month', body: A }, { label: 'B · Category', body: B }, { label: 'C · Zero budget and trend', body: C }],
  foot: 'Original vs revised needs SC-9 (D-7). Zero-budget utilisation fix B-3. See 13.',
}), '../intelligence/mockups/14-budget-performance.png');
