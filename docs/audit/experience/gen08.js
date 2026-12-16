// Experience mockups 08 and 09: user-reported issues, revised with the
// owner's corrections. Synthetic data. Safe to spend stays first.
const { page, render } = require('../mockkit');
const hero = `<div class="card" style="background:#c8102e;color:#fff"><div class="cap" style="color:#ffd9de">Safe to spend today</div>
<div style="font-size:64px;font-weight:700;padding:4px 24px">KES 1,850</div><div class="note" style="color:#ffe9ec">About KES 1,800 a day for 9 days</div>
<div class="note" style="color:#fff;text-decoration:underline">Calculation</div></div>`;
const home = `<div class="title">Home</div><div class="sub">Personal · Wed 16 Dec</div>${hero}
<div class="card new" style="border:2px solid #c8102e"><div class="row"><div><div class="lbl red">Open issues (2)</div><div class="det">Money out since payday · M-PESA balance. Open until you review them.</div></div><span class="chip">Review</span></div></div>
<div class="card"><div class="cap">Since payday · 25 Nov – 16 Dec</div><div class="row"><span class="lbl">Money in</span><span class="val green">KES 84,000</span></div><div class="row"><span class="lbl">Money out</span><span class="val">KES 61,420</span></div></div>`;
const calc = `<div class="title">Calculation</div><div class="sub">Safe to spend · 16 Dec · 9 days to payday</div>
<div class="card new"><div class="row"><span class="lbl">On hand (M-PESA 14,350 + KCB 9,800)</span><span class="val">KES 24,150</span></div>
<div class="row"><span class="lbl">− Bills before payday (3)</span><span class="val">KES 6,500</span></div>
<div class="row"><span class="lbl">− Goals set aside</span><span class="val">KES 1,000</span></div>
<div class="row"><span class="lbl">= Left until payday</span><span class="val">KES 16,650</span></div>
<div class="row"><span class="lbl">÷ 9 days</span><span class="val">KES 1,850</span></div></div>
<div class="card"><div class="cap">Records</div><div class="row"><div><div class="lbl">M-PESA KES 14,350</div><div class="det">From the 15 Dec message + 2 payments since</div></div><span class="chip">Records</span></div>
<div class="row"><div><div class="lbl">Bills KES 6,500</div><div class="det">Rent share, Power, Internet</div></div><span class="chip">Records</span></div></div>
<div class="row"><span class="chip verify">Report issue</span></div>`;
const sheet = `<div class="title" style="color:#999">Calculation</div>
<div class="card new"><div class="cap">Issue</div>
<div class="det" style="padding:0 24px 8px">Filled in from what you were looking at. Stays on this phone.</div>
<div class="row"><div><div class="lbl">Subject</div><div class="det">Safe to spend · On hand line</div></div><span class="chip">Change</span></div>
<div class="row"><div><div class="lbl">Account</div><div class="det">M-PESA</div></div><span class="chip">Change</span></div>
<div class="row"><div><div class="lbl">Period</div><div class="det">Since payday · 25 Nov – 16 Dec</div></div></div>
<div class="row"><div><div class="lbl">Shown</div><div class="det">KES 14,350 (from 15 Dec message)</div></div></div>
<div class="row"><div><div class="lbl">Expected (optional)</div><div class="det">KES 12,350</div></div></div>
<div class="row"><div><div class="lbl">Note (optional)</div><div class="det">—</div></div></div>
<div class="row"><span class="chip" style="background:#c8102e;color:#fff">Report</span></div></div>`;
const health = `<div class="title">Home</div><div class="sub">Financial health (below the figures)</div>
<div class="card new"><div class="cap">Financial health</div>
<div class="row"><div><div class="lbl">Reported balances</div><div class="det">M-PESA matches its 15 Dec message · KCB off by KES 1,500</div></div><span class="chip">Check</span></div>
<div class="row"><div><div class="lbl">Unexplained differences</div><div class="det">KCB · KES 1,500 · significant</div></div><span class="chip">Check</span></div>
<div class="row"><div><div class="lbl">Unmatched transfers</div><div class="det">KES 2,000 KCB → M-PESA, 14 Dec</div></div><span class="chip">Match</span></div>
<div class="row"><div><div class="lbl">Unread messages (1)</div><div class="det">Recognised, amount or balance unreadable</div></div><span class="chip">Check</span></div>
<div class="row"><div><div class="lbl">Lineage gaps (2)</div><div class="det">12 Nov · do not affect today's balance</div></div><span class="chip">Details</span></div>
<div class="row"><div><div class="lbl">Open issues (2)</div><div class="det">1 hidden from Home, still open</div></div><span class="chip">Open</span></div></div>`;
const review = `<div class="title">Issue</div><div class="sub">Reported 14 Dec · M-PESA · since payday</div>
<div class="card new"><div class="row"><div><div class="lbl">On hand · KES 2,000 over</div><div class="det">App showed KES 14,350 · you expected KES 12,350</div></div></div>
<div class="row"><div><div class="lbl">Status</div><div class="det">Open · you reported it</div></div><span class="chip verify">Open</span></div>
<div class="row"><div><div class="lbl">Changes since report</div><div class="det">3 records changed on M-PESA in this period. Engine check: matches latest message (verified)</div></div><span class="chip ok">Verified</span></div>
<div class="row"><div><div class="lbl">Links</div><div class="det">Balance check · Activity for the period</div></div><span class="chip">Open</span></div></div>
<div class="row"><span class="chip">Review</span><span class="chip">Hide from Home</span><span class="chip ok">Resolved</span></div>
<div class="note">"Resolved" = you acknowledged it. "Verified" = the engine reconciled it. Shown apart.</div>`;
render(page({
  title: 'Reported issues: Home and calculation',
  lead: 'Safe to spend stays first. One consolidated banner for issues the person reported sits below it. "Calculation" shows the real calculation and its records before anyone reports. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Home with issues open', body: home }, { label: 'B · Calculation', body: calc }, { label: 'C · Report sheet, auto-filled', body: sheet }],
  foot: 'Banner: user-reported only, never automatic; one banner with a count, never stacked. Dismiss hides it from Home only.',
}), '../experience/mockups/08-reported-issues-home.png');
render(page({
  title: 'Financial health and issue review',
  lead: 'Financial health separates reported balances, unexplained differences, own transfers missing a side, unread messages, earlier differences and reported issues. Issue review offers three actions. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'D · Financial health categories', body: health }, { label: 'E · Issue review', body: review }],
  foot: 'Issues are re-checked when records on their account and period change (fingerprint). Acknowledged/resolved by the person is shown apart from verified by the engine.',
}), '../experience/mockups/09-financial-health-issue-review.png');
