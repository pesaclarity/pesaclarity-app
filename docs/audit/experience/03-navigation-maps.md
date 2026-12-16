# 03 · Navigation maps: existing vs proposed

Navigation redesign is an approval gate (AGENTS.md). Nothing here is built.

## Existing (v0.5.26)

```
Personal / household / savings group / rental / farm / other   (personalTabs, app_shell.dart:37)
  Home ─ Activity ─ Plan ─ Goals ─ Insights           [+] Add or import (showAddMenu)

Business, sells products or both                    (businessTabs, app_shell.dart:76)
  Today ─ Money ─ People ─ Stock ─ Insights           [+] Sell  → /sell (POS amount)

Business, sells services ("Consulting")             (serviceTabs, app_shell.dart:116)
  Today ─ Clients ─ Time ─ Invoices ─ Insights        [+] Sell  → /sell (POS amount)   ← wrong
    Today    = generic business HomeScreen column (home_screen.dart:113-148)
    Clients  = PeopleScreen: credit customers only + Suppliers segment
    Time     = TimeScreen (stock branch)
    Invoices = older InvoicesScreen (money branch); Books at /money/book
    Insights = reports; Tax at /insights/tax
  Hidden under /stock/consulting/*: Consulting Home, Timesheet, Expenses,
  Consulting invoices, Client workspace, Engagement, New engagement,
  Time-to-invoice, Invoice rates, Package, Reconciliation, Template, Legacy
```

## Proposed

```
Personal (unchanged tabs)
  Home ─ Activity ─ Plan ─ Goals ─ Insights           [+] Add or import (unchanged)
  Home order changes only (see mockup 01):
    Safe to spend → in/out → Financial health (one compact section) → …

Retail / products / both (unchanged)
  Today ─ Money ─ People ─ Stock ─ Insights           [+] Sell (unchanged)

Consulting (business + sells services)
  Home ─ Clients ─ Work ─ Invoices ─ More             [+] Consulting Add menu
    Home     → ConsultingHomeScreen, extended (mockup 02)
    Clients  → new ClientsListScreen → ClientWorkspaceScreen (existing, extended)
    Work     → new calendar work log (Day/Week/Month) reusing TimesheetScreen/HourEntries
    Invoices → ConsultingInvoicesScreen (the billing engine) with filters
    More     → list: Books (/money/book), Accounts & balances, Expenses,
               Vendors (new), Tax (TaxScreen), Reports (Insights/Make report),
               Invoice template, Reconciliation, Settings
```

### Route plan (no breaking change)

- Keep every existing path working (deep links, notifications, tests).
  New consulting roots are added as **new branch roots selected by
  `ForServices`**, the same mechanism already used (`app_shell.dart:146`):
  - People branch root: `ForServices(services: ClientsListScreen(), other: PeopleScreen())`
  - Stock branch root: `ForServices(services: WorkCalendarScreen(), other: StockScreen())`
  - Money branch root: `ForServices(services: ConsultingInvoicesScreen(), other: MoneyScreen())`
  - Insights branch root: `ForServices(services: ConsultingMoreScreen(), other: InsightsTab())`
  - Home branch root: `HomeScreen` delegates to `ConsultingHomeScreen` for services.
- `/stock/consulting/*` stays as aliases; links inside the app move to the
  new tab roots.
- The older `InvoicesScreen` remains reachable from More › "Simple invoices"
  only if the owner wants it (decision D3).
- Tab label "Work" replaces "Time"; "More" replaces "Insights" for services.

### Add button behaviour per space

| Space | Tap | Contents |
|---|---|---|
| Personal & other non-business | sheet | unchanged (`showAddMenu`) |
| Retail / both | `/sell` | unchanged; "More ways to record" unchanged |
| Consulting | sheet (mockup 02 B) | Log time · New client · New engagement or contract · Create invoice · Record expense · Add milestone · New vendor · Record payment · (secondary) Add a transaction, Pay yourself, Import |

Fix point: `MainAddButton` (`add_menu.dart:91`, `:116-120`) must read
`businessSetupProvider.sells` exactly as the shell does
(`app_shell.dart:241-247`).
