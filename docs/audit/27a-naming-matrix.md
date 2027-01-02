# 27a. Naming matrix

Display text only. No database field, route, setting key, Firefly category or
stable id changes. "Keep" rows are deliberate: same word, different meaning.

| Current | New | Where it changes | Where it stays (different meaning) |
|---|---|---|---|
| Net cash flow | Income and spending balance | Personal Your year card (`wrapped_cards.dart` 536, 540) | Business Your year keeps a cash label until HX-61 lands |
| Sales (all revenue) | Revenue | Business Home hero (`home_screen.dart:747`), Money (`money_screen.dart:237`), tax screen, Ask answers | Stock and report item columns that are genuine sales; Insights already says Sales only when income equals sales |
| In (business revenue) | Revenue | `business_insights_screen.dart:207` | Direction filter, week-by-week and report cash columns |
| Record income / Record expense | Record money in / Record money out | Plus menu | — |
| Fuliza (a draw) | Fuliza borrowing | `ledger_labels.dart:14`, `export_tables.dart:365` | Debt type, gap cause, account name |
| Worth | Net account balance | `balance_text.dart:36` | "What the business is worth" in reports |
| What you owe | Outstanding debt | Debts screen, Fuliza sheet, transaction actions, delete impact | Supplier payable on the waiting card (`waiting_payments_card.dart:195`) |
| Said KES … | Reported balance: KES … | `balance_text.dart:27` | — |
| Lineage gaps | Historical balance differences | Needs you card | — |
| More for this space | Space settings | Profile | — |
| More app settings | General | Profile | — |
| Business or personal | Transaction routing | Profile, screen title, read-again card, institution list | — |
| Space accounts | Account ownership | Screen title, rows | Approved; replaces the earlier "Space accounts" |
| No space | Unassigned accounts | Group heading | "No space yet" choice row |
| My accounts | Accounts | Titles, breadcrumbs, search keywords | — |
| Add or remove accounts | Manage accounts | Choose accounts, settings, savings | — |
| Opens in | Default space | Manage spaces | Export sheet |
| Also | Additional settings | Profile, manage spaces | — |
| You (financial settings) | Financial preferences | Profile | — |
| Change (accounts section) | Account management | My accounts settings section | "Change" buttons |
| Look (invoice) | Appearance | Invoice template, document settings | App appearance sheet (already "Appearance") |
| Ask settings help text | AI assistant | Ask settings group and help | The Ask bar itself keeps "Ask" |
| Things to sort | Review centre | Title, Home link, sorting screens | — |
| Not yet sorted | Unclassified transactions | Screen, Your year | Firefly category name (sync output) |
| Messages to check | Message review | Inbox, Needs you, message rules | — |
| Unread messages | Unrecognised messages | Needs you card | Approved over the brief's "Unrecognised transactions": these are messages not yet read as transactions |
| Sorting | Review settings | Profile | — |
| Skipped | Deferred items | Titles | "Skipped" in snackbars |
| It's not money | Not a transaction | Sheet | — |
| Ignore all like this | Ignore similar messages | Sheet, rules | — |
| Review (Leakage) | Leakage review | Screen title | Other Review buttons |
| Recently deleted | Deleted transactions / Deleted spaces | Activity screen / manage spaces | — |
| New client, engagement, vendor, budget, goal | Create client, … | Plus menu, screen titles | — |
| New subscription | Add subscription | Plus menu | — |
| Bought | Record purchase | Plus menu, Home action, records sheets | Stock quantity column, waiting card |
| Got paid | Record payment received | Plus menu, Home, records sheet | Statement column |
| Paid a supplier | Record supplier payment | Plus menu, records sheet | — |
| Money lent | Record loan given | Plus menu action | Category name, Ask, Firefly |
| Make a report | Create report | Report screen | — |
| Add a space | Create space | Add space, spaces sheet, manage spaces | — |
| My daily pace | Daily spending limit | Plan | — |
| Protect first | Reserved funds | Plan | — |
| Money comes in | Income schedule | Plan | — |
| Make it last until | Planning period | Plan | — |
| Money in to match | Payment reconciliation | Consulting Home | — |
| Late invoices | Overdue invoices | Consulting Home | — |
| Package | Invoice package | Package screen, invoices | — |
| Time to invoice | Invoice preparation | Screen | — |
| Do next | Pending actions | Consulting Home | — |
| Owed by | Outstanding receivables | Consulting Home | Your year "Owed by customers" |
| Your years | Annual reviews | Screen, card | "Your year" stays |
| Compare with a friend | Annual comparison | Compare screen, share sheet | — |
| What to send (Firefly III) | Sync settings | Firefly screen | — |

Kept as is: Home, Today, Activity, Plan, Goals, Insights, Money, People,
Stock, Financial health, Safe to spend, Net worth, Appearance, Report issue,
Your year, and the Begging category.

Every renamed screen title also updates the settings search keywords.
