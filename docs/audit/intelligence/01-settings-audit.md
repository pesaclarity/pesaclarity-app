# 01 · Current Settings audit

Branch `feat/personal-and-consulting-experience`, schema 88
(`lib/src/data/database/app_database.dart:146`). References are `file:line`
on the branch head at the time of writing. Design phase only (brief §17):
nothing in `lib/` changed.

## 1. Entry and title

| Fact | Source |
|---|---|
| There is no Settings screen. Settings live on **Profile**, title `Profile` | `lib/src/features/profile/presentation/profile_screen.dart:379-382` |
| Route `/home/profile`, one level under Home | `lib/src/routing/app_routes.dart:68` |
| Consulting More calls the same screen "Settings" | `lib/src/features/consulting/presentation/consulting_more_screen.dart:53` |
| Class comment: "Profile, one level under Home: accounts, settings, backup and privacy" | `profile_screen.dart:53` |

The same destination has two names (Profile, Settings). That is the first
naming defect (see 04).

## 2. What the screen shows, top to bottom

`ProfileScreen.build` assembles one `GroupedSection` from three lists
(`money`, `data`, `about`, `profile_screen.dart:340-375`) and then stacks
cards (`profile_screen.dart:388-401`).

| # | Row or card | Shown when | Opens | Source |
|---|---|---|---|---|
| 1 | Account card (sign-in) | always | inline | `:388` |
| 2 | Device warning | rooted/jailbroken | inline | `:390` |
| 3 | Spaces | always | `/home/profile/spaces` | `:326-329` |
| 4 | My accounts | always | `myAccounts` | `:74-77` |
| 5 | Balances | always | `balances` | `:84-94` |
| 6 | Business or personal | business space | push | `:290-293` |
| 7 | Receipts and invoices | business space | `documentSettings` | `:298-301` |
| 8 | Day ends at | business space | sheet | `:308` |
| 9 | Connect messages | iOS | `connectMessages` | `:99-102` |
| 10 | How money comes in | always | `incomeSources` | `:131-141` |
| 11 | About you | Personal space id only | `aboutYou` | `:147-153` |
| 12 | Payees | always | `payees` | `:106-109` |
| 13 | Categories | always | `/home/profile/categories` | `:114-117` |
| 14 | Sorting | always | push `sorting` | `:122-125` |
| 15 | Base currency | always | `baseCurrency` | `:158-161` |
| 16 | Time zone | always | sheet | `:166` |
| 17 | Week starts on | always | menu | `:174` |
| 18 | Look | always | sheet | `:192` |
| 19 | Subscriptions | always | `subscriptions` | `:203-210` |
| 20 | Ask | always | `/ask/settings` | `:334-337` |
| 21 | Export data | always | sheet | `:214` |
| 22 | Import a statement | when available | push | `:221-223` |
| 23 | Backup and restore | always | `backup` | `:229-238` |
| 24 | Storage | always | `storage` | `:244-247` |
| 25 | Firefly III | when configured/flavour | `firefly` | `:254-260` |
| 26 | Privacy | always | `privacy` | `:267-269` |
| 27 | Support Pesa Clarity | when offered | `support` | `:277-280` |
| 28 | Build | always | inline | `:284-285` |
| 29 | Automatic updates | code push active | inline switch | `:372` |
| 30 | Show Ask bar | always | inline switch | `:373` |
| 31 | Model engine | always | inline | `:374` |
| 32 | Security card (App lock, Fingerprint, Lock after, Change PIN, Hide balances on open) | always | inline | `:392`, `security/presentation/security_settings_card.dart:35-81` |
| 33 | Reminders card | always | inline | `:393`, `reminders/presentation/reminders_settings_card.dart:34-243` |
| 34 | Habits card | Personal kind | inline | `:396` |
| 35 | Tax opt-in card ("Track my tax") | Personal kind | inline + sheet | `:398`, `tax/presentation/tax_opt_in_card.dart:49-176` |
| 36 | Account actions (sign out, delete) | always | inline | `:401` |

