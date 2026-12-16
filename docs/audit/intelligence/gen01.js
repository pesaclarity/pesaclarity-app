// Intelligence mockup 01: Settings. Synthetic data.
const { page, render } = require('../mockkit');
const row = (l, d, v = '›') => `<div class="row"><div><div class="lbl">${l}</div>${d ? `<div class="det">${d}</div>` : ''}</div><span class="val">${v}</span></div>`;
const A = `<div class="title">Profile</div><div class="sub">36 rows, one list</div>
<div class="card">${row('Spaces', 'Settings, clear or delete')}${row('My accounts')}${row('Balances')}${row('How money comes in')}${row('Payees')}${row('Categories')}${row('Sorting')}${row('Base currency', 'KES')}${row('Look')}${row('Subscriptions')}${row('Ask')}${row('Export data')}<div class="note">… Backup, Storage, Privacy, Build, Show Ask bar, Model engine, Security, Reminders, Habits, Tax</div></div>`;
const B = `<div class="title">Settings</div>
<div class="card">${row('Wanjiku Kamau', 'Signed in · wanjiku@example.com')}</div>
<div class="card new"><div class="cap">Space</div>${row('● Wanjiku personal', 'Personal · switches the whole app', '▾')}</div>
<div class="card new"><div class="cap">Space settings</div>${row('Accounts', 'M-PESA, KCB, M-Shwari')}${row('Categories', '13 · 2 archived')}${row('Income sources')}${row('Spending priorities', '9 categories set')}${row('Currency', 'KES')}${row('Tax', 'Tax computation off')}</div>
<div class="card new"><div class="cap">App settings</div>${row('Appearance')}${row('Notifications')}${row('Language & region', 'Africa/Nairobi')}${row('Privacy & security', 'App lock on')}${row('Data & backup', 'Last backup today 07:10')}${row('Integrations')}${row('AI assistant')}</div>
<div class="card new"><div class="cap">Support</div>${row('Help & feedback')}${row('Support Pesa Clarity')}${row('About', 'v0.5.27 (412)')}</div>`;
render(page({
  title: 'Settings',
  lead: 'Profile becomes <b>Settings</b>: profile, one space switcher, settings for the selected space, app settings, support. Operational screens (Balances, Sorting, Subscriptions) leave Settings. <b>Dashed green outline = new.</b> Synthetic data.',
  cols: [{ label: 'A · Today', body: A }, { label: 'B · Proposed', body: B }],
  foot: 'Route /home/profile kept. Every common preference within two steps. Needs navigation approval. See 02-settings-hierarchy.md.',
}), '../intelligence/mockups/01-settings.png');
