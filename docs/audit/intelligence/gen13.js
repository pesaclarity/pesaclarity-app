// Intelligence mockup 13: Leakage review. Synthetic data.
const { page, render } = require('../mockkit');
const A = `<div class="title">Review</div><div class="sub">4 potential · KES 2,400</div>
<div class="card"><div class="row"><div><div class="lbl">Duplicate charge?</div><div class="det">Naivas KES 1,250 twice, 3 min apart · 9 Nov</div></div><span class="chip verify">R1</span></div>
<div class="row"><div><div class="lbl">Fuliza every month</div><div class="det">Charges in 3 of last 4 months · KES 318</div></div><span class="chip verify">R5</span></div>
<div class="row"><div><div class="lbl">Many withdrawals</div><div class="det">6 withdrawals cost KES 174; one would cost about KES 87</div></div><span class="chip verify">R4</span></div></div>`;
const B = `<div class="title">Duplicate charge?</div><div class="card">
<div class="field"><div class="k">Reason</div><div class="v">Same payee and amount within 10 minutes, different receipts.</div></div>
<div class="row"><div><div class="lbl">SKL4H2X9QA · 14:02</div><div class="det">Naivas Westlands</div></div><span class="val">KES 1,250</span></div>
<div class="row"><div><div class="lbl">SKL4H3B1ZC · 14:05</div><div class="det">Naivas Westlands</div></div><span class="val">KES 1,250</span></div></div>
<div class="btn primary">Confirm leakage</div><div class="btn secondary">Dismiss · it was two purchases</div>`;
const C = `<div class="title">Mark as leakage</div><div class="card"><div class="field"><div class="k">Amount</div><div class="input">KES 200 of 3,200</div></div>
<div class="field"><div class="k">Part</div><div class="v">Late fee</div></div><div class="field"><div class="k">Reason</div><div class="input">Paid after due date</div></div>
<div class="row"><div class="lbl"><span class="check"></span>Flag future late fees from KPLC as potential</div></div></div>
<div class="note">Cannot exceed the payment. Change it any time; history is kept.</div><div class="btn primary">Save</div>`;
render(page({
  title: 'Leakage review',
  lead: 'Every potential item shows its rule and evidence. Confirm, dismiss, mark, reverse, and set a rule for future matches; dismissed items stay dismissed unless evidence changes.',
  cols: [{ label: 'A · Queue', body: A }, { label: 'B · Evidence', body: B }, { label: 'C · Mark part', body: C }],
  foot: 'Rules R1–R8 produce potential only; confirmation is the user\'s. One assessment per component (12 §5).',
}), '../intelligence/mockups/13-leakage-review.png');
