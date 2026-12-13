# 01 — Current architecture (financial core)

Scope: how a money event moves from a message or statement to a figure on screen, which code owns each figure, and where calculations are duplicated. Branch `claude/financial-audit` (from `origin/dev`). Paths are relative to `lib/src/` unless stated. Line numbers are from this checkout.

## 1. Layers

| Layer | Location | Role |
|---|---|---|
| Sources | `features/sms/data/sms_source.dart`, `features/sms/application/paste_messages.dart`, `features/statements/data/*` (pdfium text extraction), manual entry (`domain/ledger/manual_entry.dart`) | Raw SMS, pasted text, PDF statements, typed entries |
| Parsing | `domain/reader/parsed_transactions.dart`, parser packs (`ParserPacks` table), `features/sms/application/sms_ingestor.dart:77` `parseInBackground` | Text to `ParsedTransaction` / `Unmatched` / `KnownNotice`, with `rawHash` |
| Ingestion / normalisation | `features/sms/application/sms_ingestor.dart:269` `SmsIngestor.ingest`, `data/mappers/transaction_mappers.dart` `transactionFromParsed`, `features/statements/application/statement_importer.dart:259,285` | Picks account and M-Pesa line, maps to `TransactionsCompanion` |
| Storage (Drift / SQLite, per space) | `data/database/app_database.dart` (schemaVersion 64, :113), `data/database/tables.dart` (78 tables), `data/database/space_databases.dart` | Source records (`transactions`, `balance_records`, sales, invoices, debts, goals...) |
| Dedup / pairing | `data/repositories/transactions_repository.dart:190-280` `addNew`, `domain/ledger/message_twins.dart:124`, `domain/statements/statement_dedupe.dart:83`, `domain/ledger/own_transfers.dart` | dedupeKey, message hash, twin merge, own-transfer pairs |
| Classification | `domain/ledger/ledger_role.dart` (`roleOf`, `spendingOf`, `moneyInOf`, `feeOf`), `domain/categoriser/*`, `features/categoriser/application/auto_categoriser.dart`, `data/repositories/auto_categories.dart:41` | Role (income/spending/transfer/...) computed at read time; category predicted and stored in `autoCategoryId` |
| Journal (double entry, decision 0018) | `domain/books/books.dart` (`postJournal`, `JournalEntry`), `data/repositories/journal_repository.dart` (`sync` :209, `_repostOnce` :302, `flush` :853, `JournalKeeper` :999), tables `journal_entries`, `postings`, `journal_dirty` | Derived postings, re-posted per dirty account via DB triggers (:738) |
| Read models | `domain/books/journal_balances.dart` (`JournalBalances.partsOf` :145), `domain/ledger/ledger_totals.dart` (`LedgerTotals.of`), `domain/ledger/balances.dart`, `domain/ledger/on_hand.dart`, `domain/budget/safe_to_spend.dart`, `domain/goals/net_worth.dart`, `domain/plan/month_plan.dart`, `domain/insights/*`, tax (`features/tax/application/tax_providers.dart`) | Pure functions over `LedgerEntry` lists and/or journal |
| Providers (Riverpod) | `features/*/application/*_providers.dart` | Load entries + journal, call domain, cache |
| UI | `features/*/presentation` | Home, Activity, Insights, Plan, Goals, Balances, Tax, Business |

## 2. Data model (money-relevant)

