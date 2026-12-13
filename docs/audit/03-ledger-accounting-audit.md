# 03 — Ledger and double-entry accounting audit

Scope: `lib/src/domain/books/`, `lib/src/domain/ledger/`, `lib/src/data/repositories/journal_repository.dart`, `lib/src/features/books/application/books_providers.dart`, `lib/src/data/database/{tables,app_database}.dart`. Branch `claude/financial-audit` (from `dev`). Synthetic data only.

## Summary of the design as it exists

- Stored journal: `journal_entries` + `postings` (tables.dart:681-741), integer minor units, signed debit-positive, one currency per posting. Entries are append-only: a changed/gone source gets a **reversal** row (`reverses` FK) dated at the original `occurredAt`, then a new entry (journal_repository.dart:340-370, 822-836).
- Posting is **derived**: `postJournal()` (journal.dart) recomputes the wanted entries from records; `_repostOnce` diffs by `(sourceKind, sourceId)` + a shape string and writes the delta inside `_db.transaction` (journal_repository.dart:209-226, 302-390).
- Business books (`Books.of`, books.dart:200-370) add **unstored** entries on top of the stored journal: restock, stock, credit sales, credit purchases, owed-before, withheld tax.

## Control checklist

| Control | Result | Ref |
|---|---|---|
| Every posted entry balances | Not enforced at construction or insert; only detected after the fact | LG-01 |
| Posting atomic | Yes, sync/rebuild in `_db.transaction`, batch insert | jr.dart:209, 223, 853-872 |
| Idempotent re-run | Yes, shape compare keeps unchanged entries | jr.dart:346-366 |
| Duplicate events can't double-post | Within stored journal: keyed by (source, id), extras reversed. No DB uniqueness; generated business entries not keyed | LG-04, LG-05 |
| Account classes / normal balances | `BookAccount.debitNormal`, `balanceOf` flips sign (books.dart:380-398) | OK |
| Exact integer money | Integer minor units; FX revaluation uses `double` division then `round()` | LG-09 |
| Currency boundaries | Per-currency balance/trial balance; non-KES dropped downstream (net_worth) | LG-10 |
| Reversals preserve history | Yes for stored journal; not for generated business entries | LG-05 |
| Corrections traceable | `balanceCorrections` vs `notYetSorted` by confirmation (journal.dart:304-322); no user/reason on reversal rows | LG-07 |
| Opening balances | Posted against `openingBalances` (journal.dart:~260-268) | OK |
| Suspense resolution | Not yet sorted is aggregate; gaps netted | LG-02 |
| Transfers not income/expense | Via Money in transit; P2P-in/unlinked loans as income | LG-11 (fixed for P2P, phase 2) |
| Transfer fees separate | `BookAccount.fees` lines (journal.dart:365) | OK in journal; safe-to-spend excludes fees (fix in progress) |
| Personal/business boundary | `heldForSpace`/`ownersAccount`, decision 0027 | OK, not deeply tested here |
| Reports reproducible | No; past periods change silently | LG-03 |
| Period close | Absent | LG-03 |

## Findings

### LG-01 JournalEntry can be constructed and stored unbalanced
- Severity: High. Status: Verified defect — **Fix in progress (claude/money-correctness)** (journal balance enforcement at posting).
- Existing: `JournalEntry` constructor (books.dart:72-81) only drops zero lines; `isBalanced` (:96) is a getter nobody calls on the write path. `_JournalWrites.post/flush` (jr.dart:~805-872) inserts whatever lines it gets. `Postings` comment "sum to zero in each currency" (tables.dart:719) is not a constraint. `unbalanced()` (jr.dart:653-664) and `Books.unbalanced` (books.dart:373-376) are used only in tests (e.g. test/helpers/journal_history.dart:53).
- Expected: reject (assert/throw) on construction in debug and refuse to flush an unbalanced entry in release; per-currency zero sum.
- Impact: one bad posting rule silently breaks the trial balance; Not-yet-sorted/net-worth figures become wrong with no signal.
- Repro: `JournalEntry(source: transaction, sourceId: 1, at: t, currency: 'KES', lines: [JournalLine(BookAccount.money(1), 100000)])` constructs; post via a test double of `postJournal` → `journal.unbalanced()` returns `[id]`.
- Regression test: property test over `postJournal` fixtures asserting every entry `isBalanced`; repository test that `flush` throws on an unbalanced entry and the transaction rolls back.
- Migration: run `unbalanced()` on upgrade and log/report before enforcing (see 09).