**36 entries on one flat screen**, with operational destinations (Balances,
Sorting, Subscriptions, Payees, Export, Import) mixed with configuration.
No grouping headers separate space configuration from app preferences.

## 3. Space handling

| Fact | Source |
|---|---|
| Each space is its own encrypted database | `lib/src/domain/spaces/space.dart:44-45` |
| Personal's DB also keeps app-wide settings and the space list | `space.dart:1-4`, `data/repositories/app_settings_repository.dart:49-53` |
| Space kinds: personal, business, household, savingsGroup, rentalProperty, farm, other. **No Consulting or Retail kind** | `space.dart:19-26` |
| Consulting = business + `BusinessSells.services`; Retail = business selling products | `features/home/presentation/home_screen.dart:97-104` |
| Active space: single `activeSpaceProvider` | `features/spaces/application/spaces_providers.dart:199` |
| Switcher today: `SpacesSheet` ("Your spaces", "Add a space", "Open the app in") | `features/spaces/presentation/spaces_sheet.dart:18-92` |
| Profile filters rows by `activeSpaceProvider.kind` and by `id == personalSpaceId` | `profile_screen.dart:342-347, 394-399` |

Implication for brief §3.2: the switcher, active-space state and space
management already exist. The redesign is a re-use of `SpacesSheet` inside
Settings, not new state.

## 4. Persistence mechanisms

Three stores (detail per setting in 03):

1. **Space app settings**: `appSettingsRepositoryProvider` writes the
   `app_settings` key/value table of the *open* space's DB
   (`app_settings_repository.dart:45-47`, table `tables.dart:991-997`).
2. **Main app settings**: `mainSettingsRepositoryProvider` writes the same
   table in Personal's DB whichever space is open
   (`app_settings_repository.dart:51-53`).
3. **Secure store**: app lock (`security/application/app_lock_controller.dart:79`),
   backup settings and passphrase
   (`backup/data/backup_settings_repository.dart:18-20`), Firefly token
   (`firefly/application/firefly_settings.dart:10`).

## 5. Defects and debt found

| ID | Finding | Evidence | Severity |
|---|---|---|---|
| S-1 | Two names for one destination (Profile / Settings) | `profile_screen.dart:381`, `consulting_more_screen.dart:53` | Medium |
| S-2 | Two different "show Ask" toggles with different scopes: `Show Ask bar` (`ask.showBar`, app-wide, Personal DB) and `Show Ask` in Ask settings (`ask.settings.show`, per space) | `ask/application/ask_bar_setting.dart:9-21`, `ask/application/ask_settings.dart:39,74-83`, `profile_screen.dart:373` | High (confusing, contradictory) |
| S-3 | AI controls scattered: Ask row in money list, Show Ask bar and Model engine in the "about" list | `profile_screen.dart:334-337, 373-374` | Medium |
| S-4 | Tax opt-in exists only for Personal kind; business spaces always compute tax and cannot opt out | `domain/tax/tax_estimate.dart:9-10`, `profile_screen.dart:394-399` | High vs brief §5 |
| S-5 | About you hidden in any Personal space other than the original | `profile_screen.dart:346` | Low |
| S-6 | Operational screens on Settings: Balances, Sorting, Payees, Subscriptions, Export, Import | §2 rows 5, 12, 14, 19, 21, 22 | Medium |
| S-7 | Flat list of 36 entries; no section headings | `profile_screen.dart:391` | Medium |
| S-8 | Business-only rows (Business or personal, Receipts and invoices, Day ends at) appear for consulting too, though Day ends at is a retail concept | `profile_screen.dart:342-345` | Low |
| S-9 | Currency is per space (space DB) while Time zone and Week start are app-wide; labels do not say so | `data/currency/currency_service.dart:117`, `settings/application/week_start_provider.dart:11,29`, `timezone/application/timezone_controller.dart:181,197` | Low (correct, undocumented) |

## 6. Overlap with work in progress

The concurrent experience work (`docs/audit/experience/03-navigation-maps.md:45`)
adds Consulting More with a Settings row that opens Profile. This design
keeps that route and only renames the target. No file the experience work
is editing (consulting, vendors, imports, calendar) is proposed for change
here.
