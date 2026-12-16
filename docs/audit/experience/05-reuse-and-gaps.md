# 05 · Reuse and gaps

## Reuse as-is

| Need | Existing piece | Ref |
|---|---|---|
| Safe to spend figure | `homeSafeProvider`, `_SafeToday`, `HeroFigureCard` | `personal_home.dart:263-327` |
| Reconciliation detail and fixes | `BalanceCheckScreen`, `checkAccount`, `GapHint`/`GapFix` | `balance_check.dart` |
| Needs-you list pattern | `NeedsYouItem` / `NeedsYouCard` (re-scoped, moved) | `needs_you_card.dart:20-185` |
| Space-aware tabs | `tabsFor`, `ForServices`, `selectedTabOf` | `app_shell.dart:146-185` |
| Canonical clients, merges, undo | `Clients`, `ConsultingClientsRepository` | `tables.dart:2144`, repo `:205-390` |
| Client creation | `ConsultingBillingRepository.addClient` (no UI yet) | `consulting_billing_repository.dart:48-71` |
| Client workspace | `ClientWorkspaceScreen`, `clientWorkspaceProvider` | `client_workspace_screen.dart:18`, `client_providers.dart:76` |
| Engagements, projects, rates, retainers | `NewEngagementScreen`, `EngagementScreen`, `BillingRates`, `RetainerSchedules` | mockups 20, 21 |
| Time entries + timer + snapshots | `HourEntries`, `TimesheetScreen`, `HoursScreen` | `tables.dart:1364-1427` |
| Time → invoice, duplicate guard | `TimeToInvoiceScreen`, `hour_entries.invoice_id`, atomic issuance | mockup 07 |
| Invoices engine | `ConsultingInvoicesScreen` + status derivation, payments, write-offs, FX snapshots, packages, eTIMS | `consulting/presentation/*` |
| Expenses / reimbursables | `ExpensesScreen`, `ReimbursableExpenses`, `ExpenseAllocations` | `tables.dart:2252`, `:2319` |
| Consulting dashboard data | `ConsultingHomeScreen` (do next, owed by age per currency, WHT) | `consulting_home_screen.dart:32` |
| Tax, Books, Reports | `TaxScreen`, `MoneyScreen`, `MakeReportScreen` | router |
| File pick / export | `file_selector`, `csv_encoder.dart`, `xlsx_encoder.dart`, `archive` | `lib/src/core/export/` |
| Per-space isolation | one encrypted DB per space | `space_databases.dart:215` |
| Mockup kit | `docs/audit/mockkit.js` | |

## Missing capabilities

| Gap | Size | Schema? |
|---|---|---|
| Home: current-vs-historical split for warnings; single Financial health section | S | no |
| `AccountCheck.currentGap`, `sinceLastCheckpoint`; wording change | S | no |
| KCB M-PESA parser rule (ujumbe) | S | no (pack bump) |
| Consulting Add menu; services check in `MainAddButton` | S | no |
| Consulting tab roots (Clients list, Work, More) | M | no |
| Clients list: create/edit/search/archive without a sale | M | no (archive exists) |
| Vendors entity + list + link from expenses | M | **yes** (V1) |
| Import clients/vendors: template, xlsx/csv decode, mapping, preview, duplicates, merge/skip, transactional commit, summary | L | **yes** (V2, import batches for undo/audit) |
| Calendar work log Day/Week/Month, start–end, bulk entry | M | **yes** (V3: start/end, description already `what`) |
| Invoice list filters: client, currency, period, search | S | no |
| Client workspace sections: documents, profitability | M | no (reads existing) |
| Milestone add from Add menu | S | no |