- `transactions` (`tables.dart:445-600`): one row per money movement on one account. `amountMinor` always positive + `direction`; `feeMinor` separate; `currency` (default KES); optional `fxRateMicros`. Dedup columns: `messageHash`, `twinMessageHash`, `dedupeKey`, `receiptNo`, `linkedReceiptNo`. Classification columns: `kind`, `categoryOverrideId`, `autoCategoryId/Source/Confidence`, `goalId`, `debtId`, `lentLoanId`, `transferPairId`, `transferAccountId`, `hiddenFromTotals`, `linkId/linkedSpaceId`. Balance checkpoints: `balanceAfterMinor`, `claimedBalanceMinor`, `availableBalanceMinor`, `owedAfterMinor`, `otherBalanceMinor`.
- `balance_records` (`:601`): stub of a payment switched to another space; feeds balances and journal only.
- `journal_entries` / `postings` (`:681-737`): append-only; change = reversal + new entry. Postings signed debit-positive, keyed by `BookAccount.key` string, per currency. `journal_dirty` (`:711`) queues accounts to repost.
- Business records with their own money semantics: `sales`, `sale_payments`, `quick_records`, `invoices`, `invoice_payments`, `stock_moves`, `day_closes`, `withheld_taxes`, `etims_costs`.
- Personal-finance records: `debts`, `debt_instalments`, `goals`, `savings_pockets/entries/readings`, `lent_loans`, `loan_payments`, `budget_items`, `budget_snapshots`.

### Schema version history

`schemaVersion => 64` (`app_database.dart:113`). Migrations are cumulative `if (from < N)` steps (`:126-633`), many guarded by `_exists('table', ...)` so they are idempotent. Money-relevant steps: <6 debt planner, <9 goals and lending, <12 split loans, <33-35 journal tables and `JournalRepository.tagAccounts` (:353), <41 savings accounts, <43 money between spaces, <58-63 later ledger columns, <64 day closes rework (:621). There is no down-migration and no migration test per step visible in `test/data` for every version (out of scope here; see 02/03 docs).

## 3. Lifecycle of a financial event

```
SMS inbox / pasted text                PDF statement
   | sms_source.dart                      | statement_file_picker / pdfium_text_extractor
   v                                      v
parseInBackground (sms_ingestor:77)    readStatementInBackground (statement_importer:189)
   | ParsedTransaction{rawHash,...}       | StatementRead rows
   v                                      v
SmsIngestor.ingest (sms_ingestor:269)  StatementImporter.importPages (:285)
   - settled(): known hash / set aside /   - matchStatementLines (statement_dedupe:83)
     held in another space / reviewed        receipt, amount, time window vs ledger
     (:340-344)                            - unmatched lines -> addNew (:398)
   - account + M-Pesa line (MessageLines)
   - unread -> ReviewInbox
   - transactionFromParsed (mappers)
   \__________________  ________________/
                      vv
TransactionsRepository.addNew (transactions_repository:190)
   - dedupeKey (receipt+amount+minute) per account (:210-222, :296, :344, :369-387)
   - findTwin / mergeTwin (message_twins:124) -> merge into existing row
   - insert row; linkSavingsPayments; pairOwnTransfers (:276)
                      |
        DB triggers -> journal_dirty (journal_repository:738)
                      |
   +------------------+------------------------------+
   |                                                 |
autoCategorise (auto_categoriser;                JournalKeeper loop (:999-1045)
 called unawaited from sms_capture_providers:216,  _repostOnce (:302): postJournal(...)
 :462, read_again:425, paste_messages:227)         compare shape -> reverse + post
 writes autoCategoryId (auto_categories:41)        flush (:853) batch insert, no balance check
   |                                                 |
   +------------------> trigger -> dirty -> repost <-+
                      |
         ledgerChangesProvider invalidates
                      |
  +--------------+----------------+------------------+-----------------+
  | readLedgerHistory / categoryEntries (LedgerEntry list, roleOf at read time)
  | readJournal -> JournalBalances (partsOf per transaction, balances)
  v
Domain read models: LedgerTotals.of, MonthPlan, SpendingCharts, SafeToSpend,
OnHand, NetWorth, CashFlowForecast, TaxView (via Books), BalancesOverview
  v
Providers: homePeriodViewProvider (home_period_providers:19), activityJournalProvider
(activity_providers:42), insightsSummaryProvider (insights_providers:84),
safeToSpendTodayProvider (safe_to_spend_provider:17), balancesOverviewProvider
(balances_providers:245), booksProvider (books_providers:24), taxViewProvider (tax_providers:214)
  v
UI: Home, Activity, Insights, Plan, Goals, Balances, Tax, Business insights
```

