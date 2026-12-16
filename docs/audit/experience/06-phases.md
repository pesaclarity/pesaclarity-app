# 06 · Implementation phases (after approval)

All on `feat/personal-and-consulting-experience`, one draft PR into `dev`,
atomic Conventional Commits. Each phase ends with `flutter analyze`,
`flutter test`, `tool/check --fast`, `tool/accessibility.sh`, evidence in
`docs/audit/13-test-execution-results.md`. No release without owner OK.

| Phase | Scope | Schema | Gate |
|---|---|---|---|
| **A · M-Pesa semantics** | `AccountCheck.currentGap` / `sinceLastCheckpoint`; Home uses current state only; history listed in Balance check as "Earlier differences"; `missed` wording; tests in 08 §1 flip from characterisation to regression | none | approve RCA §6 |
| **B · Personal Home hierarchy** | Safe to spend first; remove `NeedsYouCard` balance item and `BalanceWarningLine` from Home; one compact "Financial health" section below in/out; critical-only banner rule | none | approve mockup 01 |
| **C · Consulting Add + navigation** | services-aware `MainAddButton` and Consulting Add sheet; tab roots Home/Clients/Work/Invoices/More via `ForServices`; old paths kept | none | approve 03 + mockup 02 |
| **D · Clients** | Clients list (create, edit, search, archive, restore), uses `addClient`; workspace sections (contact/billing, engagements, projects & milestones, time, invoices & payments, reimbursables, documents, profitability) | none | approve mockup 03 |
| **E · KCB M-PESA + fixtures** | ujumbe rule from a redacted owner sample; pack pin bump; reversal/out-of-order fixtures | none | owner sample |
| **F · Invoices filters** | status + client + currency + period + search on `ConsultingInvoicesScreen`; per-currency totals | none | approve mockup 07 |
| **G · Work calendar** | Day/Week/Month, entry sheet (duration / start–end / timer), bulk entry, billed/unbilled, monthly invoice from the month | V3 | approve V3 + mockup 04 |
| **H · Vendors** | table, list, link from expenses, More › Vendors | V1 | approve V1 + mockup 05 |
| **I · Import** | template download (csv/xlsx), xlsx decode via `archive`+`xml`, mapping, validation, duplicates, merge/skip, one-transaction commit, summary, undo | V2 | approve V2 + mockup 06 |
| **J · Regression and readiness** | full suite, migration tests 87→90 on a copy of a synthetic v87 DB, screenshots | – | – |

A–F need no schema change and can ship first if the owner wants a smaller
release.
