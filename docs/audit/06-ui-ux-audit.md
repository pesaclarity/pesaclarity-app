# 06 — UI/UX audit (UX-xx)

## Method

- Rendered the app's real widgets with the repo's screenshot harness (`test/screenshots/harness.dart`) in its accessibility mode: 390×844 logical phone at 3x, light + dark (+ high contrast at 1x), text scale 1.0/1.3/1.5/2.0. Command:
  `flutter test test/screenshots/{personal,business,contract,engagement,invoice_payment}_screens_test.dart --dart-define=ACCESSIBILITY=true --dart-define=ACCESSIBILITY_SHOTS=true --dart-define=ACCESSIBILITY_OUT=/home/user/ota/audit-shots`
- Output: 280 PNGs + `contrast.jsonl` (112 readings, **all pass**) + `shortened.jsonl` (130 text-cut reports) in `/home/user/ota/audit-shots/` (not in the repo). File pattern `<screen>-<theme>-<scale>x.png`, e.g. `home-dark-2.0x.png`.
- Result: 270 pass, 1 fail (`home at 1.0x text (light)`), which passed on isolated re-run → flaky first test of the file, not a layout defect.
- Screens captured: personal `home`, `home-new-user`, `home-things-to-sort`, `plan`, `goals`, `debts`, `insights`, `insights-past-month`; business `today`, `money`, `people`, `stock`, `sell`, `sell-keypad`, `pay`, `receipt`, `close-day`, `tax`; consulting `contract`, `contract-time`, `contract-invoice`, `how-you-charge`, `retainer-contract`, `retainer`, `job`, `job-form`, `invoice-payment`, `invoice-payment-choose`.
- Not captured (no harness fixture): Activity list, Accounts, services-business shell (Clients/Time/Invoices tab bar), Make invoice, Log hours sheet, offline/error states. Findings on those are from code and marked as such.

## Existing navigation (evidence)

| Space | Tabs (`lib/src/routing/app_shell.dart`) | Notes |
|---|---|---|
| Personal | Home · Activity · Plan · Goals · Insights (:37-72) + centre "+" | Accounts at `/home/profile/accounts` (avatar → Profile → Accounts, depth 2, `app_routes.dart`); Tax at `/insights/tax`. |
| Business (products/mixed) | Today · Money · People · Stock · Insights (:76-111) | `today-light-1.0x.png`, `people-light-1.0x.png`. |
| Business (services only) | Today · Clients · Time · Invoices · Insights (:117-143) | Time = Stock branch, Invoices = Money branch via `ForServices` (`app_router.dart:608,692`). Only when `sells == services` (:156). |

### Proposed navs vs existing

| Proposal | Existing equivalent | Assessment |
|---|---|---|
| Personal: Home / Activity / **Accounts** / Plan / More | Home / Activity / Plan / **Goals** / **Insights** | Accounts is depth 2 today, while Goals and Insights hold a tab each. Insights duplicates Home figures (safe-to-spend vs "Left this pay cycle", `insights-light-1.0x.png`). Moving Accounts up and folding Goals+Insights+Profile into More is supported by depth evidence; risk: Goals is a primary motivator in the onboarding copy. Verdict: reasonable, test with users. |
| Consulting: Home / Clients / **Work** / **Money** / More | Today / Clients / **Time** / **Invoices** / Insights | Near 1:1. "Work" would hold Time + Jobs + Retainers (today jobs/retainers are inside Time via the briefcase icon, `contract-time-light-1.0x.png`). "Money" would combine Invoices + payments + books (today books are at `/money/book` behind Home, `home_screen.dart:324`). Strongest gain: one place for receivables. Requires CW-02 fix so mixed businesses get it. |

Both: **Product proposal — needs owner mockup approval.**

## Findings

### UX-01 — Consulting nav only for "services-only" businesses
- Severity: Medium · Status: Verified defect (design) · Refs `app_shell.dart:156,160-166`. Same as CW-02. A business that also sells goods sees Stock/People and must dig for Time and Invoices. Evidence: `today-light-1.0x.png` (products shell) vs contract fixtures.

### UX-02 — Same screen reachable from two branches
- Severity: Low · Status: Usability observation · Refs `app_routes.dart` `invoices = '/people/invoices'` and Money-branch `InvoicesScreen` (`app_router.dart:608-611`); People screen "Invoices" chip (`people_screen.dart:59`, visible in `people-light-1.0x.png`).
- Back navigation and selected tab differ by entry path; "Clients" tab label but route `/people`; "Time" tab on `/stock/hours`. Terminology leaks (deep links, analytics).