### LG-02 `openGaps()` nets opposing reconciliation differences
- Severity: High. Status: Verified defect.
- Existing: jr.dart:668-683 sums every `balanceDifference` posting to `money:<id>` across all time and drops accounts whose sum is 0. Each gap is incremental: after a checkpoint the walk resets `running = reported` (journal.dart:278-283), so a +KES 5,000 gap in March and a -KES 5,000 gap in June produce `{}` — the account reports as reconciled. It also reads `entries()` (not `live`) — fine since reversals cancel — but loses dates entirely.
- Expected: each assertion is its own reconciliation exception with status (open/explained/confirmed); "reconciled" means no open exceptions, not net zero. Absolute-value or per-checkpoint listing at minimum.
- Root cause: suspense is an account balance, not a list of items. The same netting applies to the `notYetSorted` balance shown to users.
- Impact: missing transactions that offset (e.g. an unrecorded KES 5,000 receipt and a later unrecorded KES 5,000 payment) are hidden; `backfill` (jr.dart:707-720) logs nothing.
- Repro: account opened 0; txn A reported balance 10,000 while records give 5,000 (gap +5,000); txn B reported 5,000 while records give 10,000 (gap -5,000). `openGaps()` → `{}`.
- Fix: `reconciliation_exceptions` table (see 09) or at least `openGaps()` returning per-entry gaps; UI lists items.
- Test: the repro above expects two open items.

### LG-03 No period close; reversals backdated → past reports are not reproducible
- Severity: High. Status: Verified defect / Architectural risk.
- Existing: reversal rows copy the original `occurredAt` (jr.dart:822-830; tables.dart:684-686 "so the two cancel out in every period"). Any edit to an old transaction, category, payee or account fires triggers (jr.dart:738-800) that repost it; Books/reports filter by `at` only (books.dart:384-398, books_providers.dart:55-57). `recordedAt` exists but nothing filters "as known at". No lock date anywhere (grep for period close/lock: none). `day_closes` is a cash-up record, not a ledger lock.
- Expected: a closed period is immutable; later corrections post in the open period (dated now, referencing the original) or require explicit reopen with audit.
- Impact: a filed tax/VAT period or exported P&L can change after the fact without trace in the report; tax figures (doc 04) inherit this.
- Repro: Jan sale KES 10,000 categorised Sales; in March recategorise to Owner capital → January income becomes 0 on re-run.
- Fix: `period_closes` table + guard in `_repostOnce`: for changes in a closed period post the reversal/new entry at the first open date with memo linking the source; "as-at" reporting via `recordedAt <= snapshot`.
- Migration: additive table, no closed periods by default (no behaviour change until owner closes). Owner review required.

### LG-04 No database uniqueness for one live entry per source
- Severity: Medium. Status: Architectural risk.
- Existing: index `journal_entries_source` is non-unique (tables.dart:677). Single-flight is in-process (`JournalKeeper._running`, jr.dart:999-1052). Duplicates are self-healed on next sync (extras reversed, jr.dart:350-360) but `entries(live:true)` could return two in between. Two isolates/backup-restore could race.
- Fix: partial unique index is not expressible on "not reversed" directly; add `superseded_by`/`is_live` column and `UNIQUE(source_kind, source_id, account_id) WHERE is_live=1`. Test: two concurrent `sync()` calls produce one live entry.

