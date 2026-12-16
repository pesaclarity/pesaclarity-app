// Intelligence mockup 03: Space-specific settings. Synthetic data.
const { page, render } = require('../mockkit');
const row = (l, d) => `<div class="row"><div><div class="lbl">${l}</div>${d ? `<div class="det">${d}</div>` : ''}</div><span class="val">›</span></div>`;
const head = (n, k) => `<div class="title">Settings</div><div class="card"><div class="row"><div><div class="lbl">● ${n}</div><div class="det">${k}</div></div><span class="val">▾</span></div></div>`;
const P = `${head('Wanjiku personal', 'Personal')}<div class="card"><div class="cap">Space settings</div>${row('Accounts')}${row('Categories')}${row('Payees')}${row('Income sources')}${row('Spending priorities')}${row('Currency', 'KES')}${row('Habits')}${row('Reminders')}${row('Tax', 'Off')}</div>`;
const Cn = `${head('Kamau Advisory', 'Consulting')}<div class="card"><div class="cap">Space settings</div>${row('Accounts')}${row('Categories')}${row('Payees')}${row('Currency', 'KES · invoices also USD')}${row('Billing', 'Rates, numbering, payment details')}${row('Invoices', 'Template, clients who withhold')}${row('Reminders')}${row('Tax', 'On · individual')}</div>`;
const R = `${head('Mama Mboga stall', 'Retail')}<div class="card"><div class="cap">Space settings</div>${row('Accounts', 'Till 5123xx')}${row('Categories')}${row('Payees')}${row('Currency', 'KES')}${row('Sales', 'Products · cash and M-PESA')}${row('Receipts')}${row('Business day', 'Ends 21:00')}${row('Reminders')}${row('Tax', 'Off')}</div>`;
render(page({
  title: 'Space settings',
  lead: 'Rows follow the selected space\'s kind (02 §3). Only existing destinations; Spending priorities is Personal only.',
  cols: [{ label: 'Personal', body: P }, { label: 'Consulting', body: Cn }, { label: 'Retail', body: R }],
  foot: 'Consulting = business + services; Retail = business + products (no new space kinds).',
}), '../intelligence/mockups/03-space-settings.png');
