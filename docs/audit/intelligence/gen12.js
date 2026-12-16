// Intelligence mockup 12: Financial leakage. Synthetic data.
const { page, render } = require('../mockkit');
const r = (l, d, v) => `<div class="row"><div><div class="lbl">${l}</div>${d ? `<div class="det">${d}</div>` : ''}</div><span class="val">${v}</span></div>`;
const A = `<div class="title">Leakage</div><div class="sub">November 2026</div><div class="card new">
<div class="cap">Confirmed</div><div style="font-size:48px;font-weight:700;padding:4px 24px">KES 1,850</div>
<div class="cap">Potential · not a loss yet</div><div style="font-size:36px;font-weight:600;padding:4px 24px;color:#a86400">KES 2,400</div>
<div class="note">Both are part of your KES 80,000 expenditure.</div></div>
<div class="card"><div class="cap">Confirmed by type</div>${r('Unwanted subscription', 'Showmax · you marked it', 'KES 1,100')}${r('Late fee', 'KPLC part', 'KES 200')}${r('Unwanted spending', '3 items', 'KES 550')}</div>
<div class="card"><div class="row"><div class="lbl">Review 4 potential</div><span class="chip verify">Review</span></div></div>`;
const B = `<div class="title">Today</div><div class="sub">What changes</div><div class="card"><div class="cap">Leakage today (v0.5.27)</div>
${r('Lifestyle', 'whole payee amounts', 'KES 12,000')}${r('Fees', 'every transaction cost', 'KES 1,140')}${r('Fuliza fees', '', 'KES 318')}</div>
<div class="card new"><div class="cap">Proposed</div>${r('Fees and Fuliza', 'move to Financial costs', '—')}${r('Lifestyle payees', 'offered as priority rules', '—')}${r('Leakage', 'only confirmed or potential', 'KES 1,850')}</div>`;
const C = `<div class="title">Trend</div><div class="card"><div class="cap">Confirmed · last 6 months</div>
${r('Jun', '', 'KES 600')}${r('Jul', '', 'KES 1,300')}${r('Aug', '', 'KES 1,100')}${r('Sep', '', 'KES 2,050')}${r('Oct', '', 'KES 1,700')}${r('Nov', '', 'KES 1,850')}</div>
<div class="note">Potential is never added to confirmed or shown as savings.</div>`;
render(page({
  title: 'Financial leakage',
  lead: 'Confirmed and potential apart, with reasons and transactions. Luxuries, overspending and ordinary costs are not leakage.',
  cols: [{ label: 'A · Summary', body: A }, { label: 'B · Change from today', body: B }, { label: 'C · Trend', body: C }],
  foot: 'Replacing today\'s leakage changes the Financial Health Index (Challenge C-4, owner approval). Needs SC-7. See 12.',
}), '../intelligence/mockups/12-financial-leakage.png');
