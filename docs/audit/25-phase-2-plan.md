# 25. Phase 2 plan: Phase 1 leftovers

Branch `claude/sweet-albattani-bs9rdz`, from dev at `d3310c3b` (Phase 1 merged). Each item was checked against that code on 30 Dec 2026. The rules of Phase 1 stand (doc 23): extend what exists, approval before schema or significant UI changes, mockups in chat first, no merge or release without approval.

## 1. Findings on dev

| # | Leftover | What the code does | Evidence |
|---|---|---|---|
| L-1 | SB-16 | A one-off ticked paid is held out of what is owing, but it is no spending anywhere: outside payments come only from `plan_payments`, which need a repeating bill. `budget_items.is_paid` keeps no date | `plan_payments_repository.dart:494-556`; `tables.dart:1137` |
| L-2 | Reimbursable expenses | `reimbursable_expenses.transaction_id` has no foreign key. Deleting its payment is not refused or explained; the supplier books then show "the linked payment is not in your records", and a restore relinks only because the id comes back | `tables.dart:2827`; `transaction_edits.dart:672-723`; `consulting_journal.dart:146-160` |
| L-3 | Delete preview | Owed before and after is shown only for money out on a debt. Money in from someone who owes you, a lent loan, an informal debt removed with its row, and Fuliza repayments say nothing | `transaction_edits.dart:728-764` |
| L-4 | Enquiry balances | Kept as evidence (S6) but the balance check reads only transaction checkpoints, so a kept enquiry never compares | `balances_providers.dart:351`; `balance_check.dart:238-340` |
| L-5 | Health | Scores debt payments against income and Fuliza days; shows no stock of debt. "What you owe" is one reading (`readOwed`) used by Debts, Goals and Ask | `health_inputs.dart:140-200`; `owed_reading.dart:18-41` |
| L-6 | Home benchmark | One sample of wall time against 5,000 ms; a busy host can pass it | `test/perf/hot_paths_benchmark_test.dart:39-97,170-194` |
| L-7 | `sheets_screen_test` | Registers nothing without `ACCESSIBILITY=true`; under it, a bare `pumpAndSettle` can spin on a sheet that never settles | `test/screenshots/sheets_screen_test.dart:56,89` |
| L-8 | Line rules | Review items keep the institution only, so a rule cannot be limited to one M-Pesa line | `tables.dart` `ReviewItems` |
| L-9 | Card twin with no rate | The two messages stay apart; no question is asked | doc 23 §7 |
| L-10 | Edit history screen | Undo last edit only; no list of versions | `transaction_versions` |
| L-11 | FX-6 | The reference rate is exact when both rates are; a rate from before v105 falls back to its decimal, which is all that is known | `invoice_payments.dart:26-45` |
| L-12 | Names as rule fields | Not built: a field for names would let one rule cover different people and shops | `message_pattern.dart` |

## 2. Decisions (owner, 30 Dec 2026)

| # | Question | Decision |
|---|---|---|
| D-15 | SB-16: date for a one-off ticked paid | A new `budget_items.paid_on` (schema 112) is stamped when it is ticked, kept inside its month. One ticked before the upgrade counts on its month's last day |
| D-16 | Deleting a reimbursable expense's payment | Refused, naming the expense to unlink first, as D-13 |
| D-17 | Message rules for one line | Build: `review_items.account_id` (schema 112). Waiting messages from before keep no line and fit only rules for the whole institution |
| D-18 | Differences of at most KES 1 | Keep B3 |
| D-19 | L-4: answering a gap a kept enquiry raises | `reconciliation_exceptions.observation_id` (schema 112, additive), so an enquiry gap takes the same answers as any gap: Still waiting, Ignore, Add it, a correction |
| D-20 | SB-16: how much of a ticked one-off counts | Only the unpaid rest: its amount less what transactions placed on it or in its category already paid in Plan, so Plan, Insights, Home and the books agree and nothing counts twice |

## 3. Order of work

1. **H. No schema**: L-2 (refuse, D-16), L-3 (preview for every linked kind), L-4 (a kept enquiry is a check: a difference is a gap, figures do not move; the sheet says "Keep the balance as a check" as approved in D-14), L-6 (median of three and CPU time), L-7 (bounded settle).
2. **I. Schema 112** (D-15, D-17, D-19): `budget_items.paid_on`, `review_items.account_id`, `reconciliation_exceptions.observation_id`, all additive in one transactional step. Then L-1 (D-20), L-8 and L-4 (moved from H).
3. **J. Screens, after mockups**: L-5 (What you owe on Health, shown and not scored), L-9 (card twin "Same payment?"), L-10 (edit history list). Mockups approved by the owner, 30 Dec 2026.

Not planned: L-11 (nothing better is known for old rates), L-12 (names stay word for word). The owner kept both closed, 30 Dec 2026.

## 4. Progress

