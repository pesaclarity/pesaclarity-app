# 23. Phase 1: financial correctness and transaction control

Builds on 0.9.0 (PR #657) and doc 22. Every finding below was checked against `dev` at `79cd999` on 28 Dec 2026. "Present" means the defect is in the code today. Branch: `fix/phase-1-financial-correctness`.

## 1. Where things stand

### Liabilities and net worth

| ID | Status | Evidence | What happens |
|---|---|---|---|
| NW-1 | Present | `domain/goals/net_worth.dart:158-166` | Net worth counts `max(Debts, outside borrowing)` per currency, never the sum. With 50,000 in Debts and an unrelated 30,000 borrowed, it shows 50,000 owed. `Debts` has no account column. The only transaction-to-debt link is `transactions.debt_id`. |
| NW-2 | Present | `net_worth.dart:93-101` | Fuliza typed into Debts is treated as a duplicate up to the total Fuliza owed on all lines, matched by amount. |
| NW-3 | Present | `debt_sheet.dart:25` | An overdraft is counted twice: once as the negative bank balance, once as the Debts "Overdraft". |
| NW-4 | Present | Ask `engine.dart:1194`; Debts `debts_overview_provider.dart:126`; net worth `NetWorth.at`; Health `health_inputs.dart:131` | There are four paths. Ask and Debts count the register only. Debts adds debts in different currencies as if they were one. Health has no outstanding-debt figure. |
| FZ-2 | Present | `domain/ledger/fuliza_debt.dart:336-338`; `balances.dart:322-328` | A typed balance above 0 sets Fuliza owed to 0. A shortfall is read as a repayment with no message. |
| FZ-3 | Present | `debts_overview_provider.dart:166-191` | The loop overwrites one variable, so only the last line with Fuliza owed shows. |
| FZ-1 (new) | Present | `fuliza_still_owed.dart:35,55-79` | The "Still owed?" answer is one global setting, and only the first line is ever asked about. |

### Exact amounts

| ID | Status | Evidence | What happens |
|---|---|---|---|
| FX-1 | Present | `message_twins_store.dart:504`; `exchange_rates.dart:276-281` | The rate is kept as KES→USD micros (7692) and inverted as a double. USD 1,000 that cost KES 130,000 moves the account by 130,005.20. `test_audit/c7_rate_micros_drift_test.dart` (C7a, C7b) reproduces it and is not in CI. |
| FX-2 | Present | `CurrencyConverter` (`exchange_rates.dart:143-330`) | All conversion is double. Exact `DatedRates` and `OwnRates` are built from doubles and read back as doubles (`rate_store.dart:71,167`). |
| FX-3 | Present | `postings.rate_micros`; `books_journal.dart:78-81` | Consulting's functional amount is not stored. It is rebuilt from micros. |
| FX-4 | Present | `journal_repository.dart:1012-1027` | Each line is converted alone and the leftover goes to the largest line. |
| FX-5 | Present | `tax_providers.dart:174-186` | The books are already in base at the day's rate, so the statutory rate is bypassed. |
| FX-6, FX-7 | Present | `invoice_payments.dart:26-33`; `fx_choice.dart:203` | The older invoice reference rate comes from doubles. A rate typed as an inverse is re-rounded to 6 decimals. |
| Missing rates | Mostly shown | `ledger_queries.dart:253`; `balance_text.dart:87` | Missing rates are mostly flagged as incomplete. Two exceptions: an exchange entry with no rate posts a cost of 0 (`journal.dart:252`), and card-twin matching skips the pair silently (`message_twins_store.dart:446`). |

### Safe to spend

| ID | Status | Evidence | What happens |
|---|---|---|---|
| SB-11 | Present | `balances_providers.dart:456-460, 487-504` | A failed read of untracked lines becomes "none", and a failed read of another space's money becomes 0. On hand and Safe to spend then show a figure anyway. |
| SB-12 | Present | `plan_payments_repository.dart:359-373` | A waiting mark stops the bill being reserved, even when no money has moved. |
| SB-7 | Present | `cash_flow_forecast.dart:362-364` | Undated lines are put on the month's last day and dropped. Arrears from earlier months are not read. |
| SB-8 | Present | `income_providers.dart:368-400` | Debt instalments are not reserved unless a bill names the debt. |
| SB-10 | Present | `until_next_money.dart:130-132` | A pinned daily amount is not capped at what is affordable. |
| Other | Present | `until_next_money.dart:99`; `balances_providers.dart:225` | A negative On hand is clamped to 0. An opening in another currency adds 0 where it should be flagged. |

### Bill payments

| ID | Status | Evidence | What happens |
|---|---|---|---|
| SB-6b | Present | `month_plan.dart:485-516` | Payments fill a category's bills in due-date order. Water 1,000 (due the 5th) and Electricity 3,000 (due the 20th): a 3,000 KPLC payment pays Water and leaves Electricity 1,000 short. |
| SB-6c | Present | `plan_payments_repository.dart:553-578` | "Mark paid" adds to the first part's category pool, so marking Electricity paid can pay Water. "Same payment?" Yes confirms a category, not a bill. |
| SB-9 | Present | `month_plan.dart:369` | A payment counts only in its calendar month, so Rent paid on 29 Nov leaves December's Rent owed. |
| SB-16 | Present | `plan_item_sheet.dart:155` | A one-off ticked paid adds nothing anywhere. |
| Infrastructure | Unused | `money_allocations` | Target `plan_payment` is allowed but never written. `tax_payment_allocations` already does partial transaction-to-obligation allocation. |

### Editing and deletion

| Gap | Evidence |
|---|---|
| Only rows recorded by hand can be edited or deleted. Message rows can only be hidden, which keeps their balance and journal impact. | `row_origin.dart:118-140`; `transaction_actions.dart:191-273` |
| The type (`kind`) cannot be edited, and is cleared when the direction changes. | `transaction_changes.dart`; `transaction_edits.dart:270` |
| Edits have no history and no Undo. | `transaction_edits.dart:223-302` |
| Delete is a hard delete with a JSON snapshot. The snapshot does not keep splits (`transaction_parts`), tax allocations or money allocations, so a restore loses them. | `transaction_edits.dart:25-114, 355-461`; FK cascades at `tables.dart:2419, 3174, 224` |
| Invoice payments, client receipts, client credits and reimbursable expenses keep pointing at a deleted row (no foreign key). | `tables.dart:2060, 2891, 2993, 2727` |
| No actor or source is recorded. There is no bulk restore, conflicts on restore are not reported, the purge only runs when the screen is read, and tombstones never expire. | `transaction_edits.dart:117, 488-639`; DS-5 |
| Before delete, the app warns only about loans: nothing about transfers, invoices, tax or splits. Edit and delete do not check closed periods; they rely on the journal posting forward. | `transaction_actions.dart:25-49` |
| `clearSpaceRange` bulk-deletes with no snapshot. | `space_queries.dart:103` |

### SMS review

| Gap | Evidence |
|---|---|
| "It's not money" learns a shape only when the text has no money in it (`noticeFormat` returns null otherwise). So "Your M-Pesa balance is KES 5,000" is cleared one at a time. | `notice_format.dart:31-38`; `review_inbox_repository.dart:144-178` |
| Learned shapes are a JSON setting (`review_notice_formats`). They have no screen, scope, count or undo after the 6-second snackbar. | `review_inbox_repository.dart:231` |
| The parser knows two notices only (Co-op card enquiry, KCB declined card). M-Pesa balance enquiries, failures, OTPs, offers and reminders all go to review. | ujumbe `notices:`; `sms_ingestor.dart:413-509` |
| A balance enquiry's balance is never kept: a `message` observation needs a transaction. | `balance_observations` CHECK, `tables.dart:3407-3440` |
| A posted message row cannot be marked "not a transaction", only hidden. | `transaction_actions.dart:216-274` |

## 2. Schema changes

Decision D-4 already approved FX-1, FX-3, NW-1 (with a transactional rebuild of `reconciliation_items`), NW-2/3, SB-9, DS-5, SS-3 and SS-4. S1 and S2 fall under it. S3 to S6 were approved by the owner on 28 Dec 2026 (D-10). Every step is transactional, idempotent and non-destructive, with a migration test that checks rows are identical, that a re-run changes nothing, and that a failure is rolled back.

| # | Change | Kind | For |
|---|---|---|---|
| S1 | `transactions.fx_rate_num` and `fx_rate_den` (v105, built): written exactly from the two amounts where both are known (card twin, statement line) or from the rate as typed. Read only while `fx_rate_micros` still agrees, so a writer that changes the micros alone never meets a stale ratio. Not backfilled: rows kept before 105 read at their millionths as before, since the amounts behind a merged card twin are no longer stored. `postings.functional_minor` (FX-3) still to come. The micros columns stay, written for one release. | Additive (approved) | FX-1, FX-3 |
| S2 | `debts.account_id`, linking an overdraft or a Fuliza line to its account. `reconciliation_items` gains a `borrowing` subject (a transaction) for "Is this one of your debts?". | Additive, plus a rebuild (approved) | NW-1 to NW-3 |
| S3 | **Bill allocations.** One `plan_payments` row per bill and period (already unique per bill and due date). A transaction is allocated to it through `money_allocations` (target `plan_payment`, already allowed), in part or in full. Many payments can go to one bill and one payment to many bills. The trigger "one plan payment per matched transaction" is relaxed for allocations. | Trigger change | SB-6b, SB-6c, SB-9, SB-16 |
| S4 | **Deletion lifecycle.** `deleted_transactions` gains `deleted_by`, `source` and `restored_at`, and its snapshot keeps splits, tax allocations and money allocations. A new `transaction_versions` table keeps each edit's earlier values (for edit Undo and history). A purge keeps a minimal tombstone: hash, account and day, with no text or name. | Additive and a new table | §1 Editing and deletion, DS-5 |
| S5 | **Message rules.** A new `message_rules` table: scope (institution, and optionally sender or account), kind (balance enquiry, promotion, loan offer, failure, OTP, reminder, other), a pattern with variable fields (amounts, dates, codes, names), what to do (set aside, or keep the balance as evidence), enabled, created and disabled times, and a match count. `review_items` gains `rule_id`. The `review_notice_formats` setting is copied in and left in place. | New table, additive | §1 SMS review |
| S6 | **Balance enquiries as evidence.** `balance_observations` allows kind `enquiry` with a message hash and no transaction. This is a CHECK change, so the table is rebuilt the way v104 rebuilt `reconciliation_items`. | Rebuild | Keeping a balance without a transaction; turning a posted message into information |

## 3. Screens that need mockups first

Presented in chat as one artifact ("Phase 1 screens") and approved by the owner on 28 Dec 2026 (D-14):

1. "Not a transaction" sheet: Ignore this message, or Ignore all similar (showing how many waiting messages it affects).
2. Message rules screen: list, turn off, edit scope, undo.
3. Delete impact sheet for a linked transaction (transfer, loan, invoice, tax). A plain delete keeps today's simple confirmation.
4. Recently deleted: days left, bulk restore, conflicts flagged, delete now.
5. Correcting an imported row: change type or category, or mark it not a transaction.
6. Bill allocation: which bill or bills a payment covers, and how much each.
7. One "What you owe" across Debts, net worth, Health and Ask, with "Is this one of your debts?".
8. Fuliza per line: one card per M-Pesa line, charges marked confirmed or estimated.

Plain markers ("incomplete", "no rate", "estimated") follow the existing Ledger style and need no mockup.

## 4. Order of work

Each batch ends green: analyze, tests, `tool/check --fast`, accessibility.

1. **A. Exact amounts** (S1, approved): FX-1 to FX-7, missing rates flagged rather than 0. C7a and C7b move into `test/`.
2. **B. Reads that fail** (no schema): SB-11 and the other substitutions with 0 show "incomplete", never a figure. SB-10, SB-7, SB-8, and SB-12 without the allocation part.
3. **C. Liabilities and Fuliza per line** (S2, approved; screens 7 and 8): NW-1 to NW-4 from one source, FZ-2, FZ-3, and FZ-1's answer kept per line.
4. **D. Bill allocation** (S3; screen 6).
5. **E. Editing and deletion** (S4; screens 3 to 5): impact assessment, delete with a full snapshot, bulk restore, conflicts, edit history and Undo, correcting and reclassifying imported rows, linked records (transfer both sides; loan repayment restores the debt; invoice, receipt and credit refused or explained), and closed periods posted forward with a reason. Messages behind a deleted row are never imported again.
6. **F. Message rules** (S5, S6; screens 1 and 2): rules with variable fields, applied at once to waiting, past and future messages, with a count shown before a bulk decision. Balance enquiries are kept as evidence. Rules are scoped, reviewable and undoable. Everything stays on the phone.
7. **G. CI**: the valid `test_audit` repros and property tests move into mandatory CI (T-1, D-9).

## 5. Required scenarios and where they are tested

| Scenario | Batch | Expected |
|---|---|---|
| KES 10,000, record 2,000 by hand, delete it | E | 10,000 |
| Edit that 2,000 to 3,000 | E | 7,000 |
| Delete a linked transfer | E | Both accounts corrected |
| Delete a loan repayment | E | What is owed goes back up |
| Debts of 50,000 and 30,000, unrelated | C | 80,000 owed |
| USD 1,000 bought for KES 130,000 | A | Exactly 130,000 deducted |
| Two M-Pesa lines with Fuliza | C | Each line's Fuliza reconciles on its own |
| Two bills in one category | D | Only the allocated bill is paid |
| Ignore a KES 5,000 balance enquiry | F | Enquiries with other amounts match the rule |
| Undo a message rule | F | Its messages are back for review |
| Mark a posted message row as information | E, F | Its money impact is removed; its balance is kept as evidence |
| A critical read fails | B | No money total is shown |

## 6. Decisions (owner, 28 Dec 2026)

| # | Question | Decision |
|---|---|---|
| D-10 | Approve schema changes S3 to S6 | Approved. Each is additive or a transactional rebuild, tested from every version. |
| D-11 | Message rows (SMS, statements): allow "Not a transaction" and correcting the type, not only hiding | Allowed. The message stays as evidence, its tombstone stops reimport, and its balance is kept (S6). |
| D-12 | What a purge after 30 days keeps | Hash, account and day only, enough to stop reimport. No text, name or amount. |
| D-13 | A transaction linked to an invoice payment, client receipt or credit | Delete is refused, saying which record to change first. Nothing cascades. |
| D-14 | The eight screens in §3 | Approved as shown. Ignoring all similar messages makes a rule at once, after showing the count; a balance enquiry can be kept as a check. |

## 7. Progress

| Batch | Finding | State | Tests |
|---|---|---|---|
| A | FX-1 | Built (v105): exact ratios from the two amounts; the rounding cent is gone | `test/money_audit/fx_exact_rate_test.dart`, `test/data/fx_rate_exact_schema_test.dart` |
| A | FX-2 | Built: the converter reads each kept rate as its exact ratio and converts with integers, own, dated, latest and the onward step | `test/core/money/exact_converter_test.dart` |
| A | FX-3 | Built (v106): a consulting line keeps its functional value exactly (`postings.functional_minor`); older postings read their rate as before and are not reposted | `test/data/functional_minor_schema_test.dart`, `test/money_audit/consulting_books_journal_test.dart` |
| A | FX-4 | Built: one rate's lines round together by largest remainder, not leftover to the largest line | `test/domain/money/convert_lines_test.dart` |
| A | FX-5 | Built: income with a statutory rate counts at it, from its own currency; other lines as the books hold them | `test/features/tax/tax_test.dart` |
| A | FX-6 | Rate built: the reference rate is the exact ratio of the two kept rates. The duplicate rate column is not touched | `test/features/invoices/reference_rate_exact_test.dart` |
| A | FX-7 | Built (v107, approved 28 Dec 2026): a rate typed the other way round is kept as typed (`fx_snapshots.inverse_rate_micros`) and amounts divide by it, only while it names the stored rate. Snapshots from before 107 convert at their millionths; nothing is parsed back from the text | `test/money_audit/consulting_books_journal_test.dart`, `test/data/fx_snapshot_inverse_schema_test.dart` |
| A | An exchange with no rate | No change: nothing is invented. With no rate the whole amount stays in Currency exchange and no cost line posts; the cost people see reads not known (`exchangeCostOf` is null) | |
| A | A card twin with no rate | Not started: with no rate and no shared reference the two messages stay apart. A "Same payment?" question needs a mockup first | |
| B | SB-11 | Built: an unreadable part of On hand leaves it not known and says which part | `test/domain/ledger/on_hand_not_read_test.dart`, `test/features/home/safe_to_spend_shown_test.dart` |
| B | SB-10 | Built: a chosen daily amount is held to what the money allows | `test/domain/budget/until_next_money_test.dart` |
| B | SB-12 | Built: a mark waiting on a tracked account keeps its bill set aside until the transaction is found | `test/features/home/marked_paid_bills_test.dart` |
| B | SB-8 | Built: debt instalments no bill repays are set aside; a missing amount is listed as not known. Fuliza and overdrafts are left out, already off On hand | `test/domain/debts/instalments_due_test.dart`, `test/features/income/safe_to_spend_debt_instalments_test.dart` |
| B | SB-7 | Built: undated one-offs and arrears are set aside from today. An unclosed month's unpaid bills are not carried; that stays with month close | `test/features/income/safe_to_spend_undated_test.dart` |
| B | Other | Balances names accounts with no rate it leaves out. The negative On hand clamp only feeds the buffer and day counts (`belowZero` keeps the real value): no change | `test/features/balances/no_rate_total_test.dart` |
| C | S2 | Built (v108): `debts.account_id` (unused until NW-2/3) and a `borrowing` subject for reconciliation items, by a transactional rebuild | `test/data/borrowing_items_schema_test.dart` |
| C | NW-1 | Built: debts in Debts and borrowed money no debt holds are added up, never the larger of the two (50,000 + 30,000 = 80,000). Each unlinked borrowing is asked about on Debts, "Is this one of your debts?" (mockup 7): link it to a debt (counted once), add a new debt, or "Not borrowed" (kept as a dismissed item, with Undo). Nothing is matched by amount, and the transaction is not changed | `test/domain/goals/net_worth_borrowed_audit_test.dart`, `test/data/borrowing_items_test.dart`, `test/widget/borrowing_question_test.dart`, `test/money_audit/golden_scenario_test.dart` |
| C | NW-4 | Built: one "What you owe" (debts, Fuliza per line, unlinked borrowing) for Debts, Goals and Ask, as lines that add up to it; a debt in a currency with no rate is left out and named, never added as shillings. Health has no figure for it and is not changed | `test/money_audit/one_owed_figure_test.dart`, `test/data/cross_feature_agreement_test.dart` |
| C | NW-2, NW-3 | Built: a Fuliza or overdraft debt counts once, through the account it is linked to (`debts.account_id`); amount matching is gone. A ledger job links it when exactly one account can be it (owner, 29 Dec 2026); with several, Debts asks "Which account is this on?"; with none, or "Another account", it is a debt of its own | `test/money_audit/debt_account_links_test.dart`, `test/widget/debt_account_card_test.dart`, `test/domain/goals/fuliza_debt_once_audit_test.dart` |
| C | Ask | Fixed: "How much do I owe?" listens to Debts while it reads it (it hung with no screen open) | `test/screenshots/ask_screens_test.dart` |
| C | FZ-2 | Fixed: a balance typed above zero never clears Fuliza; it asks "Still owed?" instead. M-Pesa's own balance on money in, lower by what it kept, still repays (owner, 29 Dec 2026) | `test/domain/ledger/fuliza_typed_balance_test.dart`, `test/features/balances/fuliza_still_owed_per_line_test.dart` |
| C | FZ-1 | Fixed: "Still owed?" is asked and answered for each M-Pesa line | `test/features/balances/fuliza_still_owed_per_line_test.dart` |
| C | FZ-3 | Built: a Debts card per line owing (screen 8): drawn and charges confirmed from M-Pesa's figures; daily charges since the last message estimated, never owed | `test/domain/ledger/fuliza_line_charges_test.dart`, `test/widget/fuliza_per_line_test.dart` |
| D | S3 | Built (v109) as a new table, `bill_allocations` (owner, 29 Dec 2026, in place of `money_allocations`): payment, bill (a repeating bill and due date, or a one-off), amount, undone. `plan_payments` and its triggers are not changed | `test/data/bill_allocations_schema_test.dart`, `test/data/bill_allocations_repository_test.dart` |
| D | SB-6b | Fixed: a bill is paid by what is placed on it. With more than one bill owing in a category and too little to pay them all, nothing is paid by due date; Plan shows "3,000 to place" and "Which bills?" (screen 6) places it. Enough for every bill still pays them all; a category with one bill pays it as before (owner, 29 Dec 2026). Three tests that encoded the due-date fill are changed and marked | `test/domain/plan/bill_allocation_test.dart`, `test/features/plan/which_bills_test.dart`, `test/domain/plan/upcoming_bills_test.dart`, `test/domain/plan/bills_calendar_test.dart`, `test/domain/plan/month_plan_test.dart` |
| D | SB-6c | Fixed: "Mark paid" pays its own bill, and "Same payment?" Yes places the matched transaction on that bill, never on another in the category | `test/domain/plan/bill_allocation_test.dart`, `test/data/bill_allocations_repository_test.dart` |
| D | SB-9 | Fixed: a payment placed on next month's bill pays it (Rent paid 29 Nov placed on December). November keeps the spending | `test/domain/plan/bill_allocation_test.dart` |
| D | Health | Built: bills paid on time read a placed payment's own date | `test/domain/health/health_inputs_test.dart` |
| D | SB-16 | Not started: a one-off ticked paid still adds nothing | |
| E | S4 | Built (v110): `deleted_transactions` keeps who, from where and when restored; `transaction_versions` keeps each edit's earlier row; a tombstone after 30 days keeps only a hash of the code, the account and the day (D-12) | `test/data/deletion_lifecycle_schema_test.dart`, `test/data/deletion_lifecycle_test.dart` |
| E | Snapshot | Fixed: a delete keeps its parts, tax and bill placements, leakage answers and allocations, and a restore puts them back. Restore sets `restored_at` rather than dropping the record. Two tests that expected the record dropped are changed and marked | `test/data/deletion_lifecycle_test.dart`, `test/data/gap_fix_undo_test.dart`, `test/data/balance_fix_undo_test.dart` |
| E | Purge | Fixed: deletions older than 30 days go by a ledger job, not only when Recently deleted is read. The test covers what the job runs (`forgetOld`), not the job's registration | `test/data/deletion_lifecycle_test.dart` |
| E | Linked delete | Fixed (screen 3): a linked delete says first what changes on each side. An own move deletes both sides and Undo brings both back; a loan repayment shows what is owed before and after. A row held by an invoice payment, client receipt or client credit is refused, naming the record to change (D-13). Scenarios: 10,000 → 10,000; edit to 3,000 → 7,000; transfer both sides; repayment owed 46,000 → 50,000 | `test/data/linked_delete_test.dart`, `test/widget/edit_hand_rows_test.dart` |
| E | Edit history | Built: each edit keeps the row before it; "Undo last edit" puts it back, an own move's other side included. The type can be chosen | `test/data/edit_history_test.dart`, `test/widget/edit_hand_rows_test.dart` |
| E | Correct (D-11) | Built (screen 5): a message or statement row can be money out, money in, or an own move, with its category. Its amount, date, account and code stay; the row as read is shown and kept, and Undo takes the correction back | `test/data/row_correction_test.dart`, `test/widget/edit_hand_rows_test.dart` |
| E | Not a transaction | Moved to F (built there, below): it needs S6 so the row's balance stays as evidence when its money impact goes | |
| E | Recently deleted | Built (screen 4): days left, several restored at once with Undo, an own move as one row, conflicts flagged (account gone, other side paired again, a copy read in since, which is kept so nothing counts twice) | `test/widget/recently_deleted_transactions_test.dart` |
| E | Closed months | Checked: Edit, Undo, Delete and Restore in a closed month post forward; the month stays as closed and each correction names it | `test/data/closed_period_edits_test.dart` |
| E | clearSpaceRange | Fixed (owner, 29 Dec 2026): clearing a date range sends its transactions to Recently deleted for 30 days, each with its full snapshot; what Recently deleted already held stays. Both sides of an own move cleared come back paired. Sales, quick records and savings in the range still go for good, and the confirm says so. One test that expected the old behaviour is changed and marked | `test/data/clear_range_recoverable_test.dart`, `test/features/spaces/manage_spaces_test.dart` |
| E | Reimbursable | Not changed: a reimbursable expense keeps pointing at a deleted row (outside D-13) | |
| F | S5, S6 | Built (v111): `message_rules`, `review_items.rule_id`, and `balance_observations` rebuilt to allow `enquiry` with a message hash and no transaction. Each remembered notice format is copied in as a rule (the setting is left in place), and messages already set aside by one get its rule, so nothing set aside comes back on upgrade | `test/data/message_rules_schema_test.dart` |
| F | Patterns | Built: a rule keeps the message's words, with amounts, dates, times and codes as fields that take any value. Names are not fields: a message that names a person or shop is matched word for word | `test/domain/message_pattern_test.dart` |
| F | Not money (screen 1) | Built: "Ignore this message" clears one; "Ignore all like this" shows the count, then makes a rule at once (D-14) for those waiting and later ones; Undo puts back the messages, the rule and any balances kept. Never offered for a message that says money moved. Two tests that expected the old behaviour (one clear set aside its format at once) are changed and marked. Scenario: a KES 5,000 enquiry rule fits enquiries with other amounts | `test/widget/notices_like_it_test.dart`, `test/features/review/reader_flow_test.dart` |
| F | Keep the balance | Built: a balance enquiry's balance is kept as evidence on the institution's one account. Not offered with two M-Pesa lines, as an enquiry does not say which. The balance check does not compare against these yet, so the sheet says "Keep the balance", not "as a check" | `test/widget/notices_like_it_test.dart` |
| F | Message rules (screen 2) | Built: Profile › Sorting › Message rules lists each rule with what it does and how many it matched; Turn off (later ones wait, those set aside stay) and Undo this rule (its messages back in Messages to check). Scenario: undo a message rule. A rule applies to all of an institution's messages: narrowing to one line needs the line kept on each waiting message, which S5 does not store | `test/widget/message_rules_screen_test.dart`, `test/widget/notices_like_it_test.dart` |
| F | Not a transaction (D-11) | Built (screen 5): a message or statement row marked not a transaction waits in Recently deleted; its tombstone stops a rescan; its message's balance stays as an `enquiry` observation and outlives the purge; restoring removes it. Refused when an invoice payment or client receipt or credit holds the row (D-13). Scenario: mark a posted message row as information | `test/data/row_correction_test.dart`, `test/widget/edit_hand_rows_test.dart` |
| CI | Accessibility | Fixed: one contrast report per test process (torn lines failed #660) | `tool/accessibility.sh` |
| G | Fuliza P4, P5 (D-9) | Changed to the open item: with draw notices lost, the wallet is exact, owed and charges never exceed what happened, and each lost draw is a Not yet sorted item of exactly its amount on the payment it paid for. Money that vanishes only ever does so on money in with no repayment message, never more than came in. The reviewer's exact owed and charges would need the lost notices made up. 300 seeds each | `test/domain/ledger/fuliza_lost_notice_property_test.dart` |
| G | Journal P1-P4 (D-9) | Moved. P3b and P4 were the test's own mistakes and are changed and marked: P3b contradicted P3 on the segment before the first balance; P4 asked for as many gaps as differences, but a difference of at most one unit is rounding until it adds up past a unit in a month (B3). The app is unchanged | `test/domain/ledger/journal_gap_property_test.dart` |
| G | T3-W3, T3-L3 (D-7) | Moved, set to the chosen behaviour: withholding with no debt named relieves none; the background matcher applies neither receipt to a consulting invoice, still owed 100,000 | `test/data/withholding_paths_audit_test.dart`, `test/features/invoices/legacy_invoice_view_audit_test.dart` |
| G | T-1 | Done: `test_audit/` is empty and gone; every repro runs under `test/`, which the required Check workflow runs in full. `tool/check` now fails on a test outside `test/` or `integration_test/` | `tool/check` (Tests only under test/) |
