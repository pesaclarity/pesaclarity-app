# 01 · Current implementation audit

Branch `feat/personal-and-consulting-experience`, cut from `origin/dev` at
`8998d9c` (v0.5.26 on Play, schema 87). Every reference is `file:line` on
that commit. Nothing in `lib/` was changed for this audit.

"Consulting space" in this document means what the code means by it: a
space with `SpaceKind.business` whose `businessSetupProvider.sells` is
`BusinessSells.services`. There is no `SpaceKind.consulting`
(`lib/src/domain/spaces/space.dart:19-26`).

## 1. Personal Home

Home is one screen for every space kind: `HomeScreen`
(`lib/src/features/home/presentation/home_screen.dart:84`). For a personal
space it renders `PersonalHome` (`home_screen.dart:150`); for any other
kind it builds the business/household column inline (`home_screen.dart:113-148`).

`PersonalHome` (`lib/src/features/home/presentation/personal_home.dart:51-125`)
lays out, top to bottom:

| Order | Widget | Ref | What it shows |
|---|---|---|---|
| 1 | `SupportHomeCard(thanksOnly)` | `personal_home.dart:73-76` | thanks for a gift |
| 2 | **`NeedsYouCard`** | `personal_home.dart:78`, `needs_you_card.dart:40-185` | unsorted money in, "Is this your salary?", **"Book balance is off"** |
| 3 | **`_SafeToday`** (Safe to spend today) | `personal_home.dart:79`, `:263-327` | the hero figure |
| 4 | `WithinDailyAmountCard`, `YourWeekCard`, `ForYouShelf` | `personal_home.dart:80-82` | |
| 5 | **`YourYearHomeCard`** (annual story) | `personal_home.dart:83`, `wrapped/presentation/your_years_screen.dart:55-83` | Dec 1 – Jan 31 only |
| 6 | **`BalanceWarningLine`** | `personal_home.dart:84`, `balances/presentation/balance_warning.dart:18-80` | amber "M-PESA does not add up · KES n unaccounted" |
| 7 | "Since payday / This month" + `_InOutCard` | `personal_home.dart:85-98` | |
| 8 | `CashBelowZeroCard`, `WhatWasThisCard`, `ReviewSpikeCard`, budget alerts | `personal_home.dart:100-109` | "real problems, each on its own" |
| 9 | Things to sort row, new-user card, Coming up | `personal_home.dart:110-123` | |

Findings:

