// Mockup 24 (Turn on tax), drafted 2026-12-15 for owner approval: a
// Personal space setting that stores the opt-in (taxAppliesProvider's
// optedIn, commit c11e025), then links to the Tax centre. Synthetic.
const { page, render } = require('./mockkit');

const A = `<div class="title">Settings</div><div class="sub">Personal space</div>
<div class="card"><div class="cap">Money</div>
<div class="row"><div class="lbl">Currency</div><div class="val">KES</div></div>
<div class="row"><div class="lbl">Backup</div><span class="chip">Off</span></div></div>
<div class="card new"><div class="cap">Tax</div>
<div class="row"><div><div class="lbl">Track my tax</div><div class="det">Off · most students and people paid only through PAYE don't need this</div></div><span class="chip">Off</span></div></div>`;

const B = `<div class="title" style="opacity:.35">Settings</div><div style="height:20px"></div>
<div class="sheet"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Track my tax?</div>
<div class="note">Turn this on if you earn outside a payslip: consulting, freelance work, rent or a side business. The Tax centre then shows estimates, due dates and returns.</div>
<div class="card okc" style="margin:0 24px 12px"><div class="note"><b>You probably don't need it if</b> you're a student, or your only income is a salary with PAYE already taken off. Your employer files that tax for you.</div></div>
<div class="note" style="padding-top:0">You can turn it off again at any time. Nothing you've recorded is deleted.</div>
<div style="padding:0 24px"><span class="btn primary">Turn on tax</span><span class="btn secondary">Not now</span></div></div>`;

const C = `<div class="title">Settings</div><div class="sub">Personal space</div>
<div class="card new okc"><div class="cap">Tax</div>
<div class="row"><div><div class="lbl">Track my tax</div><div class="det">On since 15 Dec 2026</div></div><span class="chip ok">On</span></div>
<div class="row"><div class="lbl">Open the Tax centre</div><div class="val">›</div></div></div>
<div class="card"><div class="note">Consulting spaces always show tax. This setting is only for Personal spaces.</div></div>`;

render(page({
  title: 'Turn on tax',
  lead: 'Drafted 2026-12-15 for approval: a Personal space setting that turns on tax tracking, explains who usually needs it and who doesn\'t, then links to the Tax centre (mockup 09). <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Setting (off)', body: A }, { label: 'B · Confirm', body: B }, { label: 'C · On, link to Tax centre', body: C }],
  foot: 'Depends on (no schema change): the stored optedIn setting read by taxAppliesProvider (commit c11e025). Turning it off hides the Tax centre controls and keeps every record. No app UI built until approved.',
}), '24-turn-on-tax.png');
