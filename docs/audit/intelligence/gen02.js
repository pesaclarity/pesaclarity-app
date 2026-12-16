// Intelligence mockup 02: Space switcher. Synthetic data.
const { page, render } = require('../mockkit');
const sp = (i, n, k, on) => `<div class="row"><div style="display:flex;gap:16px;align-items:center"><div class="thumb" style="width:56px;height:56px">${i}</div><div><div class="lbl">${n}</div><div class="det">${k}</div></div></div><span class="val ${on ? 'red' : ''}">${on ? '✓ Active' : ''}</span></div>`;
const A = `<div class="title">Settings</div><div class="card new"><div class="cap">Space</div><div class="row"><div><div class="lbl">● Wanjiku personal</div><div class="det">Personal · switches the whole app</div></div><span class="val">▾</span></div></div><div class="note">Space settings below follow this space. App settings never change with it.</div>`;
const B = `<div class="sheet"><div class="grab"></div><div class="cap">Switch space</div>
${sp('W', 'Wanjiku personal', 'Personal', true)}${sp('F', 'Family home', 'Household')}${sp('K', 'Kamau Advisory', 'Consulting')}${sp('N', 'Nyokabi Advisory', 'Consulting')}${sp('M', 'Mama Mboga stall', 'Retail')}
<div class="row"><div class="lbl">Manage spaces</div><span class="val">›</span></div>
<div style="padding:0 24px"><div class="btn secondary">Create space</div></div></div>`;
const C = `<div class="title">Receipts</div><div class="card"><div class="field"><div class="k">Business name</div><div class="input">Mama Mboga Stall|</div></div></div>
<div class="card warn"><div class="row"><div><div class="lbl">Save or discard first</div><div class="det">The space cannot change while this is being edited.</div></div></div></div><div class="btn primary">Save</div><div class="btn secondary">Discard</div>`;
render(page({
  title: 'Space switcher',
  lead: 'Reuses SpacesSheet and the one active space. Shows real names, two spaces of the same type, the active one, and Manage / Create. <b>Dashed green outline = new.</b>',
  cols: [{ label: 'A · In Settings', body: A }, { label: 'B · Sheet', body: B }, { label: 'C · Editing guard', body: C }],
  foot: 'No Settings-only active space (brief §3.2). Switching is global and says so (Challenge C-2).',
}), '../intelligence/mockups/02-space-switcher.png');
