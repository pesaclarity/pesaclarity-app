# 04 · Application-wide naming audit

Rule (brief §4, owner): titles and sections are short nouns or noun phrases;
actions are verbs; no title begins with How, What or Where. Questions are
fine as *prompts inside* a sheet when the user must answer (kept, marked
"prompt").

## 1. Titles and section headings to change

| Current | Proposed | Kind | Source |
|---|---|---|---|
| Profile (screen title) | Settings | Screen | `profile/presentation/profile_screen.dart:381` |
| How money comes in | Income sources | Row | `profile_screen.dart:131` |
| Look | Appearance | Row | `profile_screen.dart:192` |
| Base currency | Currency | Row | `profile_screen.dart:158` |
| Backup and restore | Data & backup (section); row stays "Backup and restore" | Section | `profile_screen.dart:229` |
| Export data | Export | Row | `profile_screen.dart:214` |
| Import a statement | Import statement | Row | `profile_screen.dart:221` |
| Show Ask bar / Show Ask | Show Ask | Toggle | `ask/presentation/show_ask_bar_tile.dart:15`, `ask/presentation/ask_strings.dart:50` |
| Ask settings | AI assistant | Screen | `ask_strings.dart:46` |
| Build | About | Row | `profile_screen.dart:284` |
| Track my tax | Tax computation | Toggle | `tax/presentation/tax_opt_in_card.dart:18` |
| Track my tax? | Turn on tax computation? | Dialog | `tax_opt_in_card.dart:24` |
| Open the Tax centre | Open Tax | Action | `tax_opt_in_card.dart:35` |
| New invoice | Create invoice | Screen | `invoices/presentation/make_invoice_screen.dart:310,348`; `consulting/presentation/time_to_invoice_screen.dart:57`; `consulting/presentation/new_invoice_screen.dart:79` |
| New client | Create client | Action | `consulting/presentation/consulting_add_menu.dart:114` |
| New engagement | Create engagement | Action | `consulting/presentation/client_workspace_screen.dart:179` |
| What changed | Changes | Section | `insights/presentation/insights_screen.dart:280` |
| What is it? | Summary | Section | `consulting/presentation/legacy_report_screen.dart:98` |
| What will happen | Effect | Section | `consulting/presentation/client_workspace_screen.dart:372` |
| What this does | Effect | Section | `plan/presentation/mark_paid_sheet.dart:36` |
| Where it went | Breakdown | Section | `balances/presentation/balance_text.dart:232` |
| How people pay | Payment methods | Section | `business_insights/presentation/business_insights_screen.dart:248` |
| How to pay | Payment details | Row | `documents/presentation/document_settings_screen.dart:203` |
| What it costs | Costs | Row | `support/presentation/support_screen.dart:212` |
| Financial Health Index | Financial health | Section | `insights_screen.dart:256` (shorter, matches Home) |

Concurrent experience work owns the consulting strings above (New client,
New engagement, New invoice). They are listed for consistency; the change
is theirs to make (no edit here).

## 2. Kept on purpose (prompts that ask the user)

| String | Why kept | Source |
|---|---|---|
| What was this? | A question the user answers; a noun would hide the ask | `payees/presentation/transaction_sheet.dart:337`, `income/presentation/what_was_this_sheet.dart:70`, `home/presentation/home_cards.dart:58` |
| What was this payment? | same | `close/presentation/close_day_screen.dart:113` |
| What do you sell? / How do you charge? | onboarding questions | `spaces/presentation/business_setup_screens.dart:42,169` |
| Why we ask | link label | `onboarding/presentation/about_you_screen.dart:174` |

Recommendation: shorten the last to "Reason" only if the owner wants
the rule applied to links too (Challenge C-6).

## 3. Subtitles

Subtitles are explanatory text; brief §4 says do not remove useful
explanation. Those starting "What ..." (`profile_screen.dart:123,245`,
`reminders_settings_card.dart:83`, `manage_spaces_screens.dart:217`) stay,
rewritten only where wordy: "What you skipped, to sort later" → "Skipped
items to sort".

## 4. Same operation, different words

| Operation | Variants found | Proposed |
|---|---|---|
| Create | New, Add, Make | Create (objects), Add (an item to a list) |
| Space creation | Add a space | Create space |
| Remove | Delete, Remove, Clear | Delete (permanent), Archive (reversible) |
| Tax area | Tax centre, Tax, Tax settings | Tax |
| Ask | Ask, Ask bar, Ask settings | AI assistant (settings), Ask (feature) |

## 5. Financial terminology

| Term | Issue | Proposed |
|---|---|---|
| Leakages / Leak type | Today means "lifestyle, friends, family, fees, begging" spending (`domain/enums.dart:105`); conflicts with brief's "avoidable" meaning | Leakage = avoidable only (12); Leak type retired (15) |
| Fees | Counted as leakage today | Financial costs (11) |
| Own transfer | Fine; keep | Own transfer |
| Begging | Value-laden category name in default set (`domain/categories/default_categories.dart:118`) | Handouts (06), user decides priority |
| Safe to spend | Keep (established) | – |
