// Mockup 25 (Tax obligation amendment history, on mockup 09), drafted
// 2026-12-15 for owner approval: "from X to Y" rows with who, when and
// why, and the Amend action (commit 5c04810). Synthetic data.
const { page, render } = require('./mockkit');

const A = `<div class="title">Tax centre</div><div class="sub">2026 · Personal</div>
<div class="card"><div class="cap">Obligations</div>
<div class="row"><div><div class="lbl">Income tax return 2025</div><div class="det">Due 30 Jun 2026 · Filed 12 Jun</div></div><div class="val">KES 48,200.00</div></div>
<div class="row"><span class="chip ok">Filed</span><span class="chip">Amend</span></div></div>
<div class="card new"><div class="cap">Changes · 2</div>
<div class="row"><div><div class="lbl">From KES 46,900.00 to KES 48,200.00</div><div class="det">You · 3 Jul 2026 · "Second client invoice was missing"<br>Amended return: AMENDED-2025-01.pdf</div></div></div>
<div class="row"><div><div class="lbl">From KES 45,100.00 to KES 46,900.00</div><div class="det">You · 20 Jun 2026 · "Rent income added before filing"</div></div></div></div>`;

const B = `<div class="title" style="opacity:.35">Tax centre</div><div style="height:20px"></div>
<div class="sheet"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Amend income tax return 2025</div>
<div class="field"><div class="k">Amount</div><div class="input">KES 48,200.00</div></div>
<div class="field"><div class="k">Reason (required)</div><div class="input">Second client invoice was missing</div></div>
<div class="field"><div class="k">Amended return (required, already filed)</div><div class="input">AMENDED-2025-01.pdf</div></div>
<div class="note">The original stays in the history below. Nothing is overwritten.</div>
<div style="padding:0 24px"><span class="btn primary">Save amendment</span><span class="btn secondary">Cancel</span></div></div>`;

const C = `<div class="title" style="opacity:.35">Tax centre</div><div style="height:20px"></div>
<div class="sheet"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Amend VAT, Nov 2026</div>
<div class="field"><div class="k">Amount</div><div class="input">KES 9,600.00</div></div>
<div class="field"><div class="k">Reason (required)</div><div class="input" style="border-color:#c8102e">&nbsp;</div><div class="det red">Add a reason so the history explains this change.</div></div>
<div class="note">Not filed yet, so no amended return is needed.</div>
<div style="padding:0 24px"><span class="btn disabled">Save amendment</span></div></div>`;

render(page({
  title: 'Tax amendment history',
  lead: 'Drafted 2026-12-15 for approval, extending mockup 09: each obligation shows its changes as "from X to Y" with who, when and the reason. Amend needs a reason, and the amended return\'s name when the obligation was already filed. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · History on 09', body: A }, { label: 'B · Amend a filed return', body: B }, { label: 'C · Reason missing', body: C }],
  foot: 'Depends on (no schema change): tax_obligation_amendments (schema 86, commit 5c04810): previousMinor → amountMinor, amendedBy, amendedAt, reason; amend() requires the amended return when filedAt is set. Amendments change the amount only. Amounts here are illustrative only. No app UI built until approved.',
}), '25-tax-amendment-history.png');
