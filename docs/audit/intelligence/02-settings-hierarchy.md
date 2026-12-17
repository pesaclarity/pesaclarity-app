# 02 · Settings hierarchy: existing and proposed

Navigation redesign: **needs owner approval** (AGENTS.md "Approval gates").

## 1. Existing

```
Home › Profile  (/home/profile)                      flat, 36 entries (01 §2)
├─ Account card · Device warning
├─ Spaces · My accounts · Balances · [business: Business or personal,
│  Receipts and invoices, Day ends at] · [iOS: Connect messages]
├─ How money comes in · [Personal id: About you] · Payees · Categories
├─ Sorting · Base currency · Time zone · Week starts on · Look
├─ Subscriptions · Ask
├─ Export data · Import a statement · Backup and restore · Storage · Firefly III
├─ Privacy · Support Pesa Clarity · Build · Automatic updates
├─ Show Ask bar · Model engine
├─ Security card · Reminders card · [Personal: Habits card, Tax card]
└─ Account actions
```

## 2. Proposed

Title **Settings**. Route `/home/profile` kept (deep links and Consulting
More keep working; a `/settings` alias is optional, not needed).

```
Settings
├─ Profile                     name, photo, sign-in, sign out, delete account
├─ Space switcher              [● Wanjiku personal ▾]  (SpacesSheet, reused)
│                              Manage spaces · Create space
├─ SPACE SETTINGS  (for the selected space; rows by kind, table §3)
│  ├─ Accounts                 (My accounts; Business or personal for business)
│  ├─ Categories
│  ├─ Payees                   (rules: default category, priority)
│  ├─ Income sources           Personal
│  ├─ Spending priorities      Personal (new, Phase 3)
│  ├─ Currency
│  ├─ Billing                  Consulting (rates, numbering, payment details)
│  ├─ Invoices                 Consulting (template, withholding clients)
│  ├─ Sales                    Retail (business setup, what you sell)
│  ├─ Receipts                 Retail (document settings)
│  ├─ Business day             Retail (Day ends at)
│  ├─ Habits                   Personal
│  ├─ Reminders                per space today (01 §4); see 03
│  └─ Tax                      every space (Tax computation, 09)
├─ APP SETTINGS
│  ├─ Appearance               Look, Week starts on
│  ├─ Notifications            (Reminders' device permission and quiet hours)
│  ├─ Language & region        Time zone (language when added)
│  ├─ Privacy & security       App lock, Fingerprint, Lock after, Change PIN,
│  │                           Hide balances on open, Privacy, crash reports,
│  │                           counting, update check
│  ├─ Data & backup            Backup and restore, Export, Import a statement,
│  │                           Storage
│  ├─ Integrations             Connect messages (iOS), Firefly III
│  └─ AI assistant             Show Ask (one toggle), conversations, charts,
│                              model engine
└─ SUPPORT
   ├─ Help & feedback          Report issue (existing reported issues flow)
   ├─ Support Pesa Clarity     when offered
   └─ About                    Build, Automatic updates
```

Every commonly used preference is two steps from Settings (Settings ›
destination › control). Space settings rows are the current Profile rows,
regrouped; no destination is invented.

## 3. Space settings by kind (final structure from the audit)

| Row | Personal | Household / Other | Consulting | Retail | Savings group / Rental / Farm | Existing screen |
|---|---|---|---|---|---|---|
| Accounts | ✓ | ✓ | ✓ | ✓ | ✓ | `myAccounts` |
| Categories | ✓ | ✓ | ✓ | ✓ | ✓ | `categories` |
| Payees | ✓ | ✓ | ✓ | ✓ | ✓ | `payees` |
| Income sources | ✓ | ✓ | – | – | – | `incomeSources` |
| Spending priorities | ✓ | – (later) | – | – | – | new |
| Currency | ✓ | ✓ | ✓ | ✓ | ✓ | `baseCurrency` |
| Billing | – | – | ✓ | – | – | consulting rates and template (experience work) |
| Invoices | – | – | ✓ | – | – | `documentSettings` + withholding clients |
| Sales | – | – | – | ✓ | – | business setup |
| Receipts | – | – | – | ✓ | – | `documentSettings` |
| Business day | – | – | – | ✓ | – | Day ends at sheet |
| Habits | ✓ | – | – | – | – | `HabitsSettingsCard` |
| Reminders | ✓ | ✓ | ✓ | ✓ | ✓ | `RemindersSettingsCard`, `business_reminders.dart` |
| Tax | ✓ | ✓ | ✓ | ✓ | ✓ | `TaxOptInCard` + Tax settings |

Brief-listed destinations **not** adopted:

- Retail "Sales" and Consulting "Billing" overlap with operational screens;
  only their configuration (setup, rates, numbering) moves here.
- No "Spending priorities" for business kinds (brief §9.2).

### Implemented

Consulting is a business selling services, Retail one selling products
(`BusinessSetup.sells`). A business selling both gets Billing, Sales,
Receipts and invoices and Business day; one that has not answered gets
Sales (to answer), Receipts and invoices and Business day. Billing opens
the invoice template; Invoices and Receipts open `documentSettings`;
Sales opens "What do you sell?". Habits, Reminders and Tax stay the cards
under the rows. Kept beyond the mockup: About you (Personal, D-4) and
Business or personal (business), which have no other home.

## 4. Moved out of Settings (brief §3.6)

| Item | Today | Proposed home | Settings keeps |
|---|---|---|---|
| Balances | Profile row | Home › Financial health, Accounts | – |
| Sorting | Profile row | Activity › To sort | – |
| Subscriptions | Profile row | Plan (recurring) | – |
| Payees | Profile row | Settings › Space settings (rules only) and Activity (per payee) | Payee rules |
| Export, Import | Profile rows | Data & backup | ✓ (data movement, not daily use) |
| Clients, Vendors, Contracts, Timesheets, Invoices | Consulting tabs | unchanged (experience work) | Billing, Invoices config |
| Tax obligations | Insights › Tax | unchanged | Tax computation |
| Reports | Insights / Business insights | unchanged | – |

Old routes stay registered so deep links resolve; only the Settings rows
change. Implemented: Balances is a row in My accounts, Sorting a row at
the end of Things to sort, Subscriptions a row under Plan's bills.

## 5. Switching behaviour

- The switcher writes the existing active space (`spaces_providers.dart:199`);
  no Settings-only state (brief §3.2).
- While a Settings sub-screen has unsaved edits, the switcher is disabled
  with "Save or discard first". Today all settings save on change, so the
  guard only matters for text fields (Rename, Receipts).
- Switching space in Settings switches the app's space, and says so in the
  switcher's subtitle ("Switches the whole app"). See Challenge C-2.
