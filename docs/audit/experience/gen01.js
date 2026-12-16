// Experience mockup 01: Personal Home hierarchy. Synthetic data.
const { page, render } = require('../mockkit');
const hero = `<div class="card" style="background:#c8102e;color:#fff"><div class="cap" style="color:#ffd9de">Safe to spend today</div>
<div style="font-size:64px;font-weight:700;padding:4px 24px">KES 1,850</div><div class="note" style="color:#ffe9ec">About KES 1,800 a day for 9 days</div></div>`;
const inout = `<div class="card"><div class="cap">Since payday · 25 Nov – 16 Dec</div>
<div class="row"><span class="lbl">Money in</span><span class="val green">KES 84,000</span></div>
<div class="row"><span class="lbl">Money out</span><span class="val">KES 61,420</span></div></div>`;
const A = `<div class="title">Home</div><div class="sub">Personal · Wed 16 Dec</div>
<div class="card warn"><div class="cap">Needs you · 2</div><div class="row"><div><div class="lbl">Book balance is off</div><div class="det">M-PESA: 1 item unexplained</div></div><span class="chip verify">Check</span></div></div>
${hero}<div class="card"><div class="row"><div class="lbl">Your 2026</div><span class="chip">Play</span></div></div>
<div class="card warn"><div class="row"><div><div class="lbl">M-PESA does not add up</div><div class="det">KES 500 unaccounted since 12 Nov</div></div></div></div>${inout}`;
const B = `<div class="title">Home</div><div class="sub">Personal · Wed 16 Dec</div>${hero}${inout}
<div class="card"><div class="row"><div class="lbl">Your 2026</div><span class="chip">Play</span></div></div>
<div class="card new"><div class="cap">Financial health</div>
<div class="row"><div><div class="lbl">Balances</div><div class="det">M-PESA matches its latest message (15 Dec)</div></div><span class="chip ok">OK</span></div>
<div class="row"><div><div class="lbl">2 money in to sort</div><div class="det">KES 3,200</div></div><span class="chip">Sort</span></div>
<div class="row"><div><div class="lbl">1 earlier difference</div><div class="det">12 Nov · does not affect today's balance</div></div><span class="chip">Details</span></div></div>`;
const C = `<div class="title">Home</div><div class="sub">Personal · Wed 16 Dec</div>
<div class="card new" style="border:2px solid #c8102e"><div class="row"><div><div class="lbl red">M-PESA latest balance is off by KES 12,000</div><div class="det">Today's message does not follow from the one before. Safe to spend may be wrong.</div></div><span class="chip">Review</span></div></div>${hero}
<div class="note">Critical only: latest checkpoint off above your threshold, unexplained below zero, or messages failing to read.</div>`;
render(page({
  title: 'Personal Home hierarchy',
  lead: 'Safe to spend becomes the first thing on Home. Routine reconciliation leaves the top and is shown once, in a compact Financial health section below the main figures. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Today (v0.5.26)', body: A }, { label: 'B · Proposed', body: B }, { label: 'C · Critical condition only', body: C }],
  foot: 'Current-state check only (AccountCheck status == off). Earlier differences stay in Balance check. No schema change. See 02-mpesa-reconciliation-rca.md RC-1.',
}), '../experience/mockups/01-personal-home.png');
