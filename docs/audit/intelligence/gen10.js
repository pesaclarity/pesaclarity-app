// Intelligence mockup 10: Spending priorities in Insights. Synthetic data.
const { page, render } = require('../mockkit');
const bar = (w, c) => `<div style="height:22px;width:${w}%;background:${c};display:inline-block"></div>`;
const r = (l, v, p) => `<div class="row"><div class="lbl">${l}</div><span class="val">${v} <span class="det">${p}</span></span></div>`;
const A = `<div class="title">Insights</div><div class="sub">November 2026</div><div class="card new"><div class="cap">Spending priorities</div>
<div style="padding:12px 24px">${bar(55, '#1f7a4d')}${bar(25, '#a86400')}${bar(15, '#c8102e')}${bar(4, '#bbb')}${bar(1, '#555')}</div>
${r('Basic needs', 'KES 44,000', '55%')}${r('Secondary needs', 'KES 20,000', '25%')}${r('Luxuries', 'KES 12,000', '15%')}${r('Unclassified', 'KES 2,860', '4%')}${r('Financial costs', 'KES 1,140', '1%')}
<div class="row"><div class="lbl"><b>Total expenditure</b></div><span class="val">KES 80,000</span></div>
<div class="note">Fees and borrowing costs have no priority; they are their own line so the total still reconciles.</div></div>`;
const B = `<div class="title">Basic needs</div><div class="sub">Nov · KES 44,000</div><div class="card">
${r('Housing', 'KES 27,600', '63%')}${r('Food › Groceries', 'KES 11,240', '26%')}${r('Phone and internet', 'KES 2,150', '5%')}${r('Health', 'KES 3,010', '7%')}</div>
<div class="card"><div class="cap">Last 6 months</div><div class="note">Jun 41k · Jul 43k · Aug 42k · Sep 45k · Oct 43k · Nov 44k</div></div>`;
const C = `<div class="title">Unclassified</div><div class="sub">KES 2,860 · 7 transactions</div><div class="card">
<div class="row"><div><div class="lbl">Naivas Westlands</div><div class="det">Food · 12 Nov</div></div><span class="chip">Set</span></div>
<div class="row"><div><div class="lbl">Uber</div><div class="det">Transport › Ride hailing · 18 Nov</div></div><span class="chip">Set</span></div></div>
<div class="note">Unclassified stays in the total. Classifying is optional.</div>`;
render(page({
  title: 'Spending priorities in Insights',
  lead: 'Amounts and shares that add up to total expenditure, with Unclassified included. Drill into categories and transactions; six-month trend.',
  cols: [{ label: 'A · Breakdown', body: A }, { label: 'B · Drill-down', body: B }, { label: 'C · Unclassified', body: C }],
  foot: '44,000 + 20,000 + 12,000 + 2,860 + 1,140 = 80,000. Brief §13.6 shows four buckets; financial costs need their own line to reconcile (Challenge C-3).',
}), '../intelligence/mockups/10-priorities-insights.png');
