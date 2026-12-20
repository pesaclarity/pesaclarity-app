# Audit area A — ingestion, identity and deduplication

Repository (branch ledger-phase-1). All tests are in
`test_audit/` and use synthetic data only. Each test
asserts the **correct** behaviour, so a failing test proves the defect.
Run with:

```

flutter test --no-pub test_audit/<file>_test.dart
```

Result at time of writing (`flutter test --no-pub test_audit/`): 5 files,
22 tests — **4 pass** (regressions that hold), **18 fail** (each failure is
one of the defects below).

| File | Pass | Fail (defect) |
|---|---|---|
| statement_dedupe_audit_test.dart | lead regression, 1 SMS + 2 date-only lines (pure), overlapping KCB imports | A1 ×2, A2, A3 |
| sms_identity_audit_test.dart | rescan / read-again adds nothing | A4 ×2, A5, A6 ×2 |
| reversal_manual_audit_test.dart | — | A7 ×2, A8, A9, A10, A11, A14 |
| card_twin_audit_test.dart | — | A12 |
| deleted_rescan_audit_test.dart | — | A13 |

Root theme: identity is decided by **four different keys** (message hash +
arrival window, `dedupeKey` = receipt|amount|minute, twin match by
amount+window, statement match by receipt/amount/window/day) and the
weakest of them — `dedupeKey` with an empty receipt, and amount-plus-window
twin matching — is allowed to **merge or drop** a transaction instead of
flagging it. Conversely, evidence from different sources (manual, statement,
SMS) is only reconciled in one direction (statement → existing rows), so the
same money arriving in the other order is stored twice.

---

## Confirmed defects

### A1 — Statement lines without a reference are dropped as "duplicates" of each other (High)

- **Where:** `ujumbe_parsers: lib/src/parser.dart:203-214`
  (`dedupeKeyFor` → `'|amount|minute'` when `receipt` is null) feeding
  `lib/src/data/repositories/transactions_repository.dart:215-240`
  (`addNew`: any stored row on the account with the same key ⇒ `continue`).
  Statement rows reach it from
  `lib/src/features/statements/application/statement_importer.dart:398-405`.
  The reversal line loses its receipt in the reader:
  `ujumbe_parsers: statements/statement_reader.dart:473` (`receipt: undone != null ? null : line.reference`).
  Mis-reported count: `statement_importer.dart:454,466` (`duplicateCount: parsed.length - added`).
- **Test:** `test_audit/statement_dedupe_audit_test.dart` — group "A1 …" — **FAILS** (2 tests).
- **Example 1:** KCB statement (date-only), 10 Nov: two KES 30 charge lines with
  no reference, balances 9,970 then 9,940; opening 10,000, closing 9,940.
  Expected: 2 rows, gap 0. Actual: **1 row**, import summary
  `added=1 duplicates=1 gap=-3000` — the dropped line is reported as
  "already captured from SMS" and the statement shows a KES −30 gap.
- **Example 2:** two failed KES 400 transfers given back the same day (two
  reversal lines, receipts dropped by the reader). Expected 4 rows. Actual
  **3 rows**, `gap=+40000` (KES 400 of real money missing).
- **Root cause:** `matchStatementLines` correctly leaves both lines
  unmatched (matching is one-to-one), but `addNew` then treats the second
  line's key `"|3000|2026-11-09T21:00Z"` as already stored. A key with no
  receipt and a date-only time is not an identity.
- **Affected:** account balance (Balances, On hand, net worth), fees,
  spending/refunds, statement reconciliation (a gap appears and invites a
  "correction" that invents money instead of restoring the line), import
  summary counts.
- **Fix:** never dedupe on a key whose receipt part is empty; statement
  rows should be inserted exactly as `matchStatementLines` decided (it is
  already one-to-one) — e.g. an `addNew(…, trustCallerMatching: true)` path
  or a statement-specific key `stmt:<fileHash>:<lineIndex>`. Report
  "duplicates" only for lines actually matched.
- **Migration:** past imports may have silently lost such lines. Replay: for
  each `imports` record, re-read is impossible (PDF not kept), but the
  recorded `reconciliation_gap_minor`/`duplicate_count` vs. matched SMS can
  flag imports that likely lost lines; ask the user to re-import those
  statements (the fixed matcher adds only what is missing).