- **Routine reconciliation sits above Safe to spend.** `NeedsYouCard` is
  deliberately placed first ("What needs the person first, above every
  figure (mockup 01)", `personal_home.dart:77`). Its third item is
  `Book balance is off` for every account where
  `a.check.needsALook` (`needs_you_card.dart:88-107`).
- **The same condition is shown twice, with different rules.**
  `BalanceWarningLine` sits directly under the annual-story card and reads
  `BalancesOverview.off` = accounts whose *latest* checkpoint does not add
  up (`balances_providers.dart:170-174`). `NeedsYouCard` reads
  `needsALook` = *any gap ever* (`balance_check.dart:146`). So:
  - when the latest checkpoint is off, both show (duplicate);
  - when only an old checkpoint was off, only `NeedsYouCard` shows, and it
    keeps showing forever (see `02-mpesa-reconciliation-rca.md`, proven
    by test).
- Safe to spend: `homeSafeProvider` → `_SafeToday` handles unknown
  balance, below zero (Fuliza wording), pay-cycle and monthly budget
  (`personal_home.dart:263-327`). It is computed independently of the
  balance check, so reconciliation warnings do not change the figure.
- The year story also auto-opens once in December from the shell
  (`openYourYearOnce`, `your_years_screen.dart:104-112`, called at
  `routing/app_shell.dart:227`). It carries no reconciliation text itself;
  the duplication "around the annual story" is the `BalanceWarningLine`
  immediately after it.
- Detailed reconciliation lives at `AppRoutes.balanceCheck`
  (`BalanceCheckScreen`, `features/balances/presentation/balance_check_screen.dart`),
  with per-gap hints and one-tap fixes (`balance_check.dart:30-62`). Both
  Home warnings link there; it must stay reachable.
- Other places that also show balance warnings: Messages to check
  (`BalanceWarningCards`, `balance_warning.dart:84`).

## 2. Navigation shell per space kind

- Branch order: `ShellBranch` (`routing/app_shell.dart:33`), built by
  `StatefulShellRoute.indexedStack` at `routing/app_router.dart:260-263`.
- Tab sets (`routing/app_shell.dart`):
  - `personalTabs` (`:37-74`): Home, Activity, Plan, Goals, Insights. Used
    by **every non-business kind** (household, savings group, rental, farm,
    other) via `tabsFor` (`:162-167`).
  - `businessTabs` (`:76-111`): Today, Money, People, Stock, Insights.
  - `serviceTabs` (`:116-142`): Today, Clients (People branch), **Time**
    (Stock branch), **Invoices** (Money branch), Insights.
- Branch reuse for services is done by `ForServices`
  (`app_shell.dart:146-158`):
  - Money branch root: `ForServices(services: InvoicesScreen(), other: MoneyScreen())`
    (`app_router.dart:626-630`). Books stay at `/money/book`.
  - Stock branch root: `ForServices(services: TimeScreen(), other: StockScreen())`
    (`app_router.dart:710-714`).
  - People branch root: `PeopleScreen` for everyone (`app_router.dart:643`).
- **The consulting engine is mounted under the Stock branch**:
  `/stock/consulting/home`, `/timesheet`, `/expenses`, `/invoices`,
  `/client/:id`, `/client/:id/to-invoice`, `/client/:id/new-engagement`,
  `/engagement/:id`, `/new-invoice`, `/invoice/:id`, `/invoice/:id/package`,
  `/reconciliation`, `/template`, `/legacy`
  (`app_router.dart:778-855`; `AppRoutes.consultingHome = '/stock/consulting/home'`,
  `app_routes.dart:280`). The only in-app entry to Consulting Home found is
  a button on the timesheet (`consulting/presentation/timesheet_screen.dart:113`).
- The "Today" tab for services is the generic `HomeScreen` business column
  (`home_screen.dart:113-148`): space summary (profit), `AppNoticeCards`,
  `_QuickButtons(services: true)` (`:136`, `:249-300`, which pushes
  `AppRoutes.newInvoice()` – the **older** invoice maker), `_HoursCards`
  (`:577`), `WaitingPaymentsCard`, then generic business cards. It is not
  `ConsultingHomeScreen` (`consulting/presentation/consulting_home_screen.dart:32`).
- Tax lives at `/insights/tax` (`app_router.dart` insights branch); Books at
  `/money/book`; Expenses at `/stock/consulting/expenses`. There is no
  "More" tab.

## 3. Add button

`MainAddButton` (`features/home/presentation/add_menu.dart:83-131`) sits
beside the tab bar on every tab (`app_shell.dart:324`).

- `business = activeSpace.kind == SpaceKind.business` (`add_menu.dart:91`).
- On tap: `business ? context.push(AppRoutes.sell) : …showAddMenu…`
  (`add_menu.dart:116-120`); tooltip "Sell" (`:94-98`).
- `AppRoutes.sell` → `SellScreen` (`app_router.dart:205-206`,
  `features/sales/presentation/sell_screen.dart`), the POS amount pad.

**Why Consulting opens the POS amount screen:** the check is on
`SpaceKind.business` only; `BusinessSells.services` is never consulted in
`MainAddButton`, although the shell already distinguishes services for its
tabs (`app_shell.dart:241-247`). A consultant therefore gets "Sell".

`showAddMenu` (`add_menu.dart:17-77`) has Add a transaction, Pay yourself /
Put money in (business), Import a statement (if a PDF engine exists). It is
reachable from business only through other buttons ("More ways to record").

## 4. Clients and vendors

- Canonical client table: `Clients` (`data/database/tables.dart:2144-2176`)
  with name, KRA PIN (CHECK on shape), email, phone, address, default
  currency, due days, withholding rate, grace days, notes, `createdAt`,
  **`archivedAt`** (already present).
- Merges: `ClientMerges`, `ClientMergeMoves`, `ClientMergeDismissals`
  (`tables.dart:2178`, `:2193`, `:2776`); repository
  `ConsultingClientsRepository` with suggestions, impact, merge and 30-day
  undo (`data/repositories/consulting_clients_repository.dart:205-390`).
- Creation: `ConsultingBillingRepository.addClient`
  (`data/repositories/consulting_billing_repository.dart:48-71`) has **no
  UI caller** (grep of `addClient(` in `lib/`). Clients are otherwise
  created by the schema-73-era backfill from names on contracts,
  engagements, hour entries and invoices (`data/database/app_database.dart:1005-1029`).
- The **Clients tab** is `PeopleScreen` (`features/people/presentation/people_screen.dart:30-97`),
  which lists `customersProvider` (credit sales owing) with the empty text
  "Clients who pay later show here … Sell on credit to add one."
  (`people_screen.dart:166-170`). Clients without a debt do not appear;
  there is no create, edit, search or archive here.
- `ClientWorkspaceScreen` (`consulting/presentation/client_workspace_screen.dart:18`)
  and `clientWorkspaceProvider` (`consulting/application/client_providers.dart:76`)
  exist (mockup 05) and are reachable only by `/stock/consulting/client/:id`.
- **Vendors:** no vendor/supplier entity. Suppliers exist as (a) free text
  `ReimbursableExpenses.supplier` (`tables.dart:2261`), (b) retail supplier
  debts in `Debts` shown on People › Suppliers (`people_screen.dart:218`,
  `/people/supplier/:id`), (c) `Payees` for categorisation
  (`tables.dart:149`). `Contacts` (`tables.dart:1283`) keeps reminder
  phone numbers by name.
- Space isolation: each space has its own encrypted database
  (`data/database/space_databases.dart:215`), so every table above is
  already per-space.

## 5. Time, engagements, projects, milestones

- `HourEntries` (`tables.dart:1364-1427`): client text + `clientId`,
  `contractId`, `engagementId`, `projectId`, `engagementProjectId` (v87),
  `day`, `minutes`, `billable`, `invoiceId` (null until billed),
  `timerStartedAt`, `approvedAt`, rate snapshot fields
  (`rateId`, `rateSnapshotMinor`, `rateCurrency`, `rateUnit`,
  `minutesPerDaySnapshot`). No start/end time columns.
- `Contracts` (`tables.dart:1432`), `Engagements` (`:1479`), `Milestones`
  (`:1506-1517`: name, percent or amount, `doneOn`, `invoiceId`),
  `EngagementProjects` (`:1533`), `ContractProjects` (`:1551`),
  `BillingRates` (`:2207`, effective-dated), `RetainerSchedules` (`:2793`).
- Screens: Time tab `TimeScreen` (`contracts/presentation/time_screen.dart:29`),
  `TimesheetScreen` with Week/Month segments only
  (`consulting/presentation/timesheet_screen.dart:141`), `HoursScreen`,
  `EngagementScreen`, `NewEngagementScreen`, `RetainerScreen`, `JobScreen`.
  No day view or calendar grid; no start/end entry.
- Duplicate-billing guard today: `hour_entries.invoice_id` set at issue;
  issued invoices keep FX and rate snapshots (`FxSnapshots`, `tables.dart:2348`).

## 6. Invoices

There are **two invoice front ends** over the invoices tables:

| | Older ("make invoice") | Consulting billing engine |
|---|---|---|
| List | `InvoicesScreen` (`features/invoices/presentation/invoices_screen.dart:45`) | `ConsultingInvoicesScreen` (`consulting/presentation/invoices_screen.dart:47`) |
| Where | Invoices tab for services (`app_router.dart:626-630`), `/people/invoices` | `/stock/consulting/invoices` only |
| Filter | `_Filter` all / unpaid / paid in a `ChoiceMenu` (`invoices_screen.dart:33-40`, `:84-88`, `:134-139`) | `InvoiceStatus?` chips (`consulting/.../invoices_screen.dart:59-67`, `:117-121`) incl. overdue derived from due date |
| Create | `MakeInvoiceScreen` (`/people/invoices/new`) | `NewInvoiceScreen`, `TimeToInvoiceScreen`, `InvoiceRatesScreen`, `PackageScreen` |

No client, currency, period or text search filters in either list.

## 7. Imports

- Only **statement** import: `StatementImportScreen` at `/home/import`
  (`app_routes.dart:33`, `app_router.dart:283-285`), recorded in `Imports`
  (`tables.dart:858-887`: account, file hash, period, counts, reconciliation gap).
- No client/vendor import. Building blocks present: `file_selector`
  (pubspec), `archive` (zip, i.e. xlsx container), `core/export/csv_encoder.dart`,
  `core/export/xlsx_encoder.dart` (export only, no decoder).
