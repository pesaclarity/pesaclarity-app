// Intelligence mockup 07: Category hierarchy management. Synthetic data.
const { page, render } = require('../mockkit');
const r = (n, ind, h) => `<div class="row" style="padding-left:${24 + ind * 36}px"><div class="lbl">${ind ? '└ ' : ''}${n}</div><span class="val">${h || '≡'}</span></div>`;
const A = `<div class="title">Reorganise</div><div class="sub">Drag to reorder · tap to move</div><div class="card new">
${r('Housing', 0)}${r('Rent', 1)}${r('Electricity', 1)}${r('Water', 1)}${r('Transport', 0)}${r('Matatu and boda', 1)}${r('Fuel', 1)}${r('Food', 0)}${r('Groceries', 1)}</div>`;
const B = `<div class="sheet"><div class="grab"></div><div class="cap">Move Fuel under</div>
<div class="row"><div class="lbl">Transport</div><span class="val">current</span></div>
<div class="row"><div class="lbl">Housing</div><span class="val"></span></div>
<div class="row"><div class="lbl">Top level</div><span class="val"></span></div>
<div class="row"><div><div class="lbl" style="color:#999">Groceries</div><div class="det">Subcategories cannot hold subcategories</div></div></div>
<div class="note">Budget: Fuel KES 4,000 moves with it. Transport planned 8,000 → 4,000.</div>
<div style="padding:0 24px"><div class="btn primary">Move</div></div></div>`;
const C = `<div class="title">Restructure</div><div class="sub">Optional · existing categories</div><div class="card new"><div class="cap">Preview · 9 changes</div>
<div class="row"><div><div class="lbl">Groceries and household</div><div class="det">→ Food › Groceries · 42 transactions</div></div><span class="check on"></span></div>
<div class="row"><div><div class="lbl">Eating out</div><div class="det">→ Food › Eating out · 17</div></div><span class="check on"></span></div>
<div class="row"><div><div class="lbl">Friends and social</div><div class="det">merge → Entertainment · 11</div></div><span class="check"></span></div></div>
<div class="note">Totals by month stay the same. Undo available.</div><div class="btn primary">Apply 2</div>`;
render(page({
  title: 'Category hierarchy',
  lead: 'Two levels, no cycles. Moves show budget effects. Restructuring existing categories is opt-in with preview.',
  cols: [{ label: 'A · Reorganise', body: A }, { label: 'B · Move', body: B }, { label: 'C · Opt-in restructure', body: C }],
  foot: 'Order needs SC-2. Mapping by key (07). Invalid parents greyed with the reason.',
}), '../intelligence/mockups/07-category-hierarchy.png');
