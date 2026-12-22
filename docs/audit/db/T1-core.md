# T1 — Core money, ledger, evidence and infrastructure tables

> Area file for [doc 20](../20-database-architecture-and-lineage.md). The merged finding ID (DB-n) is shown next to each finding. Line numbers are at `be142a4`: commits `482cb84` and `be142a4` landed after this review and moved lines in `transactions_repository.dart` and `message_twins_store.dart`. Tests re-run at `be142a4` give the same results as recorded here.

Branch `ledger-phase-1`, schema v95. Nothing under `lib/`, `test/`, `docs/`, `tool/` was edited. New files: `test_audit/db_core_*_test.dart` (4 files, 33 tests: **15 fail by design, 18 controls pass**). Paths below are under `lib/src/` unless they start with `test`.

## 0. Registration

- `tables.dart` declares **122** `extends Table` classes. `AppDatabase` registers **122** (`app_database.dart:30-152`). **No unregistered classes.** There are no duplicate registrations and no tables created only by raw SQL. Triggers and indexes are created by raw SQL: `journal_dirty_*`, `journal_live_duplicate_guard`, `firefly_*`, `share_*`, `billing_*`.
- `latestSchemaVersion = 95` (`app_database.dart:159`). Doc 01 still says v64 with 78 tables, so it is stale.
- **Dead tables.** These are registered and created, and nothing in `lib/` writes or reads them:
  - `ParserPacks`: referenced only in the keep-on-clear list, `features/spaces/application/space_manager.dart:40`.
  - `ShareSeen`: never inserted. Its only use is a delete at `data/repositories/share_repository.dart:547-550`. The share log has replaced it.
  - `CreditNotes` and `CreditNoteLines`: created at the v-step `app_database.dart:1173-1178`. No other reference. (This is the consulting scope, listed here because the task asks for a file-wide answer.)
- **Thin tables** (one write path and at most two references): `CategoryMergeMoves`, `ClientMergeMoves`, `ClientMergeDismissals`, `ImportRows`, `LeakageEvents`, `PreferredFxRates`, `TaxObligationAmendments`, `DailyAmounts`. These are alive, but other reviewers should confirm they are used.

## 1. Inventory (scope: 44 tables)

Class key: **SRC** authoritative source record, **EVD** external financial evidence, **OPS** operational/workflow, **POST** accounting posting, **REL** relationship/allocation, **PROJ** derived projection/cache, **SNAP** immutable historical snapshot, **CFG** configuration, **LEG** legacy/redundant.