### A2 — An SMS that arrives after its statement line is stored a second time (Critical)

- **Where:** `lib/src/data/repositories/message_twins_store.dart:19-31`
  (`findTwin` ignores incoming non-SMS rows and only searches stored rows
  with `source = sms`); `transactions_repository.dart:229` (key differs:
  statement key has midnight, SMS key has the message minute); nothing else
  compares an incoming SMS with stored statement rows.
- **Test:** `test_audit/statement_dedupe_audit_test.dart` — "A2 … is the same payment, not a second one" — **FAILS**.
- **Example:** KCB statement imported first: +5,000 (FT0000000011, 2 Nov),
  −1,000 (FT0000000012, 10 Nov); opening 5,000, closing 9,000. Then the two
  KCB messages for the **same** references are read.
  Expected: 2 rows, Balances 9,000. Actual: **4 rows** (each reference
  twice), net movement +8,000 instead of +4,000, **Balances shows 8,000**
  (statement says 9,000); income and spending each counted twice; the
  extra +5,000 is silently absorbed as a balance difference at the next
  statement checkpoint.
- **Root cause:** reconciliation is one-directional. The statement importer
  matches lines against stored rows, but the SMS path only looks for SMS
  twins. Same receipt + amount + direction on the same account is
  deterministic evidence of the same money regardless of source.
- **Affected:** balances, On hand, Safe to spend, income, spending,
  budgets, reports, unexplained "balance differences".
- **Fix:** in `addNew`, before inserting, look for a stored row on the
  account with the same normalised receipt, amount and direction (any
  source, within a bounded window, e.g. 3 days for date-only rows) and
  merge into it (keep statement balance/fee, add message hash). Without a
  receipt, never auto-merge — create a "possible duplicate" review item.
- **Migration:** detect existing pairs (statement row + SMS row, same
  account/receipt/amount/direction), merge keeping the older id and user
  classifications, write a correction-trail record per merge, compare
  balances before/after and show the user the list.

### A3 — Statement matching is greedy; a matchable message can be left unmatched (Low, latent)

- **Where:** `lib/src/domain/statements/statement_dedupe.dart:92-112` (`pass`
  assigns each line, in order, to its closest free candidate).
- **Test:** `test_audit/statement_dedupe_audit_test.dart` — "A3 greedy matching …" — **FAILS**.
- **Example:** lines at 10:00 and 10:09, messages at 10:06 and 09:51, all
  KES 500 to EXAMPLE SHOP, no shared reference, window 10 min. A full
  pairing exists (L1–C2 9 min, L2–C1 3 min). Actual: L1 takes C1, L2 has
  none ⇒ L2 is added as a new transaction while C2 stays ⇒ duplicate.
- **Root cause:** greedy nearest-first instead of a maximum matching.
- **Affected:** today only packs with times and no shared references
  (none shipped: M-Pesa lines have receipts, KCB is date-only), so latent.
- **Fix:** per pass, build all candidate pairs and take a maximum matching
  (or sort all pairs by distance globally, then refuse to auto-match when a
  line has more than one candidate — mark ambiguous for review).
- **Migration:** none.

### A4 — Two different payments with the same amount in the same minute and no reference are merged (High)

- **Where:** `parser.dart:213` (`'|amount|minute'` key);
  `transactions_repository.dart:229-240` (`_hasDedupeKey` ⇒ `_storedTwinByKey`
  ⇒ `mergeTwin`). `twinMatch` (`message_twins.dart:155`) says "neither
  prints a reference: never merged", but the key path runs first and
  overrides it. Same key path is used by review-inbox confirmations
  (`lib/src/data/mappers/review_mappers.dart:90-92`).
- **Test:** `test_audit/sms_identity_audit_test.dart` — group "A4 …" — **FAILS** (batch and live).
- **Example:** Standard Chartered card messages (no code, time = when the
  phone got them) arriving in one burst after a network outage: KES 850 at
  EXAMPLE CAFE (09:30:05) and KES 850 at EXAMPLE SHOP (09:30:40). Expected 2
  rows. Actual **1 row** (`keys=[|85000|2026-11-08T09:30Z]`), the second
  message stored only as `twinMessageHash`.
