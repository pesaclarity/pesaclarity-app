// Mockup 21 (Retainer invoice link, from 06 C), drafted 2026-12-15 for
// owner approval. Uses RetainerSchedulesRepository.linkInvoice. Synthetic.
const { page, render } = require('./mockkit');

const A = `<div class="title">Q4 advisory</div><div class="sub">Retainer schedule · EUR</div>
<div class="card">
<div class="row"><div><div class="lbl">Oct 2026</div><div class="det">INV-2026-041 · paid</div></div><div class="val green">Paid</div></div>
<div class="row"><div><div class="lbl">Nov 2026</div><div class="det">INV-2026-044 · issued</div></div><div class="val">Issued</div></div>
<div class="row new"><div><div class="lbl">Dec 2026</div><div class="det">No invoice linked · EUR 1,200.00</div></div><span class="chip">Link invoice</span></div>
<div class="row"><div><div class="lbl">Jan 2027</div><div class="det">Drafts 29 Dec</div></div><div class="val">—</div></div></div>`;

const B = `<div class="title" style="opacity:.35">Q4 advisory</div><div style="height:120px"></div>
<div class="sheet new"><div class="grab"></div>
<div class="title" style="font-size:32px;padding:0 24px">Link an invoice to Dec 2026</div>
<div class="note" style="padding-top:4px">Drafts and issued invoices for Acme Advisory in EUR not linked to another month.</div>
<div class="card" style="margin:0 24px;border:1px solid #e6e6e6">
<div class="row"><div><div class="lbl">Draft · Dec retainer</div><div class="det">created 12 Dec</div></div><div class="val">EUR 1,200.00 ●</div></div>
<div class="row"><div><div class="lbl">Draft · extra review</div><div class="det">created 10 Dec · amount differs</div></div><div class="val amber">EUR 480.00 ○</div></div></div>
<div class="note">Linking only records which invoice covers the month. It does not issue, change or number the invoice.</div>
<div style="padding:0 24px"><span class="btn primary">Link to Dec 2026</span><span class="btn secondary">Cancel</span></div></div>`;

const C = `<div class="title">Q4 advisory</div><div class="sub">Retainer schedule · EUR</div>
<div class="card">
<div class="row new"><div><div class="lbl">Dec 2026</div><div class="det">Draft · Dec retainer · linked by you</div></div><span class="chip">Open draft</span></div>
<div class="row"><div><div class="lbl">Jan 2027</div><div class="det">Drafts 29 Dec</div></div><div class="val">—</div></div></div>
<div class="card okc"><div class="note">Linked. The month will not draft a second invoice. Unlink from the month's menu while the invoice is still a draft.</div></div>`;

render(page({
  title: 'Retainer invoice link',
  lead: 'Drafted 2026-12-15 for approval, extending mockup 06 C: from a month in the retainer schedule, link an invoice already drafted to that month. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Schedule', body: A }, { label: 'B · Pick a draft', body: B }, { label: 'C · Linked', body: C }],
  foot: 'Depends on (no schema change): retainer_schedules (engagement_id, period, amount_minor, currency, invoice_id) through RetainerSchedulesRepository.linkInvoice; invoices (status, client, currency). An invoice links to one month only. No app UI built until approved.',
}), '21-retainer-invoice-link.png');