Key property: classification (`roleOf`) is not stored; it is recomputed from the row each read. The journal is a derived cache of the same rules (`postJournal` uses `roleOf`, `books.dart`). Totals read the journal when an entry is posted and fall back to `roleOf` when not (`ledger_totals.dart:72-131`).

## 4. Sources of truth per metric

| Metric (screen) | Computed in | Input | Journal-aware? |
|---|---|---|---|
| Money in / out, income, spending, fees (Home period) | `domain/home/home_period.dart:71` -> `LedgerTotals.of` | entries + `activityJournalProvider` | Yes, with role fallback per entry |
| Activity totals | `domain/ledger/activity_feed.dart` -> `LedgerTotals.of` | entries + journal | Yes |
| Insights summary | `insights_providers.dart:76,97` -> `InsightsSummary.of` | entries + journal, **journal = null when an account filter is set** | Conditional |
| Spending charts | `domain/insights/spending_charts.dart:245-259` | journal parts else `roleOf` | Yes, fallback |
| Plan: spent per category | `domain/plan/month_plan.dart:242,297-325` | journal parts else role | Yes, fallback |
| My plan spent | `domain/budget/my_plan.dart:142-143` | `roleOf` only | No |
| Safe to spend | `domain/budget/safe_to_spend.dart:99-101,227-229` (`spendingOf`) + `_onHand` (`safe_to_spend_provider.dart:60+`, `OnHand.at`) | role only; on-hand from walked balances | No |
| Cash-flow forecast | `domain/forecast/cash_flow_forecast.dart:78-81,356` | `roleOf` only | No |
| Ask answers | `domain/ask/engine.dart:1885-1925` | `roleOf` only | No |
| Year in review | `domain/wrapped/year_figures.dart:85,264` | `roleOf` only | No |
| Payday detection | `domain/plan/payday.dart:57` | `roleOf` income | No |
| Account balances (Balances screen) | `balances_providers.dart:245-300`: `journalRepository.balances(at:)` and walked entries (`domain/ledger/balances.dart`) | both | Two paths |
| On hand (Home, safe to spend) | `domain/ledger/on_hand.dart` (imports `balances.dart` + `journal_balances.dart`) | walked balances | Partly |
| Net worth (Goals) | `domain/goals/net_worth.dart:29,43-52,92` | `JournalBalances`; borrowing via `roleOf` | Mixed |
| Tax (TOT/VAT estimate) | `tax_providers.dart:214-290` via `booksProvider` (`Books.of` over journal + business records) | journal + sales/records | Yes |
| Business report | `domain/books/business_report.dart` via `Books` | journal + business records | Yes |
| Export | `domain/export/export_tables.dart` | rows | n/a |

## 5. Findings

