// Intelligence mockup 11: Financial costs. Synthetic data.
const { page, render } = require('../mockkit');
const r = (l, d, v) => `<div class="row"><div><div class="lbl">${l}</div>${d ? `<div class="det">${d}</div>` : ''}</div><span class="val">${v}</span></div>`;
const A = `<div class="title">Financial costs</div><div class="sub">November 2026</div><div class="card new">
<div style="font-size:52px;font-weight:700;padding:16px 24px 0">KES 1,140</div><div class="note">Part of your KES 80,000 expenditure, not extra.</div>
${r('Transaction fees', 'M-PESA send, paybill, withdraw', 'KES 612')}${r('Borrowing costs', 'Fuliza charges, loan interest', 'KES 418')}${r('Account charges', 'KCB monthly fee', 'KES 110')}${r('Currency costs', '', 'KES 0')}</div>
<div class="card"><div class="cap">Avoidable</div>${r('Possible duplicate charge', 'KCB 4 Nov · potential', 'KES 55')}</div>`;
const B = `<div class="title">By account</div><div class="card">${r('M-PESA', '41 payments with a cost', 'KES 612')}${r('Fuliza', '6 draws', 'KES 318')}${r('KCB', '', 'KES 210')}</div>
<div class="card"><div class="cap">Recurring</div>${r('KCB monthly fee', 'every month since Mar', 'KES 110')}${r('Fuliza charges', '3 of last 4 months', 'KES 318')}</div>`;
const C = `<div class="title">Over time</div><div class="card"><div class="cap">Last 6 months</div>
${r('Jun', '', 'KES 980')}${r('Jul', '', 'KES 1,420')}${r('Aug', '', 'KES 1,060')}${r('Sep', '', 'KES 1,310')}${r('Oct', '', 'KES 1,205')}${r('Nov', '', 'KES 1,140')}</div>
<div class="note">Costs only where the message or statement states them. Some banks do not, so their costs may be missing.</div>`;
render(page({
  title: 'Financial costs',
  lead: 'Fees, account charges, borrowing costs, penalties, currency and investment costs, recognised from stated amounts. Ordinary costs are not leakage.',
  cols: [{ label: 'A · Summary', body: A }, { label: 'B · Account and recurring', body: B }, { label: 'C · Trend', body: C }],
  foot: 'Pure function over feeMinor, interest parts and the journal (11). No schema except optional SC-8.',
}), '../intelligence/mockups/11-financial-costs.png');
