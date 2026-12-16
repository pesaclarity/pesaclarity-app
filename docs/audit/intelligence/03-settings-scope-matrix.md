# 03 · Settings scope matrix

Scopes: **App** (one value for the install, Personal DB via
`mainSettingsRepositoryProvider`), **User** (follows the signed-in person;
none exist today), **Device** (secure store, never in backups unless noted),
**Space** (`app_settings` of each space DB via `appSettingsRepositoryProvider`),
**Account**, **Client/engagement** (rows in space tables).

No row below changes scope. Where a change is recommended it is listed as a
decision (D-n), not applied.

| Existing setting | Existing location | Persistence (key · source) | Current scope | Proposed location | Proposed label | Proposed scope | Space types | Migration |
|---|---|---|---|---|---|---|---|---|
| Space list, active space, open-in | Profile › Spaces; SpacesSheet | `spaces.list` · `spaces/application/spaces_providers.dart:24`; `spaces.kept` | App | Settings › Space switcher | Space switcher · Manage spaces | App | all | none |
| Space kind | Add space | `space.kind` · `data/database/app_database.dart:1459` | Space | Manage spaces | Space type | Space | all | none |
| My accounts | Profile | `accounts` table | Account | Space settings › Accounts | Accounts | Account | all | none |
| Business or personal (line routing) | Profile (business) | `routing.rules` · `spaces/application/routing_providers.dart:29`, `routing.keptPersonal/Business` `:283,:537` | App | Space settings › Accounts | Business or personal | App | business | none |
| Income sources | Profile › How money comes in | `income.sources` · `income/application/income_providers.dart:32` | Space | Space settings › Income sources | Income sources | Space | Personal, Household, Other | none |
| Make it last, Rainy day fund | Income sources | `income.makeItLast` `:57`, `income.rainyDayFund` `:74` | Space | Income sources | unchanged | Space | Personal | none |
| About you | Profile (Personal id) | `aboutYou` · `onboarding/application/about_you_providers.dart:22` | App | Profile | About you | App (it is about the person) | – | none; show in every Personal space (D-4) |
| Payee defaults and leak type | Profile › Payees | `payees.default_category_id`, `payees.leak_type` · `tables.dart:149-160` | Space (row) | Space settings › Payees | Payees | Space | all | leak type superseded by priority/leakage (15) — owner approval |
| Category set | Profile › Categories | `categories` · `tables.dart:112-142` | Space (rows) | Space settings › Categories | Categories | Space | all | additive columns (15) |
| Base currency | Profile | `currency.settings` · `data/currency/currency_service.dart:117` | Space | Space settings › Currency | Currency | Space | all | none |
| Time zone | Profile sheet | `timezone.settings` · `timezone/application/timezone_controller.dart:181`; startup copy `:129` | App | App settings › Language & region | Time zone | App | – | none |
| Week starts on | Profile menu | `week.startsOn` · `settings/application/week_start_provider.dart:11` | App | App settings › Appearance | Week starts on | App | – | none |
| Look (theme, text) | Profile sheet | `look.settings` · `look/application/look_providers.dart:37` | App | App settings › Appearance | Appearance | App | – | none |
| App lock, fingerprint, lock after, PIN | Security card | secure store · `security/application/app_lock_controller.dart:79` | Device | App settings › Privacy & security | App lock | Device | – | none |
| Hide balances on open | Security card | `security_settings_card.dart:80` (lock settings) | Device | Privacy & security | Hide balances on open | Device | – | none |
| Device warning dismissed | Device card | `security.device_warning_dismissed_at` · `security/data/device_warning_repository.dart:16` | Device | Privacy & security | – | Device | – | none |
| Crash reports | Privacy | `privacy.crashReports` · `crash_reports/application/crash_reports.dart:38` | App | Privacy & security | Crash reports | App | – | none |
| Counting (anonymous usage) | Privacy | `privacy.counting` · `counting/application/counting.dart:47` | App | Privacy & security | Usage counts | App | – | none |
| Update check | Privacy | `privacy.updateCheck` · `app_status/application/update_check_choice.dart:14` | App | About | Check for updates | App | – | none |
| Automatic updates | Profile tile | `updates.automatic` · `app_status/application/automatic_updates.dart:24` | App | About | Automatic updates | App | – | none |
| Backup settings, passphrase, recovery key | Backup | secure store · `backup/data/backup_settings_repository.dart:18-20` | Device | App settings › Data & backup | Backup and restore | Device | – | none |
| Firefly III settings, token | Profile › Firefly | `firefly.settings` (Personal DB) · `firefly/application/firefly_settings.dart:6`; token `:10` secure | App / Device | App settings › Integrations | Firefly III | App / Device | – | none |
| Reminders (bills, card charges, payday, daily safe to spend, milestones) | Reminders card | `reminders.settings` · `reminders/application/reminders_controller.dart:53` | Space | Space settings › Reminders; device permission in App › Notifications | Reminders | Space | all | none |
| Business reminders | Reminders | `reminders.setup` · `reminders/application/business_reminders.dart:17` | Space | Space settings › Reminders | Reminders | Space | business | none |
| Habits (no-spend days, check-in) | Habits card | `habits.settings` · `habits/application/habits_providers.dart:23` | Space | Space settings › Habits | Habits | Space | Personal | none |
| Tax computation on/off | Tax card (Personal only) | `tax.settings.optedIn` · `tax/application/tax_providers.dart:39`, `domain/tax/tax_estimate.dart:24` | Space | Space settings › Tax | Tax computation | Space | all | business default needs D-1 (09) |
| Company / VAT registered / set aside | Tax settings | `tax.settings` same key | Space | Space settings › Tax | unchanged | Space | all when on | none |
| Withholding clients | Tax/consulting | `tax.withholdingClients` · `tax_providers.dart:68`; `invoices.clientWithholding` · `invoices/application/invoice_providers.dart:179` | Space | Space settings › Invoices | Clients who withhold | Client | Consulting | two keys for one fact: D-5 |
| Receipts and invoices (business details, numbering, payment details) | Profile (business) | `documents.settings` · `documents/application/document_providers.dart:24` | Space | Consulting: Invoices; Retail: Receipts | Invoices / Receipts | Space | business | none |
| Day ends at | Profile (business) | `business.day` · `close/application/business_day_providers.dart:10` | Space | Space settings › Business day | Business day | Space | Retail | none |
| Business setup (sells, charges) | Business setup | `business.setup` · `spaces/application/business_setup_providers.dart:18` | Space | Space settings › Sales | Sales | Space | business | none |
| Billing rates | Consulting | `billing_rates` · `tables.dart:2207` | Client/engagement | Consulting › Billing (experience work) | Billing | Client/engagement | Consulting | none |
| Show Ask bar | Profile tile | `ask.showBar` · `ask/application/ask_bar_setting.dart:9` | App | App settings › AI assistant | Show Ask | App | – | merge with next (D-2) |
| Ask settings (show, save, keep for, charts) | Ask settings | `ask.settings` · `ask/application/ask_settings.dart:39` | Space | App settings › AI assistant | Conversations · Charts in answers | Space (unchanged) | – | `show` duplicate: D-2 |
| Model engine | Profile tile | `ask.model` · `ask/model/ask_model_controller.dart:206` | App | AI assistant | Model engine | App | – | none |
| Support state | Support | `support.state` · `support/application/support_providers.dart:35` | App | Support | – | App | – | none |
| Wrapped sound | Wrapped | `wrapped.sound` · `wrapped/application/wrap_sounds.dart:76` | App | Appearance | Sounds | App | – | none |
| SMS scan range | Messages | `sms.scan_range` · `sms/application/scan_range_provider.dart:14` | Space | Integrations › Messages | Read messages from | Space | all | none |
| Spending priority (new) | – | proposed table (15) | – | Space settings › Spending priorities | Spending priorities | Space / category / payee / transaction | Personal | **new table, owner approval** |
| Leakage assessment (new) | – | proposed table (15) | – | Insights › Leakage | – | Transaction component | Personal | **new table, owner approval** |

## Decisions the matrix raises

- **D-1** Business spaces: keep tax computation on for existing business
  spaces (preserves behaviour) and default off for new ones? (09 §2)
- **D-2** Merge `ask.showBar` (App) and `ask.settings.show` (Space) into one
  "Show Ask" — which scope wins? Recommendation: App, migrated as
  `showBar && personal.show`. Changes a scope, so owner must approve.
- **D-3** No user scope exists; sign-in syncs nothing. Keep "User" empty
  rather than invent it.
- **D-4** About you: show in every Personal-kind space (it is App scope
  already), or keep original Personal only.
- **D-5** Two keys hold withholding clients
  (`tax.withholdingClients`, `invoices.clientWithholding`). Pick one source
  of truth; ideally a column on `clients` (schema, owner approval).

Backup and restore: every Space and App row lives in a space DB and so is
in the encrypted backup; Device rows are not, by design. New tables in 15
live in the space DB and are therefore backed up and restored with it.
