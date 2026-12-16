// Experience mockup 06: import clients/vendors. Synthetic data.
const { page, render } = require('../mockkit');
const A = `<div class="title">Import clients</div><div class="sub">Step 1 of 4</div>
<div class="card"><div class="row"><div><div class="lbl">Get the template</div><div class="det">clients-template.xlsx · .csv</div></div><span class="chip">Download</span></div></div>
<div class="card new"><div class="row"><div><div class="lbl">Choose file</div><div class="det">clients-2026.xlsx · 42 rows</div></div><span class="chip ok">Read</span></div></div>
<div class="note">Read on this phone; nothing is uploaded. Imports into this space only (Njeri Consulting).</div><span class="btn primary">Next: columns</span>`;
const B = `<div class="title">Match columns</div><div class="sub">Step 2 of 4</div>
<div class="card new">${[['Company','Name *'],['PIN','KRA PIN'],['Mail','Email'],['Tel','Phone'],['Curr','Currency'],['Notes','— skip —']].map(r=>`<div class="row"><span class="lbl">${r[0]}</span><span class="input" style="margin:0">${r[1]} ▾</span></div>`).join('')}</div><span class="btn primary">Preview</span>`;
const C = `<div class="title">Preview</div><div class="sub">Step 3 of 4 · 42 rows</div>
<div class="card"><div class="row"><span class="lbl">Ready to add</span><span class="val green">36</span></div><div class="row"><span class="lbl">Possible duplicates</span><span class="val amber">4</span></div><div class="row"><span class="lbl">Errors</span><span class="val red">2</span></div></div>
<div class="card new warn"><div class="cap">Duplicate · row 7</div><div class="row"><div><div class="lbl">“ACME LTD” ↔ Acme Ltd</div><div class="det">Same KRA PIN. File adds email.</div></div></div>
<div class="row"><span class="chip ok">Skip</span><span class="chip">Merge (fill empty fields)</span></div></div>
<div class="card"><div class="cap">Errors</div><div class="row"><div><div class="lbl red">Row 19: KRA PIN “A12”</div><div class="det">Should look like A123456789B. Fix in file or leave empty.</div></div></div></div>`;
const D = `<div class="title">Imported</div><div class="sub">Step 4 of 4</div>
<div class="card okc"><div class="row"><span class="lbl">Added</span><span class="val">36</span></div><div class="row"><span class="lbl">Merged</span><span class="val">1</span></div><div class="row"><span class="lbl">Skipped</span><span class="val">3</span></div><div class="row"><span class="lbl">Not imported (errors)</span><span class="val red">2</span></div></div>
<div class="note">Saved in one step: all or nothing. Existing details were never overwritten.</div>
<span class="btn secondary">Download error rows</span><span class="btn secondary">Undo this import</span>`;
render(page({
  title: 'Import clients and vendors',
  lead: 'Template, column matching, preview with duplicates needing an explicit Merge or Skip, one-transaction save and a summary with actionable errors. Offline and per space. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Template & file', body: A }, { label: 'B · Column mapping', body: B }, { label: 'C · Preview & duplicates', body: C }, { label: 'D · Summary', body: D }],
  foot: 'Undo and audit need V2 (import_batches, import_rows) — owner approval. Without V2: same flow, no undo. xlsx read with the bundled archive package.',
}), '../experience/mockups/06-import.png');
