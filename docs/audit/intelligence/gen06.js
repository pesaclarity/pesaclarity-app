// Intelligence mockup 06: Default versus custom categories. Synthetic data.
const { page, render } = require('../mockkit');
const A = `<div class="title">Create space</div><div class="sub">Step 3 of 3 · Categories</div>
<div class="card new okc"><div class="row"><div><div class="lbl">Default categories</div><div class="det">13 categories for Personal: Food, Housing, Transport… Change any of them later.</div></div><span class="chip ok">●</span></div></div>
<div class="card new"><div class="row"><div><div class="lbl">Custom categories</div><div class="det">Start empty and add your own. Transfers, savings, loans and tax still work.</div></div><span class="chip">○</span></div></div>
<div class="btn primary">Create space</div>`;
const B = `<div class="title">Categories</div><div class="sub">Custom · no categories yet</div>
<div class="card"><div class="note">Uncategorised money still counts in every total. Add categories when you need them.</div></div>
<div class="btn primary">Create category</div><div class="btn secondary">Import default categories</div>
<div class="card"><div class="cap">System · protected</div><div class="row"><div class="lbl">Own transfer, Savings, Loans, Fuliza, Tax, Bank and wallet charges</div></div></div>`;
const C = `<div class="title">Import defaults</div><div class="card"><div class="cap">Will add</div>
<div class="row"><div class="lbl"><span class="check on"></span>Food</div><span class="val">3 sub</span></div>
<div class="row"><div class="lbl"><span class="check on"></span>Transport</div><span class="val">4 sub</span></div>
<div class="row"><div class="lbl"><span class="check"></span>Education</div><span class="val">2 sub</span></div></div>
<div class="card"><div class="cap">Skipped · you have these</div><div class="row"><div class="lbl">Rent</div><span class="val">kept</span></div></div><div class="btn primary">Import 2</div>`;
render(page({
  title: 'Default or custom categories',
  lead: 'Chosen when a space is created. Custom starts with no user categories; the accounting engine keeps its protected system categories.',
  cols: [{ label: 'A · Create space', body: A }, { label: 'B · Custom, empty', body: B }, { label: 'C · Import later', body: C }],
  foot: 'Choice stored as categories.template; seeding must respect it (16 §2). Import never overwrites user categories.',
}), '../intelligence/mockups/06-default-vs-custom.png');