### LG-05 Business-book entries are generated, never stored: no audit history, no dedupe
- Severity: High. Status: Verified defect / Architectural risk.
- Existing: books.dart:226-370 builds restock, stock, creditSale, creditPurchase, owedBefore, withheld entries on every read from current rows (`creditSales`, `creditPurchases`, `owedBefore`, `stockEntries`, `bookEntries` — books_providers.dart:58-76). Deleting/editing a credit sale or stock move erases its past effect with no reversal; nothing dedupes (e.g. a sale payment both linked to a transaction and recorded as credit is not cross-checked here). These entries are not filtered by `to` before `Books.of` (only the stored journal is, books_providers.dart:55-57) — harmless for `balanceOf(to:)` but inconsistent. `owedBefore` is dated at the earliest account opening (`_booksStart`, :80-85) so adding an older account moves receivable openings.
- Expected: same append-only posting with reversal as transactions.
- Impact: receivables, payables, inventory, WHT receivable and P&L history are mutable; tax/report reconstruction impossible.
- Repro: credit sale KES 3,000 on 1 Feb; report Feb receivables = 3,000; delete the sale in April; Feb receivables = 0, no reversal row.
- Fix: post these sources through `postJournal`/`_repostOnce` (new JournalSource values already exist except `restock`), keyed by source id. Migration in 09 §4.1.

### LG-06 Restock reclassification depends on transaction role at read time
- Severity: Medium. Status: Partly confirmed.
- books.dart:226-251: only if `roleOf(e) == spending`; if the role changes (e.g. P2P rule fix in progress) stock silently stops being capitalised for past periods. Covered by LG-05 fix.

### LG-07 Corrections lack actor/reason; dates partially modelled
- Severity: Medium. Status: Verified defect.
- Dates: occurrence = `occurredAt`; posting/recording = `recordedAt` (same for both); reversal date = original `occurredAt` (no own effective date); reporting period = derived from `occurredAt`; no period. Reversal rows carry no reason (memo copied from original), no link to which record change caused it.
- Fix: `reason` / `cause` column on reversal (source changed, source deleted, rule change/rebuild), set in `_repostOnce`. Additive migration.

### LG-08 `rebuild()` on upgrade can rewrite history wholesale
- Severity: Medium. Status: Architectural risk.
- `backfill` runs `rebuild()` for upgrades from <35 (app_database.dart:642-652); any posting-rule change ships as silent reversals+reposts of all history. Failure is swallowed and marked for later rebuild (jr.dart:707-720). No before/after financial-position comparison. See 09 §5.

### LG-09 FX revaluation uses floating division
- Severity: Low. Status: Verified (code), impact small.
- jr.dart:~935-945 `(lotInBase * left.abs() / lot.abs()).round()` and `(baseMinor * left / minor).round()` use `double`. Exact for magnitudes < 2^53 but rounding residue accumulates per lot into Currency exchange; not reproducible if lot order changes. Fix: integer `(a*b + c~/2) ~/ c` with banker's/half-up rule. Test: many small partial withdrawals sum exactly.

### LG-10 Currency boundary in consumers
- Severity: Medium. Status: Verified (cross-ref). net_worth.dart:43-52 drops non-KES balances; Books are per-currency. Covered in doc for net worth; ledger itself is correct per currency.

### LG-11 P2P money-in / unlinked loans posted as income
- Severity: High. Status: Fixed for P2P (claude/phase2-money). ledger_role.dart:100-165. In Personal, uncategorised P2P (and, with PF-01, any uncategorised) money in posts to Awaiting payee, not income; journal reposted by migration v66. Business spaces unchanged. Unlinked loans: no robust link, unchanged.

### LG-12 Posting writes compute ids manually
- Severity: Low. Status: Architectural risk. `flush` reads `sqlite_sequence`/MAX(id) and assigns ids (jr.dart:853-872); safe inside a single writer transaction, unsafe if another writer inserts concurrently (shared/restored DB). Prefer `insertReturning`.

## Test coverage notes
- Balance checks exist in feature tests (`books.unbalanced` in sales/invoices/tax/close-day tests; `journal.unbalanced()` in test/helpers/journal_history.dart:53).
- No test for netting in `openGaps`, period immutability, generated-entry history, or concurrent sync.