- **Root cause:** a key with an empty receipt is treated as an identity.
- **Affected:** spending, budgets, balances (no checkpoint for SC), Safe to spend.
- **Fix:** skip the key path when the receipt is empty; fall through to
  `twinMatch` (which already refuses). Same for `_wasMoved`.
- **Migration:** rows whose `twinMessageHash` came from the key path with an
  empty receipt and a different counterparty or text can be split again
  (the second message hash is kept); because the hash now counts as "read",
  a rescan will not restore it — the replay must explicitly re-ingest such
  hashes from the inbox.

### A5 — Two genuine deposits with identical text minutes apart are one transaction (Medium)

- **Where:** `lib/src/domain/ledger/message_identity.dart:21-29`
  (`isSameMessage`: same text, no code/time ⇒ same message if within 5 min);
  `transactions_repository.dart:214` (`_messageStored`) and
  `sms_ingestor.dart:340` (`settled`).
- **Test:** `test_audit/sms_identity_audit_test.dart` — "A5 …" — **FAILS** (`added=1`).
- **Example:** two KES 25,000 Standard Chartered deposits at 06:00 and
  06:03. Expected 2. Actual 1 — KES 25,000 of income and balance disappears.
- **Root cause:** identity inferred from text + arrival time; the platform
  SMS id (Android `_id` / thread id) that distinguishes two inbox messages
  is not carried in `SmsMessage`.
- **Fix:** carry the platform message id from the SMS source and use
  (sender, id) as the primary identity; fall back to the 5-minute rule only
  for sources that have none (paste, iPhone shortcut), and then raise a
  "possible duplicate / possible second deposit" item instead of dropping.
- **Migration:** cannot be recovered from stored data alone (the second
  message was never stored); needs a rescan with ids.

### A6 — A plain alert is merged into an unrelated payment of the same amount within 15 minutes (High)

- **Where:** `lib/src/domain/ledger/message_twins.dart:155-163`
  (`TwinMatch.alert`: one side has a reference, the other none, same
  amount, ≤15 min, plain side kind `bank` ⇒ merge; counterparty never
  compared); merge in `message_twins_store.dart:121-183`.