| ID | Sev | Status | Finding |
|---|---|---|---|
| AR-01 | High | Architectural risk | Two classification paths for every total. `LedgerTotals.of` uses posted parts when the entry is in the journal and `roleOf` otherwise (`ledger_totals.dart:72-131`). The journal is reposted asynchronously by `JournalKeeper` (`journal_repository.dart:999-1045`), so the same screen can show role-based totals right after ingest and journal-based totals a moment later. Where the two disagree (Fuliza charges, transfer loss as fee, customer paying a debt; doc comment `ledger_totals.dart` above `factory`), figures change without any user action. Expected: one path (journal), with an explicit "not yet posted" state or synchronous posting on write. |
| AR-02 | High | Verified defect (architecture) | Role-only consumers ignore the journal: `my_plan.dart:142`, `cash_flow_forecast.dart:78-81`, `ask/engine.dart:1885-1925`, `year_figures.dart:85,264`, `safe_to_spend.dart:227-229`, `payday.dart:57`. Plan (`month_plan.dart`) and Insights read journal parts for the same months, so "spent" in Plan vs My plan vs Ask vs safe-to-spend can differ for Fuliza repayments, cross-currency transfers and credit-sale settlements. Proposed: route all through one `PostedParts`-backed function; add a cross-screen invariant test (in progress on `claude/money-correctness`). |
| AR-03 | Medium | Verified defect | Insights drops the journal when any account filter is set (`insights_providers.dart:76`), so filtered Insights uses the role path while unfiltered uses the journal. Same month, different totals depending on whether a filter equal to "all accounts" is picked. |
| AR-04 | High | Verified defect | No balance enforcement when posting. `JournalEntry` only exposes `isBalanced` (`books.dart:~95`); the constructor does not assert it (`books.dart:72-81`) and `_JournalWrites.flush` inserts postings in a batch with no check (`journal_repository.dart:853-875`). `JournalRepository.unbalanced()` (`:653`) exists but is called only from tests (`test/helpers/journal_history.dart:53`, `test/features/sms/wallet_notice_twins_test.dart:238`), never in `lib/`. Status: Fix in progress (claude/money-correctness). |
| AR-05 | Medium | Architectural risk | Two balance engines: walked checkpoints (`domain/ledger/balances.dart`, `bank_balances.dart`, `balance_check.dart`) and journal account balances (`journal_balances.dart`, `JournalRepository.balances`). `balances_providers.dart:267-300` reads both. On-hand and safe-to-spend use the walked one, net worth uses the journal one. A gap posted to `notYetSorted` is visible in one and not the other. |
| AR-06 | Medium | Architectural risk | Dedup is spread over four mechanisms with different keys: message hash + `isSameMessage` (`sms_ingestor.dart:317-344`), `dedupeKey` per account (`transactions_repository.dart:210-222,296-387`), twin merge (`message_twins.dart:124`), statement matching by receipt/amount/time window (`statement_dedupe.dart:83-120`). No single uniqueness constraint on `transactions` covers them; correctness depends on every writer calling `addNew`. |
| AR-07 | Medium | Architectural risk | Classification is never persisted. `roleOf` (`ledger_role.dart`) is evaluated per read in 30+ call sites (e.g. `share_repository.dart` x8, `ask/engine.dart` x4, `activity_feed.dart` x3). A rule change silently reclassifies history; there is no period close or snapshot (`budget_snapshots` covers budgets only), so past months' reported figures are not reproducible. |
| AR-08 | Medium | Verified defect (cross-ref) | Rule-level issues propagate to every path because the journal itself uses `roleOf`: P2P money-in classed as income (`ledger_role.dart:100-165`); fees excluded from safe-to-spend (`safe_to_spend.dart:227`); safe-to-spend cash cap only when goals exist (`safe_to_spend.dart:99-101`). Status: Fix in progress (claude/money-correctness). |
| AR-09 | Low | Architectural risk | Auto-categorisation runs unawaited after ingest (`sms_capture_providers.dart:216,462`, `read_again.dart:425`, `paste_messages.dart:227`) and writes `autoCategoryId`, which dirties the account and forces a second repost. Ingest-then-display shows uncategorised figures briefly; failures are swallowed by `unawaited`. |
| AR-10 | Low | Architectural risk | Net worth mixes engines: journal balances (`net_worth.dart:29`) plus `roleOf` borrowing (`:92`), and drops non-KES balances (`:43-52`, see PF docs). |
| AR-11 | Low | Verified (dead code) | `shared/widgets/feature_placeholder.dart` is imported by no file in `lib/`, `test/` or `integration_test/`. `features/reminders/data/notification_bitmap.dart` is imported only by its test. Heuristic: basename import scan over 861 non-generated files; no other unreferenced library found. |
| AR-12 | Low | Architectural risk | `JournalRepository.unbalanced()` (`:653`) loads every posting into memory; if wired into a runtime check as AR-04 proposes it needs a SQL `GROUP BY entry_id, currency HAVING SUM(...) != 0` instead. |

Regression tests proposed: (AR-01/02/03) one fixture month evaluated by every metric function in section 4, asserting equal spending/income/fees, before and after `JournalKeeper.idle`; (AR-04) posting an unbalanced entry throws; (AR-05) balances from walk == journal for each account at each checkpoint.
