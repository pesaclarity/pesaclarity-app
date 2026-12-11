# 07 — Target architecture (incremental)

No rewrite. The current pipeline (01 §3) already has every stage; the target makes each stage single-owner, persisted where history matters, and checked. Paths relative to `lib/src/`.

## Pipeline

```
source -> normalize -> dedup -> classify -> accounting event -> journal posting -> projections -> UI
```

| Stage | Target | Existing home (keep) | Change | Findings |
|---|---|---|---|---|
| Source | SMS, paste, PDF, manual, business records | `features/sms/data/sms_source.dart`, `paste_messages.dart`, `features/statements/*`, `domain/ledger/manual_entry.dart` | Parser emits a loan-disbursement and interest signal | PF-01, PF-02 |
| Normalize | One `TransactionsCompanion` per movement, currency + rate on row | `data/mappers/transaction_mappers.dart`, `sms_ingestor.dart:269`, `statement_importer.dart:285` | Add `interestPartMinor` next to `loanPartMinor` | PF-02 |
| Dedup | All writers through `TransactionsRepository.addNew`; one documented key order | `transactions_repository.dart:190-280`, `message_twins.dart`, `statement_dedupe.dart` | Write a test that every writer path goes through `addNew`; no new mechanism | AR-06 |
| Classify | **One function**: `roleOf` produces `PostedParts`; totals read only posted parts | `domain/ledger/ledger_role.dart`, `books.dart` `postJournal` | Remove the role fallback in `LedgerTotals.of` (`ledger_totals.dart:98-134`); unposted entries show "not yet posted" or post synchronously in `addNew`'s transaction. Migrate role-only consumers (`my_plan.dart:142`, `cash_flow_forecast.dart:78`, `ask/engine.dart:1885`, `year_figures.dart:85`, `safe_to_spend.dart:227`, `payday.dart:57`) and Insights filter (`insights_providers.dart:76`) to the same parts reader | AR-01, AR-02, AR-03, PF-10 |
| Accounting event | Typed event per source (transaction, sale, credit sale, invoice, stock move, WHT, tax payment) keyed `(JournalSource, sourceId)` | `JournalSource` enum, `domain/books/journal.dart` | Add `restock`, `invoice` (AR at issue), `taxPayment`; invoices in any currency | LG-05, CW-04, TX-12 |
| Journal posting | Append-only, balanced, unique live entry per source, reversal with reason | `journal_repository.dart` `_repostOnce` :302, `flush` :853, `JournalKeeper` :999 | Assert `isBalanced` in `JournalEntry` + refuse in `flush` (in progress); `is_live` + unique index; `reversal_reason`; integer FX rounding; `insertReturning` | LG-01, LG-04, LG-07, LG-09, LG-12, AR-04 |
| Persisted business postings | Credit sales, purchases, owedBefore, stock, withheld, restock posted via `_repostOnce`, not built in `Books.of` | `books.dart:200-370`, `books_providers.dart:58-76` | `Books.of` reads stored journal only (09 §4.1) | LG-05, LG-06 |
| Reconciliation exceptions | Each balance gap is an item (open/explained/confirmed) | `journal.dart:278-322`, `openGaps` jr:668 | `reconciliation_exceptions` table (09 §4.2); `openGaps()` reads open rows; UI lists items | LG-02, AR-05 |
| Period close | Closed periods immutable; corrections post at first open date referencing the original | `_repostOnce`, triggers jr:738 | `period_closes` table + guard in `_repostOnce` (09 §4.3); "as at" via `recordedAt` | LG-03, AR-07, TX-11 |
| Projections | Pure read models over journal balances + posted parts; one balance engine | `journal_balances.dart`, `ledger_totals.dart`, `on_hand.dart`, `net_worth.dart`, `safe_to_spend.dart`, `month_plan.dart` | `OnHand` and net worth on `JournalBalances`; walked balances only as reconciliation checkpoints; incomplete flag for unknown opening; FX convert non-KES; opening balance is month-start value | AR-05, AR-10, PF-04, PF-06, PF-07, PF-13, PF-14 |
| UI | Providers watch, never read | `features/*/application/*_providers.dart` | `ref.watch` in `safe_to_spend_provider.dart:71-91` | PF-12 |

## Fiscal model (doc 04 §4)

Layer on the journal, not beside it. New tables (09-style additive migrations): `tax_profile_versions`, `tax_rules` (effective-dated pack), `tax_obligations` (estimated → assessed → payable, frozen at close), `tax_payments` + `tax_allocations`, `wht_credits` (asset `WHT receivable`), `tax_adjustments`, VAT output/input `BookAccount`s. `IncomeClass` on category and invoice line drives TOT exclusion (TX-01). Statutory currency KES, CBK rate stored per amount (TX-03/04). Keep `domain/tax/tax_estimate.dart` as the estimator for the "Estimated" figure; `tax_providers.dart` reads obligations for "Payable". Period close (LG-03) freezes filed obligations (TX-11).

## Client entity (CW-01)

`clients` table (id, legal name, KRA PIN, currency, default WHT, terms) with `clientId` FKs on `contracts`, `engagements`, `hour_entries`, `invoices`, `withheld_taxes`. Backfill by normalised name, manual merge screen (owner mockup). Unblocks CW-07 (lock by id), CW-09 (group by id + currency), CW-12 (per-client P&L), TX-16. Invoice creation, counter and sale in one repository transaction with `UNIQUE(number)` and `UNIQUE(billsFor)` (CW-03, CW-06).

## What stays

Drift/SQLite per space, `schemaVersion` cumulative `if (from < N)` idempotent steps; integer minor units; derived journal with shape-diff repost and append-only reversals (decision 0018); `JournalKeeper` single-flight; `roleOf` as the rule source (feeding posting only); Riverpod `ledgerChangesProvider` invalidation; parser packs; screenshot/accessibility harness; `test/money_audit/` fixtures.

## Order

Single classification path and loan rules first (Phase 2, doc 11), then journal integrity (LG-01/04/07), persisted business postings, exceptions, period close, fiscal model, clients. Each migration uses the pre/post snapshot of 09 §5.
