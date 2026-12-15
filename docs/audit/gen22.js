// Mockup 22 (Proof on mark paid, from 17), drafted 2026-12-15 for owner
// approval: photo or PDF receipt next to the pasted message. Synthetic.
const { page, render } = require('./mockkit');

const A = `<div class="title" style="opacity:.35">Plan</div><div style="height:20px"></div>
<div class="sheet"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Mark rent paid</div>
<div class="field"><div class="k">Amount</div><div class="input">KES 32,000.00</div></div>
<div class="field"><div class="k">Paid on</div><div class="input">1 Dec 2026</div></div>
<div class="card new" style="margin:12px 24px;border:1px solid #e6e6e6"><div class="cap">Proof (optional)</div>
<div class="field"><div class="k">Pasted message</div><div class="input" style="font-size:20px">SAMPLE1234 Confirmed. KES 32,000.00 sent to …</div></div>
<div style="padding:4px 24px 12px"><span class="btn secondary">Take photo</span><span class="btn secondary">Choose PDF or image</span></div></div>
<div style="padding:0 24px"><span class="btn primary">Mark paid</span></div></div>`;

const B = `<div class="title" style="opacity:.35">Plan</div><div style="height:20px"></div>
<div class="sheet"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Mark rent paid</div>
<div class="card new" style="margin:12px 24px;border:1px solid #e6e6e6"><div class="cap">Proof</div>
<div class="row"><div style="display:flex;gap:16px;align-items:center"><div class="thumb">PDF</div><div><div class="lbl">rent-dec-receipt.pdf</div><div class="det">1 page · 184 KB</div></div></div></div>
<div class="row"><span class="chip">View</span><span class="chip red">Remove</span></div>
<div class="note" style="padding-bottom:0">One file per payment: a new file replaces this one after you confirm.</div>
<div class="note">🔒 Kept on this phone only, encrypted with your money data. Goes into backups only when you turn backup on.</div></div>
<div style="padding:0 24px"><span class="btn primary">Mark paid</span></div></div>`;

const C = `<div class="title">Rent</div><div class="sub">KES 32,000 · due 1 Dec</div>
<div class="card new"><div class="row"><div><div class="lbl">Paid 1 Dec · marked by you</div><div class="det">Proof: receipt PDF and pasted message</div></div><span class="chip">Undo</span></div>
<div class="row"><div class="lbl">rent-dec-receipt.pdf</div><span class="chip">View</span></div></div>
<div class="card warn"><div class="note"><b>Remove this proof?</b> The file is deleted from this phone. The payment stays marked paid; you can attach another.</div>
<div style="padding:0 24px 16px"><span class="btn primary">Remove proof</span><span class="btn secondary">Keep</span></div></div>`;

render(page({
  title: 'Proof on mark paid',
  lead: 'Drafted 2026-12-15 for approval, extending mockup 17: attach a photo or PDF receipt alongside the pasted message, view it and remove it. Storage is local and encrypted. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Add proof', body: A }, { label: 'B · Attached', body: B }, { label: 'C · View and remove', body: C }],
  foot: 'Depends on (no schema change expected): plan_payments.proof_document_id → documents (file kept in app storage, encrypted with the database key); pasted text stays in the existing proof field. One file per payment, as the column allows; several would need a link table and a schema approval. No app UI built until approved.',
}), '22-mark-paid-proof.png');
