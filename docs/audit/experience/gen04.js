// Experience mockup 04: calendar-first work log. Synthetic data.
const { page, render } = require('../mockkit');
const seg = (on) => `<div class="card"><div class="row" style="justify-content:space-around">${['Day','Week','Month'].map(x=>`<span class="chip ${x===on?'ok':''}">${x}</span>`).join('')}</div></div>`;
const D = `<div class="title">Work</div><div class="sub">Tue 15 Dec · 7 h 30</div>${seg('Day')}
<div class="card new"><div class="row"><div><div class="lbl">09:00–12:30 Acme · Data audit</div><div class="det">Workshop prep · billable</div></div><span class="chip">Unbilled</span></div>
<div class="row"><div><div class="lbl">13:30–16:00 Acme · Data audit</div><div class="det">Client call · billable</div></div><span class="chip">Unbilled</span></div>
<div class="row"><div><div class="lbl">1 h 30 Admin</div><div class="det">Non-billable</div></div></div></div><span class="btn primary">Log time on 15 Dec</span>`;
const W = `<div class="title">Work</div><div class="sub">14 – 20 Dec · 31 h</div>${seg('Week')}
<div class="card new">${[['Mon 14','8 h','Acme'],['Tue 15','7.5 h','Acme'],['Wed 16','6 h · timer running','Bluebird'],['Thu 17','–',''],['Fri 18','–','']].map(r=>`<div class="row"><span class="lbl">${r[0]}</span><span class="det">${r[2]}</span><span class="val">${r[1]}</span></div>`).join('')}</div>
<div class="row"><span class="chip">Bulk entry</span><span class="chip">Copy last week</span></div>`;
const M = `<div class="title">Work</div><div class="sub">December 2026 · 112 h</div>${seg('Month')}
<div class="card new" style="padding:16px"><div style="display:grid;grid-template-columns:repeat(7,1fr);gap:6px;font-size:18px;text-align:center">
${Array.from({length:31},(_,i)=>`<div style="padding:10px 0;border-radius:10px;background:${[0,6,7,13,14,20,21,27,28].includes(i)?'#f4f4f4':i<16?'#e3f3ea':'#fff'}">${i+1}<br><b>${i<16&&![5,6,12,13].includes(i)?'8':''}</b></div>`).join('')}</div></div>
<div class="card"><div class="row"><span class="lbl">Acme · unbilled</span><span class="val">EUR 3,840.00</span></div></div><span class="btn primary">Invoice December</span>`;
const S = `<div class="title" style="opacity:.35">Work</div><div style="height:20px"></div>
<div class="sheet new"><div class="grab"></div><div class="title" style="font-size:32px;padding:0 24px">Log time · 15 Dec</div>
<div class="field"><div class="k">Client · Engagement · Project</div><div class="input">Acme · Data audit · Phase 2</div></div>
<div class="row"><span class="chip ok">Duration</span><span class="chip">Start–end</span><span class="chip">Timer</span></div>
<div class="field"><div class="k">Start – End</div><div class="input">09:00 – 12:30 (3 h 30)</div></div>
<div class="field"><div class="k">Description</div><div class="input">Workshop prep</div></div>
<div class="row"><span class="lbl"><span class="check on"></span>Billable</span><span class="det">EUR 480/day · from 1 Jan 2026 · 0.44 day</span></div>
<div style="padding:0 24px"><span class="btn primary">Save</span></div></div>`;
render(page({
  title: 'Calendar work log',
  lead: 'Work is a calendar: pick a day to log time against client, engagement and project, by duration, start–end or timer. Billed entries are locked to their invoice. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Day', body: D }, { label: 'B · Week', body: W }, { label: 'C · Month', body: M }, { label: 'D · Entry sheet', body: S }],
  foot: 'hour_entries (minutes, billable, invoice_id, timer_started_at, rate snapshot). Start–end needs V3 (started_at, ended_at) — owner approval. Monthly invoice reuses TimeToInvoice.',
}), '../experience/mockups/04-work-calendar.png');