| Batch | Item | State | Tests |
|---|---|---|---|
| H1 | L-2, D-16: a reimbursable expense's payment is refused for delete and for Not a transaction, naming the supplier and client; "Unlink from the expense" keeps the expense | Done | `linked_delete_test.dart` D-16; `edit_hand_rows_test.dart` D-16 |
| H2 | L-3: the linked delete sheet carries the loan sentence the plain confirm shows (lent, borrowed, repaid either way) when it also reaches a bill, tax or own move | Done | `edit_hand_rows_test.dart` "the loan still says it goes" |
| H3 | L-4: kept enquiries as checks | Moved to I (D-19) | — |
| H4 | L-6: screen benchmarks take the median of three and check the smaller of wall and CPU time; ceilings unchanged | Done | `hot_paths_benchmark_test.dart` |
| H5 | L-7: the sheets check pumps bounded frames, no bare `pumpAndSettle` | Done | 220 sheet checks under `ACCESSIBILITY=true` |
| I1 | Schema 112: `budget_items.paid_on`, `review_items.account_id`, `reconciliation_exceptions.observation_id`, added in one transactional step, each only where missing; rows kept, new columns null | Done | `phase_2_columns_schema_test.dart` |
| I2 | L-1, D-15, D-20: a ticked one-off or arrear stamps `paid_on` (today, kept inside its month; cleared on untick). Plan counts its unpaid rest as spent in its category, and Insights, Home money out and the books count the same rest as paid outside the app, on that day (a tick from before 112: the month's last day), moving no account | Done | `ticked_one_off_test.dart`; `outside_payment_test.dart` "a one-off ticked paid"; `plan_editing_test.dart` |
| I3 | L-4, D-19: a kept balance enquiry is checked against the records at its time; one that does not follow is a gap closing on it, with the usual reasons and answers, kept by `observation_id`; it moves no figure. The sheet says "Keep the balance as a check" (D-14) | Done | `enquiry_check_test.dart`; `enquiry_gap_answers_test.dart` |
| I4 | L-8, D-17: an unread M-Pesa message keeps the account of its SIM's line once split; "Ignore all like this" offers "Only on <line>", and such a rule fits only that line; a balance enquiry on a known line keeps its balance there | Done | `line_rules_test.dart`; `notices_like_it_test.dart` L-8; `mpesa_lines_test.dart` L-8 |
| J1 | L-5: the Insights Health card shows "What you owe" below the pillars, the figure Debts and Goals show (read from Debts' own reading), marked "Not in the score"; its sheet lists each line, names a currency left out for want of a rate, and opens Debts. The score is unchanged | Done | `insights_test.dart` L-5 (2) |
| J2 | L-9: a card payment left in another currency with no rate for its day, and a debit within 15 minutes on the same account (the same day for a statement), no two references differing, are asked about as "Same payment?" on Not yet sorted, read over every transaction, not only unsorted ones. "Same payment" keeps the card payment with the rate got from the two amounts, exact, so it counts as the debit's amount to the cent; the debit goes to Recently deleted, and Undo brings both back. "Two payments" keeps both and is not asked again | Done | `unrated_card_twins_test.dart`; `same_card_payment_test.dart`; `same_payment_no_rate_test.dart` |
| J3 | L-10: Edit history lists every edit of a transaction, newest first, undone ones marked, each field's old value struck through and the new one beside it, and how it was added. "Restore earlier value" puts back what one edit changed as a new edit; nothing is removed. Undo now also keeps what the undone edit made, as a record of the undo, so its history can show it | Done | `edit_steps_test.dart`; `edit_history_test.dart` L-10; `edit_hand_rows_test.dart` L-10 |

**H3 held.** `checkAccount` already compares a claimed balance without moving figures, so a kept enquiry can raise a gap. But every answer to a gap is stored against the gap's closing transaction: "Still waiting" and "Ignore" in `reconciliation_exceptions.checkpoint_id`, and "Add it" through `linkAdded`, both with a foreign key to `transactions`. An enquiry has no transaction, so its gap could be shown but not answered. The two ways forward are a column naming the observation (a schema change beyond the two approved for 112) or answering such a gap only by adding what is missing, a correction, or forgetting the kept balance. The owner chose the column (D-19, 30 Dec 2026), so L-4 moves to batch I.

**I2 limit.** The outside amount is worked out per month by Plan's review of transactions by category, without the books' journal: the journal posts this amount, so reading it there would go round in a circle. The Plan screen reads the journal. Where the journal places part of a transaction in another category than its own (a split), the category's paid figure can differ, and so the unpaid rest the books post can differ from what the Plan screen shows. Plain transactions agree.

**J3 limit.** An edit undone before batch J kept only its earlier values, so its history says "What it changed was not kept." The test that read the one version left after an undo now finds the edit by its source, as Undo also keeps a record (marked in `edit_history_test.dart`).