| Table | Class | Purpose / money columns | Declared constraints → missing | Writes (file:line) | Reads | Overlap / issue | Rec. |
|---|---|---|---|---|---|---|---|
| Accounts | SRC | Money account identity, `openingBalanceMinor`+`Source`+`Date` (opening input) | PK; idx institution → none critical. `linkedAccountId`/`familyOf` no FK | accounts_repository:95,175,228,242,311; account_edits:119,227,231,288,290; savings_repository:657,721; savings_links:335,363,1303; sacco_repository:35 (+opening edit :82-89); sacco_links:101 (raw); balances_repository:250; statement_imports_repository:86; message_links:52; mpesa_line_accounts:41,48; space_move_repository:671,756,920,952,981; share_repository:1522,1529 (raw); migr app_database:723,728 | `AccountsRepository.openings` → journal `_records`; ~59 files | Opening is moved by SACCO share edits (E5); `countsOnHand`/`hidden` are display flags that feed On hand (E13) | Retain. Opening edits become dated `opening` evidence (E5) |
| SaccoDetails | CFG + EVD | `sharesMinor`, `contributionMinor`, `loanDebtId` | PK=accountId FK cascade; FK debt setNull | sacco_repository:46,93; sacco_links:65,111,117 (raw); account_edits:87 | sacco_repository, sacco_links, quiet_account_sides | `sharesMinor` is a mutable figure that also rewrites `Accounts.openingBalanceMinor` (E5) | Consolidate: shares become dated observations (or a postings sub-account); keep paybill/check-off as config |
| Transactions | SRC + EVD | One money movement: `amountMinor`, `feeMinor`, `fxRateMicros`, `taxKes*`, `interestPartMinor`; checkpoints `balanceAfterMinor`, `claimedBalanceMinor`, `availableBalanceMinor`, `owedAfterMinor`, `otherBalanceMinor`; identity `messageHash`, `twinMessageHash`, `dedupeKey`, `receiptNo`, `linkedReceiptNo`; links `transferPairId`, `transferAccountId`, `debtId`, `goalId`, `lentLoanId`, `linkId` | FK account, payee, category, goal, debt, self-pair, transferAccount, autoCategory; **unique (accountId, dedupeKey)**. Missing: CHECK `amount_minor >= 0`; FK `lent_loan_id`; unique `transfer_pair_id`; symmetric pair; unique evidence keys (A1/A2/A4) | 73 sites. Main: transactions_repository:189,274,791,1072; transaction_edits:201-586; manual_records:20,39; balances_repository:122-237; balances_repair:486-513; message_links:58-211; message_reads_repository:195,307; message_twins_store:369; loan_links_repository:250-305; debts_repository:240; goals_repository:209; debt_cascade:21; sales_repository:175; quick_records_repository:373; statement_imports_repository:106,114; purpose_repository:92; auto_categories:39; categories_repository:187-189 (raw); split_repository:85 (touch); savings_links:491; space_move_repository:234-816; space_leak_repair:223-261; money_repair:319-508; restore_check:214-352; quiet_account_sides:179; space_queries:90,93; share_repository:1437,1647,1656,1691 (raw); migr app_database:440,1555 | `DriftTransactionsRepository.ledgerEntries` (journal, totals, Insights, Activity), `ledgerTableUpdates` | Evidence identity is embedded and capped at two message hashes, so a third goes to SetAsideMessages. `otherBalanceMinor` (M-Shwari's balance) is copied into `SavingsReadings` (savings_links:1024-1070, root of E1). The pair has no evidence status (C1). `debtId`+`interestPartMinor` duplicate LoanPayments (D9) | Retain as the canonical event row. Move identity to `evidence`, pairing to `pair_evidence`, checkpoints to `balance_observations` (§4) |
| BalanceRecords | EVD + POST source | What a payment switched to another space leaves on its account; copies `amount`, `fee`, `kind`, receipt/dedupe/message hashes and checkpoints | FK account cascade; **unique linkId**. `transactionId` no FK (old id) | money_repair:229; space_move_repository:453; restore_check:391; account_edits:214 | balance_records_repository → journal `_records`, balances | Duplicates the Transactions schema (14 columns); its identity columns sit apart from the dedupe logic | Retain (cross-space evidence, decision 0027). Share the `evidence` table for identity |
| DeletedTransactions | SNAP (tombstone, manual only) | 30-day restore snapshot JSON | PK transactionId | transaction_edits:446,498; space_queries:108 | transaction_edits, tax_obligations_repository | One of **four tombstone mechanisms** (with SetAsideMessages, MovedTransactions, resolved ReviewItems). A deleted message row comes back (A13) | Consolidate into `evidence` with `state=deleted` plus keep the restore snapshot |
| DeclinedTransfers | REL (negative) | Pairs the person unmatched | PK (out,in), FKs cascade | transactions_repository:923,978; savings_links:801 | transactions_repository, balances_providers, quiet_account_sides, JournalKeeper (stream) | Keeper listens to it, but there is no `journal_dirty` trigger; the paired transaction update marks dirty instead | Fold into `pair_evidence(status=declined)` |
| MovedTransactions | EVD tombstone | Stops a moved message coming back, keyed by (account, dedupeKey) | PK, FK cascade | space_leak_repair:242; account_edits:222 (raw); space_move_repository:611,723; money_repair:197 | transactions_repository (addNew), space_move | Tombstone #3, keyed by dedupeKey (A1-weak) | Consolidate into `evidence(state=moved, spaceId)` |
| SetAsideMessages | EVD tombstone | Message hashes never to read again | PK hash | message_twins_store:339; message_reads_repository:286; balances_repair:278 | message reads, space_move, restore_check | Tombstone #2; also the overflow store for a third twin hash | Consolidate into `evidence(state=set_aside)` |
| JournalEntries | POST | Entry header; `sourceKind`+`sourceId`, `reverses`, `reason`, `accountId` | FK reverses (self); idx source, reverses, account; **trigger guard** against a second live duplicate. Missing: **unique `reverses`**; immutability trigger; FK `account_id` | journal_repository:1162 (batch flush), tagAccounts :932-941 (migration), space clear (all tables) | journal_repository.read/entries/balances, firefly_space_reader, fuliza_split_repair, upgrade_checks | Canonical | Retain. Add a partial unique index on `reverses`, an immutability trigger, and an `evidence_id` |
| JournalDirty | PROJ (queue) | Accounts to repost | PK | triggers journal_repository:988-1048; journal_repository:241,308,442,975; migr app_database:692,739 | `JournalRepository.sync` | Marks only `transactions`, `accounts`, `categories`, `payees`, `balance_records`. Consulting and adjustments use a sha256 signature over 18 tables on every sync | Retain |
| Postings | POST | Signed lines; `amountMinor`, `currency`, `rateMicros`, `account` key string | FK entry (no cascade). Missing: immutability; balanced-per-currency check (code only, I2 holds) | journal_repository:1163 | journal_repository, consulting_journal, firefly reader, upgrade_checks | `rateMicros` copies `Transactions.fxRateMicros` at post time, which is correct as an immutable snapshot | Retain. Add an immutability trigger |
| ReconciliationExceptions | OPS | Answer to a gap: `expected`, `actual`, `gapMinor`, status, `resolutionTransactionId` | unique (account, periodStart, periodEnd); CHECK status; FK txn setNull | ledger_controls_repository:47 | ledger_controls_repository | Keyed by window (B13); the persisted `gapMinor` can drift from journal `balanceDifference` entries (B1). Written-off status has no journal effect | Consolidate: `reconciliation_items` keyed to the journal `balanceDifference` entry id |
| PeriodCloses | SNAP + CFG | Closed month + `snapshotJson` totals | unique period | ledger_controls_repository:96 | ledger_controls, journal `_closedPeriods` | Cleared by full Clear data (space_manager:247); range clear deletes records in closed months without a check | Retain |
| RateSnapshots | EVD (market) | Day rates JSON | PK day | rate_history_repository:38 | stored_currency (converter signature) | Rate store #1 of **7**: AppSettings `currency.rates`, `Transactions.fxRateMicros`, `taxKesRateMicros`, `Postings.rateMicros`, FxSnapshots, PreferredFxRates. Stored lossily (C7) | Retain. Move `currency.rates` out of AppSettings into a dated table |
| AccountRates | CFG | Savings yield for estimates | PK=account FK cascade | account_rates_repository:34,56; share_repository:1464,1471 (raw) | export, share, savings estimates | Estimates only, never income | Retain |
| FxSnapshots | SNAP (document rate) | Confirmed rate for an invoice/payment | CHECK rate>0 | consulting_billing_repository:388 | consulting_journal (dependency), billing | **Journal input missing from `ledgerTableUpdates`** | Retain. Add to the ledger stream |
| PreferredFxRates | CFG | Consultant's preferred rate, add-only | CHECK rate>0; FK client cascade; `engagementId` no FK | consulting_billing_repository:417 | billing | — | Retain |
| TransactionParts | REL (allocation) | Split parts: `amountMinor`, category, `spaceId`, `costType` | FK txn cascade, category setNull; CHECK costType. Missing: Σparts = amount (code only: split_repository:44) | split_repository:52; categories_repository:197 (raw) | journal `_withParts`, leakage, category controls | Split writes "touch" the transaction (split_repository:84) to dirty the journal. The raw category merge relies on the categories trigger | Retain as the canonical allocation table |
| SplitRules | CFG | Remembered split per payee | PK payee FK cascade | split_repository:104,318 | split_repository | — | Retain |
| TransactionTags | REL | Tag links | PK, FKs cascade | transaction_edits:593; tags_repository:58,69; balances_repository:219, balances_repair:506 (raw) | export, Activity | — | Retain |
| Tags | CFG | Tag names | unique name | tags_repository:53 | 11 files | — | Retain |
| Imports | EVD + SNAP | Statement header: `openingBalanceMinor`, `closingBalanceMinor` (evidence); `reconciliationGapMinor` and counts (computed at import) | unique fileHash; FK account (no cascade) | statement_imports_repository:56; account_edits:217 | statement_importer:60-61 (history), savings_repository, message_reads | `reconciliationGapMinor` is written once (statement_importer:449) and never refreshed. History shows the gap at import time, even after the missing lines are added | Retain the evidence. Derive the live gap from the journal and label the stored one "at import" |
| ImportBatches / ImportRows | OPS | Client/vendor CSV imports with undo | CHECKs, FK cascade | contact_import_repository:96,157,236 | same | Not money | Retain |
| ParserPacks | **LEG** | — | — | none | none | Dead | **Retire** (drop at a later version) |
| ReviewItems | EVD (unparsed) + OPS | Unmatched message text until resolved | unique messageHash | review_inbox_repository:119,136,173 | sms_ingestor, balances_providers, message_reads | Also acts as a tombstone (tombstone #4) | Retain; link it from `evidence` |
| ReaderTemplates | CFG | Learnt message layouts | PK | reader_templates_repository:31 | same | — | Retain |
| SelectedInstitutions | CFG | Ticked institutions | PK | institutions_repository:45 | space_* , money_repair | — | Retain |
| SkippedItems | OPS | Skipped "to sort" items; `detail` holds text such as "KES 1,240 · no category" | PK key | skipped_items_repository:52 (batch),67 | same | Money text is denormalised and goes stale after an edit | Retain; render `detail` live |
| DailyAmounts | SNAP (derived) | Home's daily amount per day | PK day | daily_amounts_repository:27 (called from home_safe_provider:68) | habits_providers:148, income_providers:430 | A persisted calculation, overwritten through the day, and it depends on which screen opened first | Retain as a labelled snapshot (inputs version), or derive |
| QuickRecords | OPS + REL | Business quick entries: `amountMinor`; `transactionId` link; credit purchases have no transaction | FK category, debt, transaction setNull. Missing: **unique `transaction_id`**; `itemId` FK | quick_records_repository:157,396,491; categories_repository:199 (raw); space_queries:101 | books_adjustments_journal (dependency), sales_providers, people_providers | The same money lives in QuickRecords and Transactions. Linking writes LoanPayments with no transaction id (takeOffOwed :658-693) | Consolidate: a record references a canonical event. Allocations go to an allocation table with `transaction_id`; unique link |
| AppSettings | CFG (+ hidden ledger state) | Key/value | PK key | 23 sites (e.g. app_settings_repository:38, plan_repository:806,834, savings_repository:166, sacco_links:146, split_repository:143, migr app_database:791,1276,1466,1588,1678) | everywhere | Holds money-affecting state: `currency.rates`, `currency.settings`, `mpesa.trackFuliza` (D12), `ledger.ownMoveAnswers` (C6), `journal.consultingLinked`, `journal.exchangeRates`, `plan.carried_arrears`, `goals.keptAside`, `income.rainyDayFund` | Retain for UI config. Move ledger state (rates, own-move answers, journal markers) into typed tables |
| AskConversations / AskMessages / AskShortcuts | OPS | Ask chat; `answerJson` snapshots numbers "as of" | FK cascade; unique word | ask_repository:120-213 | ask_* | The numbers are a snapshot with a timestamp, which is acceptable | Retain |
| FireflyOutbox | OPS (queue) | Pending sends | PK txnId (no FK) | firefly_space_store:35-137; triggers firefly_triggers:22-35 | firefly_sender | — | Retain |
| FireflySent | EVD (external mirror) | What was sent; hash | PK txnId | firefly_space_store:160; space_move_repository:500 | firefly | Reads the journal through `JournalRepository.sync()` (firefly_space_reader:45) | Retain |
| FireflyAccounts | EVD (external mirror) | Remote account ids + `opening` text | PK key | firefly_space_store:204,215 | firefly | Stores a copy of the opening (by design, as the remote state) | Retain |
| ShareChanges / ShareState / SharePeers / ShareDirty / ShareFiles | OPS (sync log) | Field-level CRDT log, keys, peers | unique hlc; PKs | share_repository:176-1698; share_triggers:40-100 | share_repository | **Applying writes to ledger tables through `customStatement`**, which drift never reports (C-T1-2) | Retain. Notify ledger tables after apply |
| ShareSeen | **LEG** | — | — | only a delete (share_repository:547) | none | Dead | **Retire** |

## 2. Current ER (scope)

```mermaid
erDiagram
  ACCOUNTS ||--o{ TRANSACTIONS : "account_id"
  ACCOUNTS ||--o| SACCO_DETAILS : "account_id (cascade)"
  ACCOUNTS ||--o{ BALANCE_RECORDS : "account_id (cascade)"
  ACCOUNTS ||--o{ MOVED_TRANSACTIONS : "account_id (cascade)"
  ACCOUNTS ||--o{ RECONCILIATION_EXCEPTIONS : "account_id (cascade)"
  ACCOUNTS ||--o| ACCOUNT_RATES : "account_id (cascade)"
  ACCOUNTS ||--o{ IMPORTS : "account_id"
  TRANSACTIONS ||--o| TRANSACTIONS : "transfer_pair_id (no unique, no symmetry)"
  ACCOUNTS ||--o{ TRANSACTIONS : "transfer_account_id (setNull)"
  TRANSACTIONS ||--o{ TRANSACTION_PARTS : "cascade"
  TRANSACTIONS ||--o{ TRANSACTION_TAGS : "cascade"
  TAGS ||--o{ TRANSACTION_TAGS : "cascade"
  TRANSACTIONS ||--o{ DECLINED_TRANSFERS : "outflow_id / inflow_id (cascade)"
  TRANSACTIONS |o--o{ QUICK_RECORDS : "transaction_id (setNull, not unique)"
  TRANSACTIONS |o--o{ RECONCILIATION_EXCEPTIONS : "resolution_transaction_id"
  JOURNAL_ENTRIES ||--o{ POSTINGS : "entry_id"
  JOURNAL_ENTRIES |o--o{ JOURNAL_ENTRIES : "reverses (not unique)"
  ASK_CONVERSATIONS ||--o{ ASK_MESSAGES : "cascade"
  IMPORT_BATCHES ||--o{ IMPORT_ROWS : "cascade"
  ACCOUNTS {
    int id PK
    int opening_balance_minor
    text opening_balance_source
    datetime opening_date
    text currency
  }
  TRANSACTIONS {
    int id PK
    int account_id FK
    int amount_minor
    text direction
    int fee_minor
    text currency
    int fx_rate_micros
    text receipt_no
    text dedupe_key
    text message_hash
    text twin_message_hash
    int balance_after_minor
    int other_balance_minor
    int owed_after_minor
    int transfer_pair_id
    int debt_id
    int lent_loan_id
    text link_id
  }
  JOURNAL_ENTRIES {
    int id PK
    text source_kind
    int source_id
    text memo
    int reverses
    int account_id
  }
  POSTINGS {
    int id PK
    int entry_id FK
    text account
    int amount_minor
    text currency
    int rate_micros
  }
  BALANCE_RECORDS {
    int id PK
    int account_id FK
    int amount_minor
    text link_id UK
    text space_id
  }
  RECONCILIATION_EXCEPTIONS {
    int id PK
    int account_id FK
    datetime period_start
    datetime period_end
    int gap_minor
    text status
  }
  QUICK_RECORDS {
    int id PK
    int amount_minor
    int transaction_id
    int debt_id
  }
```

Logical links that are not declared:
- `journal_entries.source_id` points to `transactions.id`, `accounts.id` or consulting rows, chosen by `source_kind`.
- `journal_entries.account_id` and `postings.account` (`money:<id>`) point to `accounts.id`.
- `transactions.lent_loan_id` points to `lent_loans.id`.
- `balance_records.transaction_id` holds an old id.
- `deleted_transactions.transaction_id`, `firefly_outbox/sent.transaction_id`.
- `set_aside_messages.message_hash` and `review_items.message_hash` match `transactions.message_hash/twin_message_hash`.
- `moved_transactions.dedupe_key` matches `transactions.dedupe_key`.
- `transactions.other_balance_minor` is copied to `savings_readings.balance_minor`.
- `transactions.link_id` matches `balance_records.link_id` across space databases.
- `quick_records.item_id` points to `items.id`.
- `journal_dirty.account_id` points to `accounts.id`.
- `imports` rows are linked to the transactions they added only through `dedupe_key`.

## 3. Proposed target ER (scope)

> Doc 20 §5 merges this `allocations` table with T3's `money_allocations` and T2's `loan_settlements` into one `money_allocations` table, and folds T2's savings reconciliations into `reconciliation_items`. The rates proposal extends `rate_snapshots` instead of adding a new table.

`[S]` marks a schema change that needs approval. Space databases stay separate. There is no universal table, and the journal stays the only posting engine.

```mermaid
erDiagram
  ACCOUNTS ||--o{ TRANSACTIONS : "account_id"
  TRANSACTIONS ||--o{ EVIDENCE : "transaction_id  [S]"
  EVIDENCE }o--o| REVIEW_ITEMS : "message_hash"
  TRANSACTIONS ||--o{ TRANSACTION_PARTS : "allocation (sum = amount)"
  TRANSACTIONS ||--o{ ALLOCATIONS : "transaction_id: sale/invoice/loan/record  [S]"
  TRANSACTIONS ||--o{ PAIR_EVIDENCE : "outflow_id / inflow_id  [S]"
  TRANSACTIONS ||--o| PENDING_SETTLEMENTS : "outflow_id  [S]"
  ACCOUNTS ||--o{ BALANCE_OBSERVATIONS : "account_id  [S]"
  TRANSACTIONS |o--o{ BALANCE_OBSERVATIONS : "from transaction (incl. other account)"
  JOURNAL_ENTRIES ||--o{ POSTINGS : "entry_id"
  JOURNAL_ENTRIES |o--o| JOURNAL_ENTRIES : "reverses UNIQUE  [S]"
  JOURNAL_ENTRIES ||--o| RECONCILIATION_ITEMS : "balance_difference entry_id  [S]"
  RECONCILIATION_ITEMS |o--o| CORRECTIONS : "resolution  [S]"
  BALANCE_OBSERVATIONS ||--o{ RECONCILIATION_ITEMS : "checkpoint"
  PERIOD_CLOSES ||--|| PERIOD_CLOSES : "snapshot_json (immutable)"
  EVIDENCE {
    int id PK
    text kind "sms|statement_line|manual|balance_record|firefly"
    text key UK "normalised receipt+amount+dir+account | sms platform id | line hash"
    int transaction_id
    text state "linked|set_aside|moved|deleted|possible_duplicate"
    text space_id
    text snapshot_json
  }
  PAIR_EVIDENCE {
    int outflow_id
    int inflow_id
    text status "suggested|proven_code|proven_account|person_confirmed|declined"
    text reason
  }
  PENDING_SETTLEMENTS {
    int outflow_id PK
    int to_account_id
    text status "pending|settled|reversed|expired|disputed"
    datetime expires_at
  }
  BALANCE_OBSERVATIONS {
    int id PK
    int account_id
    datetime at
    int balance_minor
    text kind "reported|available|owed|claimed|statement_close"
    int transaction_id
    int import_id
  }
  RECONCILIATION_ITEMS {
    int id PK
    int journal_entry_id UK
    int account_id
    int amount_minor
    text status "open|explained|written_off"
    text reason
  }
  ALLOCATIONS {
    int id PK
    int transaction_id
    text target_kind
    int target_id
    int amount_minor
  }
```

Mapping:
- `evidence` replaces SetAsideMessages, MovedTransactions, DeletedTransactions (the snapshot moves into `snapshot_json`) and `twin_message_hash`. It also takes the identity columns of Transactions and BalanceRecords; keep those as read-only legacy until v+2. Deterministic unique keys make merges idempotent (A1, A2, A4, A13).
- `pair_evidence` replaces DeclinedTransfers. Only proven or confirmed pairs set `transfer_pair_id`, under a unique index and a symmetry trigger (C1, C-T1-3).
- `pending_settlements` replaces `transferAccountId`-waits and "waiting for the bank" (C3, C4).
- `balance_observations` replaces the five checkpoint columns. It removes the `otherBalanceMinor` → SavingsReadings copy (E1) and the `Imports.closing` duplicate. `Imports` keeps header evidence and drops `reconciliationGapMinor` (derive it instead).
- `reconciliation_items` is keyed to the journal entry that posted the difference. It replaces ReconciliationExceptions (B1, B4, B13).
- `allocations` with `transaction_id` covers QuickRecords links, the LoanPayments link that `takeOffOwed` creates, and (other reviewers) SalePayments and InvoicePayments. Each gets a unique (target, transaction) key and a Σ ≤ transaction amount check.
- Retire `ParserPacks`, `ShareSeen`, `CreditNotes`, `CreditNoteLines`.
- Rates: one dated `rates` table with source and purpose. It replaces AppSettings `currency.rates` and absorbs RateSnapshots (keep the RateSnapshots rows). `FxSnapshots` stays as the document snapshot; `Postings.rateMicros` stays as the posting snapshot. Store exact rates (C7).

## 4. Shared ledger invalidation

Three mechanisms keep figures current today, and they do not agree:

1. **SQLite triggers → `journal_dirty`** (journal_repository.dart:988-1048) on `transactions`, `accounts`, `categories` (update/delete), `payees` (update/delete) and `balance_records`.
2. **`JournalKeeper`** (journal_repository.dart:1323-1333) runs `sync()` on drift updates to `transactions`, `payees`, `categories`, `accounts`, `declined_transfers` and `balance_records`.
3. **`ledgerTableUpdates`** (transactions_repository.dart:1531-1575), which feeds `ledgerChangesProvider` and the journal `generation` that keys `journalAtGenerationProvider`/`readJournal`. It covers 40 tables.

Consulting and adjustment postings are refreshed only inside `sync()`, by a sha256 over 18 dependency tables (consulting_journal.dart:33-40, books_adjustments_journal.dart:30-43). `entries()` calls `sync()` (journal_repository.dart:727), so they refresh only when something reads the journal. Reads happen only when the generation moves.

**Journal inputs that do not move the generation** (test `db_core_ledger_invalidation_test`): `client_credits`, `debt_interest_adjustments`, `fx_snapshots`, `invoice_write_offs`, `reimbursable_expenses`. A write to any of them leaves Balances, Books, net worth and every `readJournal` reader on the old postings until an unrelated ledger write.

**Raw SQL writes that no listener sees.** Drift's `customStatement` does not notify streams (drift 2.35.4 `connection_user.dart:433-439`). No code calls `markTablesUpdated`/`notifyUpdates`. Affected ledger writes:
- share apply: `share_repository.dart:1437,1522,1529,1647,1656,1691`
- category merge: `categories_repository.dart:187-199`
- `sacco_links.dart:65,101,111,117`
- `account_edits.dart:222`

The triggers still mark `journal_dirty`, but the generation and `ledgerChangesProvider` do not move. Confirmed for share apply (test). The category merge also deletes a category through the drift API, which notifies. The others are hypotheses.

Other money-significant tables outside `ledgerTableUpdates`: `sacco_details`, `account_rates`, `rate_snapshots` (covered by the converter key), `period_closes`, `reconciliation_exceptions`, `journal_entries`/`postings` themselves, `client_receipts`, `client_receipt_entries`, `credit_notes`, `tax_payment_allocations`, `expense_allocations`, `goals`, `budget_moves`. The last six belong to other reviewers to judge.

## 5. Confirmed inconsistencies

| ID | Finding | Location | Example: expected vs actual | Test → result |
|---|---|---|---|---|
| C-T1-1 (DB-11) | Five journal inputs missing from the shared ledger stream | transactions_repository.dart:1531-1575 vs consulting_journal.dart:33-40, books_adjustments_journal.dart:30-43 | Saving an FX snapshot should move the generation; it stays 0. One test per table | `db_core_ledger_invalidation_test`: 5 table tests + "saving an FX snapshot…" **FAIL**; 17 controls + "control: a transaction write" **PASS** |
| C-T1-2 (DB-14) | Shared-space apply writes transactions/accounts with raw SQL, so no ledger notification | share_repository.dart:1647,1656 (+1437,1522,1529,1691); no notifyUpdates anywhere | Member adds EXAMPLE Market 2,340: the row arrives, but `ledgerTableUpdates` emits 0 times (expected ≥1). Home, Activity and the journal generation stay stale | "a transaction that arrives from another member…" **FAIL** |
| C-T1-3 (DB-10) | `match()` re-pairs an already-paired inflow and leaves the old outflow one-sided | transactions_repository.dart:801-807, 920-931 | Bank −1,000 and SACCO −1,000 both matched to M-Pesa +1,000. Expected: no one-sided rows, and 1,000 recognised as spending or unsorted. Actual: row 1 points at 3, 3 points at 2, and the journal holds **ownTransfers = +1,000 forever** (money:1 −1,000, money:2 −1,000, money:3 +1,000) | `db_core_transfer_pair_test` "matching an inflow that is already paired…" **FAIL** (`[1]`) |
| C-T1-4 (DB-10) | No unique index on `transfer_pair_id`; two rows can claim one partner | tables.dart:717-718 | Expected the third pointer to be refused; it is accepted | "the schema refuses a transfer pair that does not point back" **FAIL** |
| C-T1-5 (DB-36) | A journal entry can be reversed twice | tables.dart:872-873; journal_guard.dart skips `reverses IS NOT NULL` | Second reversal of a 250 entry is accepted, leaving −250 in spending | `db_core_constraints_test` "an entry can be reversed only once" **FAIL** |
| C-T1-6 (DB-36) | Postings can be edited in place (decision 0018 says never) | tables.dart:900-914 | `UPDATE postings SET amount_minor*2` succeeds | "a posting is never edited in place" **FAIL** |
| C-T1-7 (DB-37) | Negative transaction amount accepted (sign is in `direction`) | tables.dart:608-609 | Outflow −100 inserted, which reads as money in | "a transaction amount is never negative" **FAIL** |
| C-T1-8 (DB-37) | `transactions.lent_loan_id` has no FK | tables.dart:660 | Dangling id 999 accepted; the row leaves spending as lending (ledger_role.dart:142) | "a transaction names only a lent loan that exists" **FAIL** |
| C-T1-9 (DB-3) | One transaction can settle several quick records, and each writes its own LoanPayments | quick_records_repository.dart:466-472, 658-693; sales_providers.dart:385-400 | "Customer paid" twice on one KES 500 receipt. Expected repaid 500 with 1 link; actual **repaid 1,000 with 2 links** | `db_core_quick_record_link_test` **FAIL**; `db_core_constraints_test` "one transaction settles at most one quick record" **FAIL** |
| C-T1-10 (DB-39) | `Imports.reconciliationGapMinor` is a persisted calculation, never refreshed | written statement_importer.dart:449, read :61; only other write account_edits:217 (accountId) | Import with a 400 gap, then add the missing line: history still shows 400 | Code path only |
| C-T1-11 (DB-40) | Four dead tables | §0 | — | grep (no writes, no reads) |
| C-T1-12 (DB-41) | Four tombstone mechanisms with different keys (hash, dedupeKey, id snapshot, resolved review item) | tables.dart:820-836, 1164-1189, 1120-1138 | Root of A13. Merges and moves cannot be undone uniformly | Structural |
| C-T1-13 (DB-42) | Seven places store an exchange rate | §1 RateSnapshots row | Rates for one day can disagree between the converter, a posting and a tax figure | Structural (C7 is the lossy part) |

Test totals: **15 fail by design, 18 pass** (17 table controls + 1 transaction control).

Run with: `flutter test --no-pub test_audit/db_core_*`. Analyze is clean (`--fatal-infos --fatal-warnings`).

## 6. Hypotheses (not confirmed)

- H-T1-1: The raw-SQL writes in `sacco_links` (sacco_details, accounts) and `account_edits:222` never notify. SACCO loan and shares figures stay stale until the next ledger write.
- H-T1-2: `JournalRepository.sync()` runs from about 8 call sites outside `JournalKeeper` (share_repository ×5, balances_repair ×2, space_leak_repair, firefly). All share one drift connection, so overlapping transactions are serialised. A double reversal (C-T1-5) therefore needs a logic slip rather than a race; only the schema leaves the door open.
- H-T1-3: Every `sync()` (after every transaction write) reads every row of 18 tables and hashes them (`tablesFingerprint`). `_seenAdjustments` and `_seenConsulting` are in memory, so the first sync after each start reposts-compares everything. This is a performance risk on large business spaces.
- H-T1-4: Deleting a duplicate M-Pesa row (balances_repository:206, balances_repair:513) leaves the M-Shwari reading copied from its `otherBalanceMinor` unless `_readingsFromMessages(full: true)` runs. That would leave a stale observation feeding E1.
- H-T1-5: Range Clear data (`space_queries.dart:90-108`) deletes transactions dated in closed months with no PeriodCloses check. The journal post-forwards the reversals, but the closed month's `snapshotJson` no longer matches the records.
- H-T1-6 (overlaps B1/B4/B13): A ReconciliationExceptions `written_off` answer posts nothing to the journal, so Not yet sorted still holds the amount while Balances shows it as ignored (overlaps B1/B4/B13).
- H-T1-7 (the reverse direction of DB-3, which T3-R3 confirms for consulting): `customerPaidBy` can also link a transaction that a SalePayment already links. Nothing across the two tables refuses it; only the automatic matcher checks both sets.

## 7. Consolidation recommendations (priority)

1. **P0, no schema change.**
   - Add `clientCredits`, `debtInterestAdjustments`, `fxSnapshots`, `invoiceWriteOffs` and `reimbursableExpenses` to `ledgerTableUpdates`. Better: build the list from `ConsultingJournal.dependencies ∪ BooksAdjustmentsJournal.dependencies ∪ journal inputs`, so the two can never drift, and keep the generated-list test.
   - After every raw-SQL ledger write, call `notifyUpdates` (share apply, sacco_links, account_edits, categories merge).
   - Make `match()` unmatch any existing partner of either side first, or refuse.
   - Make `QuickRecords.link` refuse a transaction that is already linked (check both QuickRecords and SalePayments).
2. **P1 schema (approval), additive and cheap.**
   - Partial unique index `journal_entries(reverses) WHERE reverses IS NOT NULL`.
   - `BEFORE UPDATE` triggers on `postings` (all columns) and `journal_entries` (except `account_id`, which `tagAccounts` sets), raising ABORT.
   - Partial unique `transactions(transfer_pair_id)`, plus a symmetry check in the pairing code (SQLite cannot enforce symmetry declaratively; a trigger can).
   - Partial unique `quick_records(transaction_id)`.
   - `CHECK (amount_minor >= 0)` on transactions and balance_records. This needs a table rebuild in SQLite, so add it through `TableMigration` at the same version as other rebuilds.
   - FK on `lent_loan_id` (rebuild).
3. **P1 schema.** Add `evidence` (with tombstones) and `pair_evidence`. Backfill deterministically from the current columns:
   - each `message_hash`/`twin_message_hash`/`dedupe_key`/`receipt_no` becomes an evidence row;
   - `set_aside_messages`, `moved_transactions` and `deleted_transactions` become `state` rows;
   - `declined_transfers` becomes `pair_evidence(declined)`;
   - current pairs become `pair_evidence`. Proven means the receipt/linkedReceipt codes match; otherwise the pair is `suggested` unless the person matched it. That last part comes from the own-move answers in AppSettings, which are coarse, so mark the pair `legacy_unknown`.
4. **P2 schema.**
   - `balance_observations`: backfill from the five checkpoint columns, `imports.closing/opening` and `savings_readings.fromMessage`.
   - `reconciliation_items` keyed to the `balanceDifference` entry: backfill by matching window to entry date. Unmatched exceptions become review items.
   - `allocations`.
   - A dated `rates` table.
5. **P3.** Drop `parser_packs`, `share_seen`, `credit_notes` and `credit_note_lines` once two releases have shipped without reads (keep them in backups' restore path).

## 8. Migration notes

- **Reuse what exists.** `PreUpgradeCopy` (byte copy before upgrade), `UpgradeGuard` + `UpgradeFigures` (per-account balance, row counts, journal total per currency before and after, `upgrade_checks.dart`), `tablesFingerprint`, and `JournalRepository.backfill` (rebuild + `openGaps` + `unbalanced`). Each new step adds its own before/after figures: count of evidence rows equals count of distinct identity values; pairs are preserved or downgraded, never added. Any unexplained change in an account balance or a journal currency total aborts the transaction, which rolls back whole (app_database.dart:189-200).
- **Additive first.** New tables are backfilled while old columns stay written (dual-write) for one version. Readers switch next; old columns are dropped last. Constraint additions that would reject existing rows run the conflict query first (as `journalGuardConflicts` does) and park offenders as review items, never delete them.
- **Space isolation.** Every step runs per space database through the existing per-database upgrade; cross-space `link_id` stays a string link.
- **Rollback.** Restore the pre-update copy; in-place downgrade stays unsupported (app_database.dart:197).