### UX-03 — Inconsistent money formatting across screens
- Severity: Medium · Status: Verified (screenshots + `core/money/money_format.dart:8-31`)
- `formatMoney` drops minor units when zero, so one screen mixes `KES 903.20` and `846` (`home-dark-2.0x.png`), `1,969.37` beside `114,347` (`tax-light-1.0x.png`), `1,593.75` beside `1,000` (`contract-invoice-light-1.0x.png`). Some amounts carry a currency code, most do not (`plan-light-1.0x.png` "106,500 planned"; `people-light-1.0x.png` "2,500"). Negative shown as `-220.31` and `-4,993` without currency (`invoice-payment-light-1.0x.png`).
- Expected: per-screen rule — currency on totals, fixed decimals within a column, true minus sign.
- Regression: golden/unit test that a column of amounts has uniform decimals.

### UX-04 — Text cut at large text sizes
- Severity: Medium · Status: Verified (`shortened.jsonl`)
- Row names cut at 1.3x+ on `money` ("Stock and supplies · FRESH FARM SUPPLIES", `shared/widgets/marks.dart:375`), `receipt` (1.3–2.0x), `pay` and `sell` (2.0x). See `money-light-1.3x.png`, `receipt-light-2.0x.png`. The harness reports but does not fail these (only overflow fails).

### UX-05 — 2x text: hero cards push all content below the fold
- Severity: Medium · Status: Usability observation · `home-dark-2.0x.png`: the date wraps to 2 lines, Safe-to-spend card fills ~35% of height, only one more card visible. `invoice-payment-light-2.0x.png`: the summary paragraph takes the full first screen before the first input. A stray vertical label is drawn at the left edge of the "0 days within your daily amount" card in `home-dark-2.0x.png` (needs a look; possibly a sparkline placeholder squeezed to zero width).

### UX-06 — Wide tables scroll sideways with no hint
- Severity: Low · Status: Usability observation · `contract-time-light-1.0x.png`: the fourth project column is cut ("H…") at 390 pt with no fade or scroll hint. At 2.0x it shows two columns.

### UX-07 — Payment screen reads as prose, not a form
- Severity: Low · Status: Usability observation · `invoice-payment-light-1.0x.png`: inputs are underlined text with long sentence labels ("Arrived, less what banks on the way kept"); the confirm action is below the fold. Good: shows FX breakdown, bank costs, CBK rate.

### UX-08 — Empty states explain but block
- Severity: Low · Status: Usability observation · `home-new-user-light-1.0x.png`: "Shows once your messages have been read and Plan has a budget" inside the red hero; Money in/out/Difference show `0` instead of "—". Two CTAs ("Read my messages", "Add by hand") are good. No shared empty-state widget: 59 files use `ErrorView`, 72 `LoadingView`, 0 a common empty view (grep in `lib/src/features`), so empty copy and layout vary per screen.

### UX-09 — No undo/void for financial documents
- Severity: High · Status: Verified (code) · No delete/void/credit-note for invoices and no unapply for payments (`invoices_repository.dart:71-98`); see CW-08/CW-10. 24 `confirmDelete` calls elsewhere cover transactions, hours (`log_hours_sheet.dart:107,166`) etc., so destructive confirmations exist where deletion exists.

### UX-10 — Contrast and tap targets pass
- Status: Already resolved / positive · All 112 contrast readings pass, including high-contrast themes; harness enforces min tap targets and button labels (`harness.dart:1-14`). No overflow failures.

### UX-11 — Amount-hiding inconsistent per screen
- Severity: Low · Status: Usability observation · Eye toggle sits on hero cards (`home`, `today`, `tax`) and on page headers (`people`, `plan`, `insights`); unclear whether it hides one card or all amounts (`shared/widgets/amounts_hidden.dart`).

### UX-12 — Offline
- Severity: Medium · Status: Partly confirmed (code) · App is local-first; the only online dependency in money flows is FX rates. With no cached rate, WHT on a foreign invoice is skipped silently (`invoice_payments.dart:359`, CW-11) and `owedTotals` drops the base total (`invoice_providers.dart:160-162`) with only an "approx" flag. No offline banner was found in these flows. Not screenshotted.

### UX-13 — Terminology
| Concept | Terms used |
|---|---|
| Landing tab | Home (personal) / Today (business) |
| Counterparties | People / Clients / Customers (`people_screen.dart:44,53,141`) |
| Time | Time (tab) / Hours (route, sheet) / days worked |
| Receivables | They owe you / Waiting for payment / Owed / On credit |
Status: Usability observation, Low. Proposal: glossary + one term per concept per space type. **Product proposal — needs owner mockup approval.**
