# Experience mockups (synthetic data, design only)
Dashed green outline = new. Generated with `node ../genNN.js` from `docs/audit/experience/` using `../mockkit.js` (Playwright). No app code built.

- **01-personal-home.png** (gen01.js) — A today: "Book balance is off" above Safe to spend plus a second warning under the year story; B proposed: Safe to spend first, one compact Financial health section below; C critical-only banner.
- **02-consulting-home-add.png** (gen02.js) — Consulting Home (outstanding and received per currency, unbilled work, engagements, tabs Home/Clients/Work/Invoices/More); Consulting Add sheet with 8 actions; Add behaviour per space.
- **03-clients.png** (gen03.js) — Clients list with search/archived/import, New client sheet, client workspace (balance, engagements, unbilled, profitability).
- **04-work-calendar.png** (gen04.js) — Day, Week, Month views and the entry sheet (duration / start–end / timer, billable, rate snapshot). Start–end needs schema V3.
- **05-vendors.png** (gen05.js) — Vendors list, vendor detail, optional vendor link on an expense. Needs schema V1.
- **06-import.png** (gen06.js) — Template and file, column mapping, preview with duplicates (Skip / Merge) and errors, summary with undo. Undo needs schema V2.
- **07-invoices.png** (gen07.js) — Billing-engine invoice list with status chips, client/currency/period filters and search; filter sheet.