- **Test:** `test_audit/sms_identity_audit_test.dart` — group "A6 …" — **FAILS** (both orders).
- **Example:** Co-op: "you have sent Ksh. 450.0 to EXAMPLE CHURCH … MPESA
  Ref. TST0000001" at 10:00 and "Card PAYMENT … of KES 450 EXAMPLE
  SHOP>NAIROBI" at 10:05. Expected 2. Actual 1 (`(45000, EXAMPLE CHURCH,
  twin=true)`); in the other order the card row is overwritten into the
  paybill (kind, counterparty, time replaced).
- **Root cause:** the "bank alert + bank confirmation" pattern (KCB) is
  applied to every pack and every kind, with no counterparty or
  pack-specific evidence.
- **Fix:** restrict alert twinning to the (pack, rule) pairs known to send
  alert+confirmation pairs (as `walletNotices` does for wallet credits),
  require counterparties not to contradict, and otherwise create a
  "possible duplicate" item.
- **Migration:** rows with `twinMessageHash` whose twin was an alert from a
  pack not in the allow-list are candidates to split; list them for review.

### A7 — A payment typed in by hand is counted again when its SMS or statement line arrives (Medium)

- **Where:** `lib/src/features/activity/data/hand_entries.dart:33`
  (`transactions.add`, no dedupe), `lib/src/data/repositories/manual_records.dart:6-35`
  (direct insert); `message_twins_store.dart:19-31` (twins are SMS-only);
  `statement_dedupe.dart:126-133` (pass 3 needs ≤10 min; a past-day manual
  entry is placed at noon — `add_transaction_sheet.dart:154-156`).
- **Test:** `test_audit/reversal_manual_audit_test.dart` — group "A7 …" — **FAILS** (SMS and statement).
- **Example:** manual KES 1,000 to EXAMPLE SHOP at 10:02, then M-Pesa
  TST0000001 KES 1,000 at 10:00 ⇒ 2 rows (manual + sms). Manual entry for
  "yesterday" (noon) + M-Pesa statement line at 10:00 ⇒ 2 rows.
- **Mitigation present:** Not yet sorted flags "Looks like a duplicate"
  only when both rows are uncategorised and the names match
  (`skip_providers.dart:139-152`); a categorised manual entry is not flagged.
- **Fix:** when evidence (SMS/statement) arrives on an account, look for a
  manual row with the same amount/direction on that day; never auto-merge,
  but link it as a "possible duplicate" that must be resolved before the
  manual row counts (or ask at entry time on SMS-fed accounts).
- **Migration:** report existing manual+evidence pairs for review; do not
  auto-delete.

### A8 — One payment can be "taken back" by several reversals; extra reversals are hidden as corrections (Medium)

- **Where:** `transactions_repository.dart:617-651` (`_reversedPairs`: every
  reversal that finds an original is paired; originals are not consumed).
- **Test:** `test_audit/reversal_manual_audit_test.dart` — "A8 …" — **FAILS** (`paired=[1,2,3]`).
- **Example:** payment TST0000010 KES 1,000; reversal SMS TST0000011 and a
  second KES 1,000 reversal row naming TST0000010 (e.g. a duplicate from
  another source, cf. A2). Expected: one pair, the other KES 1,000 inflow
  stays visible (Not yet sorted / income review). Actual: all three are
  `LedgerRole.correction`; the extra KES 1,000 raises the balance and is
  shown nowhere as income or as unexplained.
- **Fix:** one-to-one pairing (consume the original); leftovers stay
  `reversal` and raise a data-health item ("second reversal of TST0000010").
- **Migration:** derived at read time; no stored change; balances unchanged,
  classification of the extra row changes (explain in the change note).

### A9 — A reversed payment's fee drops out of ledger-level money out, but stays in fees and the journal (Low)

- **Where:** `lib/src/domain/ledger/ledger_role.dart:97-103,119-125`
  (`cancelsOut` ⇒ `ledgerOutOf = 0` including `feeMinor`); journal still
  posts the fee (`lib/src/domain/books/books.dart:569-576`).
- **Test:** `test_audit/reversal_manual_audit_test.dart` — "A9 …" — **FAILS** (`out=0 fees=1300`).
- **Example:** paybill KES 1,000 + fee 13, reversed for KES 1,000. Wallet is
  13 lower; Wrapped/Year figures "money out" counts 0 while "charges"
  counts 13 (`year_figures.dart:74-83`).
- **Fix:** `ledgerOutOf` for a cancelling entry should still return
  `feeMinor` (unless the reversal also refunded it, which needs its own
  evidence — see hypothesis H3).
- **Migration:** none (derived).

### A10 — A reversal whose original is not in the ledger makes spending negative (Medium)

- **Where:** `ledger_role.dart:161-162,237` (`reversal` inflow ⇒
  `spendingOf = −amount`); journal `books.dart:551-555` (credits
  Uncategorised spending).
- **Test:** `test_audit/reversal_manual_audit_test.dart` — "A10 …" — **FAILS** (`spending=-100000`).
- **Example:** only the reversal SMS (TST0000011, "reversal of TST0000010",
  KES 1,000) was read; the payment's message was missed. Spending for the
  month = **−1,000**. The truth is net 0 (paid and refunded), and the
  reversal itself is deterministic evidence that payment TST0000010 exists.
- **Root cause:** an unmatched reversal is classified as a refund of
  spending (a guess) rather than as evidence of a missing original.
- **Fix:** an unpaired reversal with a `linkedReceiptNo` should post to a
  suspense / "missing original" account and raise a data-health item
  ("payment TST0000010 not found — add it"); never reduce spending or
  income of categories it never touched. Likewise an unpaired outgoing
  reversal should not reduce income (`incomeOf`, `ledger_role.dart:258`).
- **Migration:** derived; explain changed monthly spending figures.

### A11 — An own transfer's fee is not counted as money out at the ledger level (Low)

- **Where:** `ledger_role.dart:97-103,119-125` (`transferPairId != null` ⇒
  `cancelsOut` ⇒ fee dropped too).
- **Test:** `test_audit/reversal_manual_audit_test.dart` — "A11 …" — **FAILS** (`0` vs `3300`).
- **Example:** M-Pesa → own bank KES 5,000 with a KES 33 charge: Year
  figures money out counts 0; the wallet lost 5,033, the bank gained 5,000.
- **Fix:** as A9 — the fee is never part of the cancelling movement.
- **Migration:** none (derived).

### A12 — A foreign-currency card payment is merged with an unrelated local payment by a 10 % tolerance (Medium)

- **Where:** `message_twins_store.dart:334-388` (`findCardTwin`), tolerance
  `message_twins.dart:224` (`cardRateToleranceBasisPoints = 1000`); also
  used by statement matching (`statement_dedupe.dart:144-188`).
- **Test:** `test_audit/card_twin_audit_test.dart` — "A12 …" — **FAILS**.
- **Example:** Standard Chartered: USD 12.99 at EXAMPLE STREAMING 09:00
  (≈ KES 1,676 at 129), then KES 1,700 at EXAMPLE SHOP 09:10 (no
  reference). Expected 2 rows (≈ KES 3,376 out). Actual 1 row: the USD
  payment now carries a "rate the person got" of 0.007641 (KES 130.87/USD)
  and the KES 1,700 shop payment is gone. Spending understated ≈ KES 1,676
  and an invented FX rate is stored.
- **Root cause:** the KCB "card message + account debit" pattern is applied
  to any pack and any merchant on amount closeness alone.
- **Fix:** allow-list packs that send a separate account debit for card
  payments abroad; require the debit's wording (e.g. "Card Purchase") or a
  merchant match; otherwise ask.
- **Migration:** rows with `fxRateMicros` set by `mergeCardTwin` whose
  merged message had a different named merchant → review list; split
  restores the hidden message from `twinMessageHash`.

### A13 — A transaction the person deleted comes back on a rescan or "Read messages again" (Medium)

- **Where:** `lib/src/data/repositories/transaction_edits.dart:426,445-453`
  (row deleted; snapshot kept in `deleted_transactions`), but
  `lib/src/data/repositories/message_reads_repository.dart:40-47` (`stored`
  looks only at `transactions.message_hash`) and
  `transactions_repository.dart:214` (`_messageStored`) never consult
  `deleted_transactions` or set-aside.
- **Test:** `test_audit/deleted_rescan_audit_test.dart` — **FAILS** (plain scan re-adds 1; Read messages again also re-adds when run first).
- **Example:** delete M-Pesa TST0000001 (e.g. a duplicate from A2/A7), then
  rescan from the start ⇒ it is back. The user's correction is silently
  undone.
- **Fix:** treat a deleted message hash as settled (tombstone) unless the
  user restores it; same for statement lines (tombstone by statement line
  hash).
- **Migration:** existing `deleted_transactions.snapshot` already holds the
  `messageHash` — backfill tombstones from it.

### A14 — Reversal pairing compares receipt codes exactly (no case/space normalisation) (Low)

- **Where:** `transactions_repository.dart:640-647`
  (`p.receiptNo == r.linkedReceiptNo`); `findByReceipt` (`:421-427`) also
  exact. Codes typed in review are stored as typed
  (`review_mappers.dart:87`). Elsewhere codes are trimmed+upper-cased
  (`statement_dedupe.dart:213-216`, `message_twins.dart:204-207`,
  `statement_importer.dart` `_accountOf`), while `dedupeKeyFor` upper-cases
  but does not trim.
- **Test:** `test_audit/reversal_manual_audit_test.dart` — "A14 …" — **FAILS** (`[false,false]`).
- **Example:** payment stored with receipt `"tst0000010 "`, reversal names
  `TST0000010` ⇒ not paired ⇒ payment stays spending and the reversal is a
  negative Uncategorised spending (category budgets wrong).
- **Fix:** normalise receipts once on write (trim, upper-case) in a single
  helper used by every comparison and by `dedupeKeyFor` callers.
- **Migration:** one-off normalisation of `receipt_no`, `linked_receipt_no`
  (keep the original in an audit column); recompute dedupe keys only for
  rows whose receipt changed.

---

## Hypotheses (not confirmed)

| ID | Hypothesis | Evidence so far | What would confirm it |
|---|---|---|---|
| H1 | **Card payments posted on a later statement date never match their SMS** (date-only pass needs the same day). A KCB card payment at 23:50 posted on the statement the next day, or a card settlement 1–3 days later, is added as a new line ⇒ duplicate. | `statement_dedupe.dart:134-141` requires `_dayOf(a)==_dayOf(b)`; receipt pass saves it only when both print the same reference. | A real KCB statement + SMS pair for a card payment showing whether the SMS carries the FT reference and whether TXN date = SMS date. |
| H2 | **`_fillMissingFees` guesses**: an unmatched outflow equal to the fee on the same day is assumed to be the fee's own SMS, so the fee is not added (`statement_importer.dart:479-507`). If that outflow is an unrelated payment the fee is lost. | Code path is guess-based; needs a second inconsistency (an SMS outflow not on the statement) to trigger. | A test with a matched SMS without fee, a statement line with fee 30, and an unrelated unmatched KES 30 SMS outflow that day; check fees total. |
| H3 | **Whether M-Pesa refunds the transaction cost on reversal** — if it does, the paired reversal keeps a fee that was refunded (journal Fees overstated); if the credited amount is amount+fee, pairing (exact amount) fails and A10-type negative spending appears. | `_reversedPairs` requires equal amounts (`:640-646`). | Real (anonymised) reversal message for a payment with a non-zero cost. |
| H4 | **Twin windows vs delayed SMS**: a KCB alert/confirmation pair more than 15 min apart (`twinWindow`) or a same-reference pair more than 1 day apart (`sameReceiptWindow`) is stored twice. | `message_twins.dart:9,13,146,153`. | Test with the same pair 20 min apart (alert path) and 26 h apart (receipt path). |
| H5 | **M-Pesa statement after SMS with a different minute**: the matcher's receipt pass handles it, but if the SMS arrives *after* the statement (A2 path) and the statement minute differs from the message minute, the key path does not catch it either. A2 is proven for KCB; M-Pesa is only safe when minutes coincide. | `transactions_repository.dart:229`, `findTwin` SMS-only. | A2-style test with an M-Pesa statement line at 10:00:59 and SMS "10:01 AM". |
| H6 | **Statement imported into the wrong M-Pesa line** when it prints no number and no receipt overlaps (`_accountOf` returns null ⇒ `accountForInstitution` takes the first). | `statement_importer.dart` `_accountOf` comment "the first is taken, as before". | Two M-Pesa lines, statement without number for line 2, no SMS on line 2 in the period. |
| H7 | **Wallet-credit twinning on a shared first name** merges an M-Pesa receipt from a different sender with a KCB notice (`walletCreditNamesAgree` accepts any shared word). | `message_twins.dart:183-197`. | Test: KCB notice from JANE DOE and M-Pesa "received from JANE EXAMPLE" of the same amount within 15 min. |
| H8 | **`openEarlier` on import rewrites the account's opening balance** from the statement's opening when the period starts earlier (`statement_importer.dart:406`) — a silent retroactive opening change (overlaps area B). | Code path. | Test opening before/after import with SMS history predating the statement. |

## Prior audit findings — status

| Finding | Source | Status | Evidence |
|---|---|---|---|
| AR-06 — dedup spread over four mechanisms, no uniqueness constraint on `transactions`, correctness depends on every writer calling `addNew` | 01 §AR-06 | **Still present** | Only non-unique indexes on `receipt_no`, `message_hash` (`tables.dart:587,601`). Writers bypassing `addNew`: `hand_entries.dart:33`, `manual_records.dart:6-35`, `review_providers.dart:279` (`confirmOwnTransfer`), `balance_actions.dart:163,192,204`. A2, A4, A6, A7 show the mechanisms disagreeing. |
| 07 target: "test that every writer path goes through `addNew`" | 07 Dedup row | **Not done** | No such test; see writers above. |
| LG-04 — no DB uniqueness for one live journal entry per source | 03 §LG-04 | **Partly fixed** | v82/v85 trigger `journal_live_duplicate_guard` (`journal_guard.dart:14-31,102`; doc 13 runs 45, 50). It guards the journal per source id only: two transaction rows for the same money (A2, A7) are two sources and pass the guard. |
| Refunds/reversals net against spending | 02 (line 118), 08 "Expenses = spending (net of refunds)" | **Still as described, with defects** | Paired reversal ⇒ both `correction` (OK); unpaired ⇒ negative Uncategorised spending (A10), not one-to-one (A8), exact-string pairing (A14), fee dropped at ledger level (A9). |
| LG-02, LG-03, LG-07, LG-08 | 03 | Out of area A (journal) | Not re-verified here. |
| N01–N04 | 14 | Out of area A | — |
| Doc 13 run 41 (plan mark-paid matched by reference, counted once) | 13 | Not re-verified (plan area) | — |
| Doc 13: KCB statement import tests (`statement_balances_test.dart`) | 13 run 49 | **Holds for the cases tested** (lines with references; SMS before statement). Untested orders/cases fail: A1, A2. | — |

## Proposed enhancements (not defects)

1. **One identity service.** Replace the four mechanisms with one
   `EvidenceMatcher` returning `same / possibleSame(reason) / different`
   for any (incoming, stored) pair regardless of source; `addNew` and the
   statement importer both use it. Only `same` (shared normalised receipt
   + amount + direction + account, or same platform SMS id) merges
   automatically; `possibleSame` creates a review item and the row counts
   as "inferred, awaiting confirmation".
2. **Evidence table.** Keep every piece of evidence (SMS hash + platform id,
   statement file hash + line index + raw-line hash, manual entry) in an
   `evidence` table linked to one transaction; merges add evidence rows
   instead of overwriting fields, so every merge is explainable and
   reversible (split = move an evidence row back out).
3. **Tombstones** for deleted transactions and dismissed lines (A13).
4. **Receipt normalisation at write time** (A14) and a stored
   `receipt_norm` column with an index, used by all comparisons.
5. **Statement import report**: list lines added, matched (with the
   matched row and the rule used: receipt / key / window / day), and lines
   whose match was ambiguous, instead of only counts.
6. **Unpaired reversal ⇒ "missing original" item** that offers to add the
   original from the reversal's evidence (amount, code, date) — evidence,
   not a guess.
7. **Platform SMS id** carried from Android (`_id`) through `SmsMessage`
   (needs a ujumbe/`SmsMessage` change or a side map in the app).

## Test ideas

Regression (from this audit, already written in `test_audit/`): A1–A14 plus
the passing regressions (rescan idempotence, overlapping KCB imports, lead
scenario with references).

Further end-to-end tests:
- Statement-then-SMS and SMS-then-statement for every shipped statement
  pack (M-Pesa, KCB), with equal minutes and different minutes (H5).
- Manual-then-SMS, SMS-then-manual, manual-then-statement (A7).
- Burst delivery: N messages delivered in one minute after an outage, for
  every pack without references (A4, A5).
- Equal-amount unrelated transactions on one day with and without
  references, across SMS + statement.
- Reversal: full, partial, with fee, reversal arriving before the payment,
  reversal on a statement only, duplicate reversal (A8–A10).
- Delete then rescan / read again / re-import a statement (A13).
- Reader update recheck (`MessageRecheck`) after each of the above: no
  count change.

Property-based (generate random sequences, compare with an independent
oracle that never reads app code):
- **Order independence:** for a random set of true transactions T, emit
  random subsets of evidence (SMS with/without reference, statement lines,
  manual entries), shuffle delivery order, duplicate some deliveries; after
  ingestion the multiset of stored (account, amount, direction, day) must
  equal T's, and Σ balances must equal opening + Σ T. Ingesting the same
  evidence twice must change nothing.
- **No silent merge:** two true transactions that differ in counterparty or
  receipt must never end as one row; if the oracle cannot tell them apart
  (identical evidence), the app must produce two rows or a review item,
  never one row.
- **Statement matching optimality:** for random lines/candidates,
  `matchStatementLines` must find a maximum one-to-one matching under its
  own rules (compare with brute force on small inputs) (A3).
- **Reversal pairing is a matching:** every original is paired with at most
  one reversal; Σ spending over a period with only paired reversals equals
  Σ spending without the pairs; unpaired reversals never change category
  totals.
- **Ledger-level identity:** Σ `ledgerOutOf` − Σ `ledgerInOf` over all
  entries equals the decrease in Σ account balances minus own-transfer
  movements, i.e. fees on cancelling entries are included (A9, A11).
