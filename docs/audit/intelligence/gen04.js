// Intelligence mockup 04: Tax. Synthetic data.
const { page, render } = require('../mockkit');
const A = `<div class="title">Tax</div><div class="sub">Kamau Advisory</div>
<div class="card new"><div class="row"><div><div class="lbl">Tax computation</div><div class="det">Estimates, set-aside and due dates</div></div><span class="chip ok">On</span></div></div>
<div class="card"><div class="cap">When on</div><div class="row"><div class="lbl">Files as</div><span class="val">Individual</span></div><div class="row"><div class="lbl">VAT registered</div><span class="val">No</span></div><div class="row"><div class="lbl">Set aside</div><span class="val">5%</span></div><div class="row"><div class="lbl">Clients who withhold</div><span class="val">2 ›</span></div><div class="row"><div class="lbl">Computing from</div><span class="val">1 Mar 2026</span></div></div>
<div class="card"><div class="row"><div class="lbl">Tax records</div><span class="val">›</span></div></div>`;
const B = `<div class="title">Tax</div><div class="sub">Wanjiku personal</div>
<div class="card new"><div class="row"><div><div class="lbl">Tax computation</div><div class="det">Off</div></div><span class="chip">Off</span></div></div>
<div class="card warn"><div class="note">Tax computation is off. Existing records stay. This does not mean no tax is owed.</div></div>
<div class="card"><div class="cap">Tax records</div><div class="row"><div><div class="lbl">Instalment · Jun 2026</div><div class="det">KES 18,400 · open</div></div><span class="val">›</span></div><div class="row"><div><div class="lbl">KRA payment · 20 Jun</div><div class="det">KES 18,400 · allocated</div></div><span class="val">›</span></div></div>`;
const C = `<div class="sheet"><div class="grab"></div><div class="cap">Turn on tax computation?</div>
<div class="field"><div class="k">Compute from</div><div class="input">1 Dec 2026 (this month)</div></div>
<div class="field"><div class="k">Earlier months</div><div class="v">Sep, Oct, Nov · estimate KES 9,600 · not kept</div></div>
<div class="note"><span class="check"></span>Also compute Sep–Nov (preview above)<br>Kept periods are never recomputed. Closed periods are skipped.</div>
<div style="padding:0 24px"><div class="btn primary">Turn on</div><div class="btn secondary">Not now</div></div></div>`;
render(page({
  title: 'Tax computation',
  lead: 'One switch per space. Off stops estimates and new obligations; records stay. Re-enabling never duplicates or rewrites past periods without a preview.',
  cols: [{ label: 'A · On (Consulting)', body: A }, { label: 'B · Off with records', body: B }, { label: 'C · Re-enable', body: C }],
  foot: 'Stored in tax.settings.optedIn (no schema). Existing business spaces stay on; new ones off (D-1). See 09.',
}), '../intelligence/mockups/04-tax.png');
