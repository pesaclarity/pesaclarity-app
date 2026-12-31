# 21 — Financial integrity completion

Date: 2026-12-23. Completion record for the owner's brief of 23 Dec 2026 (financial integrity completion). It lists what changed, the test that proves each change, what the owner decided, and what is still open. Finding IDs are those of doc 19 (A–E, I) and doc 20 (DB-n, L1-n, L2-n, T3-n). None is renumbered.

**Name clash.** Phase D's groups are named D1–D8 (doc 20 §8, the plan's §3). Doc 19's Fuliza findings are also named D2–D9. In this document a Phase D group is always written "group D4"; a bare "D4" is the doc 19 finding.

---

## 1. Scope and baseline

| | |
|---|---|
| Baseline | v0.8.0 (`pubspec.yaml` 0.8.0+34), `dev` at `ae9ffb9` (PR #643 merged). Schema v100, 125 tables |
| Branch | `feat/financial-integrity-completion`, head `c8d7b12`. 89 commits (`git log --no-merges ae9ffb9..c8d7b12`), merged through 17 merge commits |
| End state | Schema v103. No table or column dropped |
| Rules | Synthetic data only. No silent rewrite of financial history. An expected value changes only if it encoded the defect or an owner decision, and each such test is marked (§3). Safe to spend's formula is unchanged |

**Verified at the baseline, not changed here.** These were fixed in #643 and were checked again against `ae9ffb9`. They appear in §4 as accepted policies, with their tests:

| Item | Commit (#643) | Test |
|---|---|---|
| SACCO check-off writes no inferred repayment (DB-2, L6) | `48c68d4` | `test/data/personal_loans_audit_test.dart`, `test/data/sacco_and_account_edits_test.dart`, `test/widget/account_edit_sacco_test.dart` |
| A bill paid outside the app is spending (DB-18) | `cec22ed` | `test/features/plan/outside_payment_test.dart` |
| E9: Plan and Safe to spend keep today's fee difference | `98aa279` | `test/domain/budget/plan_vs_safe_to_spend_fee_test.dart` |
| Your year keeps the #588 ledger-level rule (DB-24); superseded on 31 Dec 2026, see section 4 | `9ac1f6f` | `test/features/wrapped/year_ledger_level_test.dart` |
| D12 split and the 3-month Fuliza rule | `d949d80`, `dcac10d` | `test/features/balances/fuliza_visibility_lineage_test.dart`, `test_audit/d_loans_test.dart` |
| Raw-SQL share apply notifies the stream (DB-14, first case) | before `ae9ffb9` | `share_repository.dart` already called `notifyUpdates` |

**Newly fixed on this branch:** everything in §2 with a fix commit.

---

## 2. Findings

**How a status was decided.** The brief says: "Do not declare a finding resolved solely because documentation, a test or a proposed architecture exists."

- **Fixed:** the code changed, and the test is named in the commit. The test checks the corrected shilling figure, and the commit gives the old figure or says the test fails on the base.
- **Partly fixed:** some of the defect is fixed this way. The row says what is missing.
- **Policy:** the owner decided the behaviour (§4).
- **Open:** not fixed.

I did not re-run the tests against the base commit. "Fails without it" is taken from the commit bodies.

### 2.1 Business

| ID | Defect | Status | Fix | Proving tests |
|---|---|---|---|---|
| DB-3 | One receipt could be both a sale and an invoice payment | Fixed | `d43bcc7` | `test/data/transaction_claims_test.dart` "a receipt of 100,000 already a sale of 100,000 cannot also pay a consulting invoice; the invoice stays owed 100,000"; `test/data/db_biz_receipts_test.dart` "T3-R3 money already claimed by a Sell sale cannot also pay a consulting invoice". The one claim table (group D3) is still to do |
| DB-4 | A linked receipt filed as Customer payments took Owed to you off twice | Fixed | `f7c3957` | `test/domain/consulting/linked_receipt_remainder_test.dart` "filed as Customer payments: the 100,000 comes off Owed to you, not counted again"; `test/features/books/consulting_payment_once_test.dart`; `db_biz_receipts_test.dart` "T3-R1 …" |
| DB-5 | The background matcher settled a consulting invoice again | Fixed | `c8280d9` | `test/features/invoices/legacy_consulting_guard_test.dart` "the background matcher leaves a consulting invoice of 100,000 to consulting: nothing applied, still owed 100,000". The `test_audit` T3-L3 repro still expects another outcome (§8) |
| DB-6 | The older invoice readers counted drafts as owed and reversals as payments | Fixed | `c8280d9` | `legacy_consulting_guard_test.dart` "owed: 100,000 invoice, 40,000 paid and reversed, 30,000 paid: 70,000 left in every reader", "a discarded draft is not owed and is not in Your year"; `test/features/invoices/owed_paths_lineage_test.dart` (moved repro) |
| DB-7 | Consulting Home's Received read only `client_receipts`, which nothing writes | Fixed | `f3682bf` | `test/features/consulting/received_money_test.dart` "invoice 100,000 paid 94,500 cash, 5,000 withheld, 500 charge: Received 94,500 on Home"; `home_received_lineage_test.dart` (moved repro); `payment_everywhere_test.dart` (`45167d5`) |
| DB-8 | "Profit this month" read the books on Home and the role path in Pay yourself | Fixed (business spaces) | `4883e8c` | `test/features/sales/pay_yourself_profit_test.dart` "invoice 100,000 issued 5 Nov, paid 20 Nov …: profit 99,500 on every screen"; `profit_paths_lineage_test.dart` (moved repro). Other space kinds wait on doc 20 decision 6 |
| DB-31 | Withholding on the older path posted as Tax expense | Fixed | `b272667`, `44c2d6a` (v102, group D6) | `test/features/tax/withholding_credit_rule_test.dart` "a new 5,000 withholding: credit 5,000, no tax expense", "3,000 posted as tax by the earlier app moves to the credit in the open month …"; `test/data/phase_d_withholding_test.dart` "11,500 withheld in a closed October: October unchanged, a correction of 11,500 in the open month …"; `wht_paths_lineage_test.dart` "legacy WHT is a tax credit too, not a P&L cost" |
| DB-32 | Tax withheld left out consulting withholding | Fixed | `50169d3`, `4e7101b` | `test/features/tax/withheld_from_books_test.dart` "5,000 withheld on a consulting invoice and 2,000 on an older one: withheld 7,000, listed as two"; `wht_paths_lineage_test.dart` (moved repro) |
| DB-33 | Withholding and Got paid came off the oldest debt of anyone with the same name | Partly fixed | `1016e9b`, `5f92763` (`quick_records.lent_loan_id`), `9913f27` | `test/features/tax/withholding_own_debt_test.dart` "5,000 withheld from invoice two comes off invoice two only; the older 100,000 stays owed in full"; `test/features/sales/got_paid_named_loan_test.dart` "Otieno owes 800 then 500; paying 500 on the newer loan clears it …". **Missing:** a Got paid that names no loan, from a customer who owes on several, still comes off the oldest first. It needs a loan picker. A withholding that names no debt is kept and relieves nothing, for the person to match |
| DB-34 | The exported cash book left out the owner's accounts | Fixed | `58dbe92` | `test/features/business_insights/report_cash_book_test.dart` "till 3,000 in; owner's line 2,000 in and 500 out: the export shows 5,000 in and 500 out"; `export_vs_screen_lineage_test.dart` (moved repro) |
| DB-35 | The Stock screen (cache) and the books (moves) disagreed | Fixed | `772eb31`; `bcba19b` (note) | `test/features/stock/stock_value_from_moves_test.dart` "2 kg at 0.33, ten 0.1 kg write-offs: 1 kg left worth 0.33 on the Stock screen and in the books"; `stock_value_lineage_test.dart` (moved repro). The cache writes stay (§8) |
| DB-40 | Dead tables and dead engines | Partly fixed | `bcba19b` (group D7) | No behaviour test (no behaviour changed). `financial_tables_test.dart` "names every table of the schema once, each with a reason" holds the retiring marks. **Missing:** the tables are not dropped yet (that waits for two releases with no reads). `position()` and `journal()` still serve about 20 audit-test call sites |

### 2.2 Personal, ledger and infrastructure

| ID | Defect | Status | Fix | Proving tests |
|---|---|---|---|---|
| DB-1, D9 | A hand repayment and its message counted twice: journal Borrowed 80,000, Debts 90,000 | Partly fixed | `5f92763`, `d1401b6`, `b3e2765` | `test/data/hand_repayment_links_test.dart` "(a) the same day: a 10,000 hand record and its 10,000 message are one repayment, 90,000 owed in Debts and the journal", "(b) across midnight …", "(c) money lent …"; `links_and_foundations_schema_test.dart` "a hand repayment is linked only to the one transaction that is the same payment"; `test/features/debts/same_repayment_card_test.dart` "Link counts the repayment once: 90,000 owed". **Missing:** Debts' per-loan balances still come from the loan register (the totals agree). They move with group D2 (owner decision) |
| DB-2 | A SACCO check-off wrote inferred repayments when Debts was read | Policy | `48c68d4` (#643) | See §1. Also cited in this branch's commits for the Same repayment? card |
| DB-9, L1-1 | Insights changed rules when an account was picked; the breakdown ignored the filter | Fixed | `72dee99`, `63c7164`, `45bb668` | `test/features/insights/category_breakdown_filter_test.dart` "M-Pesa picked: the Food slice and its breakdown both show 3,000"; `test/features/ledger/ledger_queries_test.dart` "a filter picks postings and never changes the basis" |
| DB-10 | A hand match could pair an inflow already paired; no pair rule in the database | Fixed (new writes) | `5f92763` | `test/data/links_and_foundations_schema_test.dart` "rows that already break a rule stay and are listed; only a new write that breaks one is refused". Stored breaks are listed by `integrityViolations`, not repaired |
| DB-11, DB-12 | Money tables missing from the change stream | Fixed | `9c98710`, `3c9e6b9` | `test/data/ledger_invalidation/financial_tables_test.dart` "the tables the brief found missing are followed", "`$name` refreshes the ledger, the generation and ledgerChangesProvider" (one per table) |
| DB-13 | The keeper followed few tables; the rate signature hashed count and max only; month close did not sync | Fixed | `9c98710`, `aea2afb`, `6d8f72a` | `financial_tables_test.dart` "`$name` makes the keeper post again", "a rate rewritten for a day that already had one posts the exchange again: KES 13,050 for USD 100 costs 130 at 129.20 and 100 at 129.50"; `test/features/balances/close_month_posts_first_test.dart` "closing November straight after a payment is typed in keeps it: KES 10,000 less KES 1,500 leaves KES 8,500" |
| DB-14 | Raw-SQL writes told no stream | Fixed | `a6a75e1`; `b3e2765` (loan link and unlink) | `financial_tables_test.dart` group "raw SQL tells the ledger (DB-14)": "merging SACCOs", "merging categories", "folding an account into another" |
| DB-15 | Money providers read once and went stale | Fixed | `f11b34f` | `test/features/ledger/change_sources_test.dart` "`$name` works out again after a payment is stored" |
| DB-16 | The journal read dropped adjustment entries | Fixed | `019540d`, `59745db`, `217466b`, `63c7164`, `c083d0e` | `test/data/loan_interest_adjustment_test.dart` "an interest adjustment that raises the debt is in December's money out"; `ledger_queries_test.dart` "the whole space reads the full journal, adjustments once"; `test/features/activity/activity_week_queries_test.dart` "Activity's week is the whole space's, interest included"; `test/features/home/health_layer_test.dart` "interest a lender added counts as Home counts it" |
| DB-17 | Page reads wrote financial records | Fixed | `61d2e32`, `2d5200f`, `1ce16ea`, `921ec54` | `test/features/ledger/ledger_jobs_test.dart` groups "reading leaves the database as it was" and "each job still runs", "a job that fails on a locked database runs again later …"; `test/features/spaces/space_left_connection_test.dart`. The journal's sync on read stays on purpose: the journal is a rebuildable cache |
| DB-18 | A bill marked paid counted in Plan with no journal entry | Policy | `cec22ed` (#643) | §1. Home now gets these from the journal's adjustment entries, not by adding them separately (`217466b`) |
| DB-19 (Plan) | A marked-paid bill matched any payment of the same amount | Fixed | `7b8d99f`, `8a32c49` | `test/features/plan/plan_matching_proof_test.dart` "an unrelated 32,000 send guessed as Rent is not auto-matched; the mark keeps counting and the duplicate question is raised" |
| DB-19 (business) | Sales and records matched on amount and time alone | Fixed (owner rule) | `327bab7`, `e54f7d8` | `test/domain/sales/sale_matching_proof_test.dart` "two 500 sales in one hour, different customers: each message goes to its sale by number", "no customer: never matched, only suggested"; `test/features/sales/match_by_number_test.dart`; `test/features/sales/waiting_suggestion_test.dart` "one tap on the suggested message confirms it" |
| DB-20 | A waiting mark and the real payment counted twice | Fixed | `7b8d99f`, `2503b6d`, `5965227` | `test/features/plan/guessed_duplicate_states_test.dart` "Rent marked paid and a guessed 32,000 send, `${state}`: Rent …"; `plan_matching_proof_test.dart` "a person-set Rent 8 days away is likely …"; `same_payment_row_test.dart`; `test/features/income/safe_to_spend_guessed_duplicate_test.dart` "a mark with an open guessed duplicate leaves Safe to spend as it was" |
| DB-22 | Budget actuals worked out four ways (notifications, Health) | Partly fixed | `6cf7ae3`, `a220067`, `c083d0e`, `8d2ae46` | `test/features/reminders/budget_alert_inputs_test.dart` "a bill marked paid counts in the notification as in Plan"; `health_layer_test.dart` "a split payment counts by its parts against the plan"; `cross_feature_agreement_test.dart`. **Missing:** which bills a bill reminder says are due is read from entries and marked-paid bills, not the journal. `8d2ae46` went back to that because a journal sync on each reminder sync wrote a second settings row |
| DB-23 | A category merge moved an archived budget's lines into the target | Fixed | `6bc8601` | `test/data/category_merge_archive_test.dart` "a merge leaves the retired Snacks budget retired: December plans Food 8,000, not 18,000" |
| — (review) | Deleting a subcategory deleted its frozen month-end snapshots | Fixed | `655b1c6` | `test/data/subcategory_delete_snapshots_test.dart` "October frozen with Rides 3,000 of 4,000: after the delete, the row and its name are kept" |
| DB-24 | Your year counts at ledger level | Superseded: Your year now equals Home's months | `9ac1f6f` (#643); `0bb430c` (comment); `3140d32`, `8b8360a` (#664) | `test/features/wrapped/year_ledger_level_test.dart`, `year_kept_test.dart`, `wrapped_agreement_test.dart` |
| DB-25 | Savings interest held twice (readings settlement and a transaction row) | Partly fixed | `5f92763`, `adbf731`, `4f7fa8a` (group D5) | `test/data/phase_d_savings_test.dart` "one item per gap: 150 interest by the person, 100 open", "a version-101 file gets the items; every figure is as before (expected difference: none)". **Missing:** the interest and correction transactions still carry the postings. Moving them onto the reconciliation items is not done |
| E1, E2 | A savings rise nobody explained was booked as interest | Fixed (owner decision) | `5f92763`, `adbf731` | `test/data/savings_unexplained_rise_test.dart` "unanswered, the 150 is no interest and no income: one correction, and a question for +150", "Yes makes the 150 interest income; the correction goes", "No leaves the 150 a correction, never income, and asks no more"; `test/widget/savings_test.dart` "a rise nobody explained is asked about: Yes makes it interest (E1, owner decision 23 Dec 2026)" |
| DB-26 | Insights' money-in chart used `incomeOf`; patterns used `spendingOf` | Fixed | `72dee99`, `ccf3f93` | `test/domain/insights/money_in_from_journal_test.dart` "the chart, breakdown, look back and findings show the same 17,000"; `test/domain/insights/patterns_from_journal_test.dart` "On repeat totals the posted spending", "Your week reads the posted spending" |
| DB-27 | Insights mixed rules; Ask had its own spent, money out and money in | Fixed | `72dee99`, `45bb668`, `ea6a5ae` | `money_in_from_journal_test.dart` "Home money in is 17,000 and income 4,000"; `test/domain/ask/engine_test.dart` "with nothing named, spending, money out and money in are the query layer's, as Home's (DB-27)"; `cross_feature_agreement_test.dart` "the agreement matrix: every surface reads the same month". A named Ask total still sums its entries, by design |
| DB-36 | A journal entry could be reversed twice; postings could be edited | Fixed (new writes) | `5f92763` | `links_and_foundations_schema_test.dart` "rows that already break a rule stay and are listed; only a new write that breaks one is refused" |
| DB-42, DB-43 | Money facts in settings JSON; exchange rates kept in many places | Partly fixed | `6542cf3` (group D4) | `test/data/phase_d_settings_test.dart` "a version-101 file: every money fact is in its table, as the app read it, and converts exactly as before", "the settings are still written beside the tables (dual write)". **Missing:** the settings are still written for one release. `transactions.fx_rate_micros`, `tax_kes_rate_micros`, `postings.rate_micros`, `fx_snapshots` and `invoices.fx_rate_micros` still hold rates. Other DB-43 items (`transactions.goal_id`, split rules lost on payee merge, `recurring.debt_id` worked out by name) are not touched |
| C7 | Rates kept as rounded micros drift | Open | `6542cf3` (store only) | `dated_rates` keeps exact integer ratios, but postings still convert with `rate_micros`. `test_audit/c7_rate_micros_drift_test.dart` still fails (run at `c8d7b12`): C7a KES 130,005.20 for 130,000.00; C7b 99,996.00 for 100,000.00 |
| DB-28, DB-29, DB-30, D14 | Loans lived only in their registers; stated balances overwrote what the records showed; lent loans never opened in the journal | Fixed | `e572149`, `5a06598`, `249e905` (v103, group D2) | `test/data/phase_d_loan_gap_test.dart` (3 tests), `test/data/phase_d_loans_test.dart`, `test/widget/loan_gap_test.dart`, `test/data/hand_repayments_journal_test.dart` (Owed to you 600,000, marked "Encoded the defect (D14)") |
| DB-5, DB-6, DB-7 | Client money claimed in four places with no shared rule | Fixed | `fbd95cf` (v103, group D3) | `test/data/phase_d_claims_test.dart` (6 tests) |
| DB-41, A13 | Deleted, moved, set-aside and declined records kept in five tables | Fixed | `56908ab` (v103, group D1) | `test/data/phase_d_evidence_test.dart` (rescan adds 0 after the upgrade) |
| DB-37, DB-39 | Checkpoints and stored gaps held on rows instead of observations | Partly fixed | `22c46ac` (v103, group D8) | `test/data/phase_d_observations_test.dart`. Readers not switched; see §8 |

### 2.3 Doc 19 findings (ingestion, openings, transfers, Fuliza)

| ID | Defect | Status | Fix | Proving tests |
|---|---|---|---|---|
| A12 | A card payment and a debit within 10% merged into one | Fixed (owner decision) | `e0290f9`, `9c4f94d` | `test/domain/ledger/card_twins_exact_test.dart` "an unrelated KES 6,000 debit is not USD 50 (KES 6,450)", "one cent off is not the same money"; `test/data/card_twin_reference_test.dart` "the same reference merges them, with the bank's 3% margin", "references that differ are two payments, even at the exact rate"; `test/features/review/ask_first_count_test.dart` |
| B2, I4, E5 | Openings moved or overwritten: savings link, SACCO share edit, share sync source, Clear data's owner's part | Fixed | `4b786c5`, `a66dc7d`, `fda2988`, `6476c2a` | `test/data/savings_repository_test.dart` group "a given opening": "stays where a statement put it when an older payment turns up"; `test/data/sacco_shares_set_audit_test.dart` "the unexplained part is a correction dated when the shares were set; the opening never moves (I4)"; `test/data/sharing/share_repository_test.dart` "an account's opening keeps where it came from on every phone (I4)"; `test/domain/sharing/share_opening_source_test.dart`; `test/features/spaces/money_between_spaces_rest_test.dart` "\"Keep it apart\": the cleared stall keeps On your M-Pesa 650 as …" |
| B3 | A claimed balance became a checkpoint within one unit | Fixed | `5d7a344` | `test/domain/ledger/balance_claim_exact_test.dart` "a claim one minor unit off is left out: the gap stays visible" |
| C1 | Legacy guessed pairs hid income and spending | Fixed | `f29223f`, `9b76f83` | `test/data/legacy_guess_pairs_test.dart` "an unconfirmed legacy guess counts as two ordinary transactions; the link and the question stay", "once the person says Yes it counts as a move". Figures change for existing users |
| C3, C4, C10 | Balances counted money on its way in the confirmed balance and the total | Fixed | `c9a6c11` | `test/features/balances/bank_balances_test.dart`, `bank_balances_screens_test.dart` (changed, §3); `test/data/cross_feature_agreement_test.dart` "Home, Insights, Plan, the notification and Balances agree" |
| D2, D8 | Fuliza charges came from an unsourced 1% constant; a repair wrote an estimated fee | Fixed (owner decision) | `b6a852a`, `cc4cdf1`, `a4261e5`, `6761506`, `38d5a40` | `test/domain/ledger/fuliza_rules_test.dart` "a draw of 300 held 5 days: three free days, then 3.00 twice", "a draw of 1,200 held 2 days: 21.60 a day, no free days", "at most 30.00 a day: more than that stays unexplained", "a debt already owed on 1 October 2022 keeps the old, unverified price until cleared"; `test/data/fuliza_charge_entries_test.dart` "with no verified price list, the 30 the totals show is no charge and stays unexplained (D2, D8)". The agent's readings in §4a need confirmation |
| D3, D5 | A repayment paired with money in on balance and time | Fixed | `14cae04` | `test/domain/ledger/fuliza_repayment_pairing_test.dart` "an unrelated money in with the same balance, nearer in time, is not the one the repayment came from", "the same balance and time alone only suggest the pair" |
| D4 | "Already repaid" for a late draw was decided within one unit | Fixed | `9ef7f77` | `test/domain/ledger/fuliza_exact_test.dart` "one minor unit more is a new draw, never rounded away" |
| D6 | `FulizaLedger` (timing FIFO) disagreed with the journal | Fixed | `b6a852a` | `test/domain/ledger/fuliza_cross_path_test.dart`: journal, wallet walk, Debts tracker, Insights, Your year and month totals give one figure, repaid and still owed |
| D9 (D-wallet) | Money in the wallet alone cleared Fuliza owed | Fixed (owner decision) | `9ffdd4a` | `test/domain/ledger/fuliza_cleared_test.dart` "a later positive balance alone leaves it owed", "a message saying nothing is owed clears it", "a message saying more is owed does not clear it" |
| D12 | Track Fuliza hid the liability | Policy | `d949d80` (#643) | §1 |
| E9 | Plan and Safe to spend treat fees differently | Policy | `98aa279` (#643) | §1 |

IDs in doc 20 §4 that are not listed here were not changed on this branch.

---

## 3. Changed test expectations

Every existing expectation that changed, with its reason. Each one is marked in its test with `// Encoded the defect (ID)` or `// Owner decision (23 Dec 2026 …)`.

| Commit | ID | Test file(s) | Old → new | Reason |
|---|---|---|---|---|
| `b272667` | DB-31 | `test/features/invoices/invoices_test.dart`, `test/features/tax/tax_test.dart` | a new withholding on `Tax` → on Withholding tax credit | Encoded the defect |
| `b6a852a` | D2, D8 | `fuliza_test`, `fuliza_tracker_test`, `first_insight_test`, `leakage_test`, `journal_balances_test` | daily charges from the unverified 1% a day → none without a verified list | Encoded the defect |
| `b6a852a` | D2, D8 | `test/features/sms/fuliza_same_code_test.dart` | 1% access fee written by the repair → the printed fee or none | Encoded the defect |
| `b6a852a` | D6 | `test/domain/ledger/fuliza_test.dart` | `FulizaLedger`'s own draw-first order → the walk's order | Encoded the defect |
| `b6a852a`, `cc4cdf1` | D6 | `fuliza_charge_dates_audit_test`, `fuliza_lost_notice_property_test`, `test/data/fuliza_charge_entries_test.dart` | figures unchanged; now run under a test-only verified price list | Mechanism tests kept meaningful |
| `6476c2a` | I4 | `test/features/spaces/money_between_spaces_rest_test.dart` | no transactions left (650 in the opening) → one dated correction, opening unchanged | Encoded the defect |
| `327bab7` | DB-19 | `test/domain/sales/sale_matching_test.dart` (one line) | a guess of another category matched → left to the person | Encoded the defect |
| `e0290f9` | A12 | `kcb_messages_test`, `statement_dedupe_test`, `money_in_another_currency_test` | a match within 10% → exact day's amount matches; close amounts stay two and are asked about | Encoded the defect |
| `c9a6c11` | C4 | `bank_balances_test` | KCB held and total 25,000 → 20,000 with 5,000 on its way | Encoded the defect |
| `c9a6c11` | C4 | `bank_balances_screens_test` | Co-op 23,450 and its total → 18,450 with 5,000 on its way | Encoded the defect |
| `a4261e5` | D2, D8 | `test/domain/priorities/spending_priorities_test.dart` | costs 540 → 500 (later 548 under v2) | Encoded the defect |
| `5f92763` | E1 | `test/data/app_database_test.dart` | a new reading stores an answer → stores none | Owner decision |
| `5f92763` | DB-10 | `evidence_tombstones_schema_test` | the fixture's half pair now listed under the new rule | A stored break listed; no figure changed |
| `adbf731` | E1, E2 | `savings_repository_test`, `savings_interest_lineage_audit_test`, `pocket_gap_typed_audit_test`, `savings_interest_test`, `mpesa_family_messages_test`, `manage_spaces_test`; screenshot fixtures `savings_records`, `mpesa_family_records` | a typed rise was interest by itself → confirmed with `gapIsInterest: true`; figures unchanged | Owner decision |
| `e54f7d8` | DB-19 | `sale_matching_test`, `sell_and_pay_test`, `records_test`, `pay_yourself_test`, `money_between_spaces_rest_test`; `sale_matching_guess_test` replaced by `sale_matching_proof_test` | matched on amount and time with no one named → fixtures name the customer or payer, or confirm a suggestion, or carry a code | Encoded the defect, and owner decision |
| `2503b6d` | DB-20 | `test/features/plan/plan_matching_proof_test.dart` | Rent 64,000 while the question is open → 32,000; outside payments [32,000] → none | Owner decision |
| `9ffdd4a` | D9 | `test/domain/ledger/fuliza_cleared_test.dart` | a later 6,000 balance cleared 490.07 → stays owed, gap 6,050 | Owner decision |
| `9ffdd4a` | D9 | `test/domain/books/journal_balances_test.dart` | old-walk oracle 0 owed between money in and repayment → 1,010 | Encoded the defect |
| `9b83d52` | — | `test/features/review/skip_test.dart` | "All 4" → "All 5", "All 1" → "All 2" | Owner decision |
| `01f2dd5` | DB-31 | `test/money_audit/adjustments_journal_equivalence_test.dart` | never-posted withholding 11,500 as tax → as credit, tax 0 | Owner decision |
| `dbf03b7` | DB-31 | `test/money_audit/closed_period_paths_test.dart` | checked on Tax → checked on Withholding tax credit; amounts unchanged | Owner decision |
| `38d5a40` | D2, D8 | `fuliza_test` | fees 0 → 6 | Owner decision (v2) |
| `38d5a40` | D2, D8 | `fuliza_evidence_audit_test` D2b | bound ≤ 31.20 → 54.20, with 461.80 unexplained | Owner decision (v2) |
| `38d5a40` | D2, D8 | `spending_priorities_test` | financial costs 500 → 548 | Owner decision (v2) |
| `38d5a40` | D2, D8 | `leakage_test` | fulizaMinor 0 → 48; costs 500 → 548; October spending 53,600 → 53,648 | Owner decision (v2) |
| `38d5a40` | D2, D8 | `first_insight_test` | spending +43.20; costs 30 → 73.20; Fuliza fees 0 → 43.20 | Owner decision (v2) |
| `38d5a40` | D2, D8 | `fuliza_tracker_test` | December fees 0 → 6 | Owner decision (v2) |
| `38d5a40` | D2, D8 | `journal_balances_test` ("terms"), `fuliza_rules_test` | reads version 1 on 1 Sep 2022 and adds a v2 check; rules test rewritten for two versions | Owner decision (v2) |
| `019540d` | DB-16 | `test/data/loan_interest_adjustment_test.dart` (moved repro) | expectation kept; the statement is dated in December as the repro meant, and a second test keeps 30 November and reads November | Repro dated the interest in the wrong month |
| `44c2d6a` | DB-31 | `withholding_credit_rule_test`, `test/money_audit/books_adjustments_fixture.dart` | the old Tax entry stays → moves to the credit in the open month | Owner decision |
| `4f7fa8a` | DB-25 | `links_and_foundations_schema_test` "the new tables start empty …" | empty → allows the `savings_pocket` items v102 adds | Owner decision |

**No expected value changed** in these commits, only their setup: `61d2e32`, `22b8971` and `8a32c49` (tests run the ledger jobs as the app does), `6542cf3` (tests seed the rate store as well as the settings), `6761506` (the fixture's draw prints its 3.00 access fee).

The markers in `personal_loans_audit_test`, `sacco_and_account_edits_test`, `account_edit_sacco_test`, `plan_vs_safe_to_spend_fee_test` and `year_ledger_level_test` come from #643 (before the baseline).

---

## 4. Accepted policies (owner decisions)

| Policy | What it means | Where |
|---|---|---|
| 3-month Fuliza rule | Fuliza is tracked only with a draw or repayment in the last 3 months. Kept again on 23 Dec 2026. The window counts back from the newest record, not from today | #643; `fuliza_visibility_lineage_test` |
| D12 split | Net worth and Debts always count recent Fuliza owed. On hand, Balances and Safe to spend follow Track Fuliza. Debts lists active Fuliza even with tracking off | #643 |
| Your year matches Home | Your year is read from the shared ledger and equals Home's months, Insights' totals and the query layer's. Accepted on 31 Dec 2026; it replaces the 23 Dec decision to keep the #588 ledger-level rule | `3140d32`, `8b8360a` (#664); `year_ledger_level_test`, `year_kept_test`, `wrapped_agreement_test` |
| E9 | Plan and Safe to spend keep today's behaviour. Safe to spend's formula is unchanged; `safe_to_spend_guessed_duplicate_test` checks it after DB-20 | `98aa279`; `plan_vs_safe_to_spend_fee_test` |
| Outside payments counted | A bill paid outside the app is spending against "Paid from outside the app" (`BookAccount.outsideTheApp`) | `cec22ed`; `outside_payment_test` |
| SACCO check-off | No inferred repayment is written from the schedule | `48c68d4` |
| Savings rises | A rise nobody explained stays unresolved until the person confirms it or a message says interest. The 25% ceiling is a hint only | `adbf731` |
| Old savings readings | Readings stored before v101 keep the meaning they were booked with. Only new readings start as unknown | `5f92763`, `adbf731`, `4f7fa8a` |
| DB-19 business matching | Auto-match only on a receipt code, or the payer's number or name, with the exact amount and one candidate. Anything else is a one-tap suggestion | `e54f7d8` |
| DB-20 held-out Plan guess | A guessed match keeps the mark. The guessed transaction is held out of the bill's category while the question is open. Safe to spend is unchanged | `2503b6d`, `5965227` |
| A12 card twins | Merge on a shared reference or the exact printed rate; otherwise ask | `9c4f94d` |
| Fuliza owed clears only on proof | A repayment message, a "nothing owed" message, or a walk that shows M-Pesa kept the money. Never a positive balance alone | `9ffdd4a` |
| Safaricom tariff v2 | Verified price list from 1 Oct 2022, for debts started on or after that day (sources below). Days before then stay unverified: their gaps stay in Not yet sorted | `38d5a40` |
| Loan interest in Spending | Interest a lender adds counts in Spending, not Charges, so money out = spending + charges counts it once. Doc 20 §7.2 had it under Charges; the owner chose Spending | `c083d0e`, `dad6d65` (spending 16,000 includes 2,000 interest; charges 30) |
| D6 open period only | Corrections to withholding history post in the current open period. A closed or filed period is never rewritten | `b272667`, `44c2d6a` |
| Hand repayment balances | Debts' per-loan balances move to the journal with group D2, not now | Owner, 23 Dec 2026 |

**Safaricom tariff v2 sources.** All fetched 23 Dec 2026. The source text is in `lib/src/domain/ledger/fuliza_terms.dart` (`fulizaTariff2022`).

| Source | Date on the page | What it gives |
|---|---|---|
| Fuliza FAQ, https://www.safaricom.co.ke/media-center-landing/frequently-asked-questions/fuliza-m-pesa | last updated 19 May 2025 | daily fee 0 / 2.50 / 5.00 / 18 / 20 / 25 by band; first 3 days free for 101–1,000; effective 1 Oct 2022; existing balances on the old price until cleared |
| Press release, https://www.safaricom.co.ke/media-center-landing/press-releases/safaricom-ncba-and-kcb-restructure-fuliza-with-free-daily-fees | 28 Sep 2022 | same table; access fee unchanged at 1%; effective 1 Oct 2022 |
| Fuliza page, https://www.safaricom.co.ke/main-m-pesa/m-pesa-services/credit-and-savings/fuliza-mobile | undated | 1% access fee; fees with 20% excise duty, totals 3 / 6 / 21.60 / 24 / 30; no free days shown |
| Terms, https://www.safaricom.co.ke/media-center-landing/terms-and-conditions/fuliza-m-pesa-terms-conditions | last updated 2 Aug 2023 | daily fee at most 30 a day |

Version 1 (the old 1% figures) stays in the table, marked unverified, and explains no charge.

### 4a. Fuliza readings the agent made (need owner confirmation)

| Reading | Why it was needed |
|---|---|
| A balance above 100.00 (for example 100.50) counts as the 101–500 band | Safaricom's bands are whole shillings |
| Free days start the day after the draw | The pages do not say which day is day 1 |
| No daily charge is modelled above 70,000 owed | The last band ends at 70,000 |
| The 1.083% interest figure is not modelled | Only the published daily fees and the 1% access fee are used |

---

## 5. Schema and migrations

| Version | Commit | Adds | Data step |
|---|---|---|---|
| v100 | (baseline) | — | — |
| v101 | `5f92763` | `savings_readings.gap_is_interest` nullable (rebuild that copies every row as stored); `loan_payments.transaction_id`; `quick_records.lent_loan_id` (empty); `recurring.colour`, `hour_entries.colour`; empty `money_allocations`, `pending_settlements`, `balance_observations`, `reconciliation_items`; write rules by trigger on new writes (journal entries never edited except the keeper's `account_id`; one live reversal per invoice payment and per client credit; transfer pairs symmetric) | Backfills `loan_payments.transaction_id` only where exactly one transaction on the same loan, amount and local day fits, and it fits no other hand record |
| v102, group D6 | `44c2d6a` | — | Each live withholding entry still debiting Tax is reversed and posted again as Dr Withholding tax credit, both dated in the open month. `books.withheldBookedAsTaxThrough` stays in `app_settings`, unread |
| v102, group D4 | `6542cf3` | `dated_rates` (exact integer ratios, kinds `day` and `latest`), `own_rates`, `own_move_answers`, `carried_arrears` (`frozen_minor`, `left_minor`), `kept_aside_goals`, `dismissed_matches` | Copies the settings JSON and `rate_snapshots` into the tables |
| v102, group D5 | `4f7fa8a` | — | One `reconciliation_items` row (`savings_pocket`) per savings gap: opening, interest, correction, or open while unanswered. No posting moves |
| v103, group D2 | `e572149`, `5a06598`, `249e905` | `JournalSource.loanOpening`, `JournalSource.loanCorrection`; v103 triggers incl. `balance_observations_transaction_gone` | Each hand repayment becomes a `money_allocations` row (`loan_payment`), on its transaction or on `outside:loan_payment:<id>`. Loans open in the journal. Stated balances become `balance_observations` (`lender`/`message`). A gap between the lender's figure and the journal is one open `reconciliation_items` row per debt. **Screens show the lender's stated balance, as v102 did** (owner decision 24 Dec 2026); "Repaid outside messages?" Yes posts one `loanCorrection` in the open period, No marks it disputed |
| v103, group D3 | `fbd95cf` | insert/update/delete triggers per claim table; `invoice_payments_kind_set`, `invoice_payments_kind_kept` | Claims from `sale_payments`, `quick_records`, `invoice_payments`, `client_receipts` allocated row by row into `money_allocations`; `kind IS NULL` → `'payment'`. `on_sale` written, no longer read. Totals unchanged |
| v103, group D1 | `56908ab` | `evidence` (kinds `set_aside`, `moved`, `tombstone`, `deleted`, `declined_pair`; unique key; 4 indexes) | Every row of the five old tables copied in and kept in step by triggers (dual-write). Every reader reads `evidence`. No separate `pair_evidence`: proven pairs stay in `transfer_evidence` (v100) |
| v103, group D8 (partial) | `22c46ac` | triggers `transactions_checkpoint_observe`, `transactions_checkpoint_update` | `balance_after_minor` and `claimed_balance_minor` copied into `balance_observations` (`message`, `typed`). Activity stops reading `transactions.goal_id`. Readers of the checkpoint columns not switched (see §8) |
| group D7 | `bcba19b` | none (no schema change) | Marks `parser_packs`, `share_seen`, `credit_notes`, `credit_note_lines` retiring; removes the last `share_seen` write |

**Nothing is dropped.** Old tables, columns and settings stay readable and in the restore path. **Retirement:** each old place goes only after two releases with no reads.

**Dual-written for one release** (so a file taken back to v101 reads what it always read): `rate_snapshots`, `currency.rates`, `currency.settings` (own rates), `ledger.ownMoveAnswers`, `plan.carried_arrears`, `goals.keptAside`, `plan.notSamePayment`, `debts.notSameRepayment`.

**Tests per group:**

| Group | Backup | Replay (expected difference) | Rollback | Idempotency | Downgrade fixture |
|---|---|---|---|---|---|
| v101 | `migration_verification_test` "an encrypted backup made before the upgrade" (from v1, 50, 79, 86 to v102) | `links_and_foundations_schema_test` "a version-100 file keeps every savings answer exactly as stored …"; backfill cases (same day, lent, interest, ambiguous, across midnight) | "a failing step 101 rolls back whole: version 100, nothing changed, then upgrades"; `migration_verification_test` failing at 100/101, killed at (99→101) | "running the step again changes nothing" | `test/data/old_schema.dart` |
| D6 | as above | `phase_d_withholding_test` "11,500 withheld in a closed October: October unchanged …"; "withholding already posted as a credit is left as it is" | "a step that fails leaves the file at version 101, unchanged; a run after succeeds"; `migration_verification_test` failing at 102, killed at (101→102) | "running it again adds nothing (idempotent)" | `test/data/phase_d_schema.dart` |
| D4 | as above | `phase_d_settings_test` "a version-101 file: every money fact is in its table … converts exactly as before" (USD 100 on 17 Nov = KES 12,800; none expected) | "a step that fails part way leaves the file at version 101 with nothing copied; a run after succeeds" | "running the step again adds nothing (idempotent)" | "the downgrade fixture takes away exactly what D4 made" |
| D5 | as above | `phase_d_savings_test` "a version-101 file gets the items; every figure is as before (expected difference: none)" | "a step that fails part way leaves the file at version 101; a run after succeeds" | "running the step again changes nothing (idempotent)" | `phase_d_schema.dart` removes the items |
| D7 | — | no behaviour change | — | — | — |
| D2 | as above | `phase_d_loan_gap_test` (v102 file: SACCO says 12,000, records 17,500, November closed): 12,000 on Debts, Goals, Ask and the query layer; one open item; Yes → journal 12,000, correction dated 15 Dec; No → disputed, nothing posted. `phase_d_loans_test` (7 tests) | in `phase_d_loans_test` | in `phase_d_loans_test` | `v103Downgrades` |
| D3 | as above | `phase_d_claims_test` (6 tests; expected difference: none) | yes | yes | `v103Downgrades` |
| D1 | as above | `phase_d_evidence_test`: deleted, moved (key and other space) and declined pair taken to v102 and upgraded; evidence identical, rescan adds 0, declined pair not paired again | yes | yes | `v103Downgrades` |
| D8 | as above | `phase_d_observations_test`: observations identical, journal balances unchanged | yes | yes | `v103Downgrades` |

The backup cases start from v1, 50, 79 and 86. No backup case starts from v100 or v101.

---

## 6. Architecture

### 6.1 One query layer (`LedgerQueries`, doc 20 §7)

`FinancialScope` (`lib/src/domain/ledger/financial_scope.dart`) names one space, a period of Nairobi days, a currency, the accounts, the basis, a reconciliation filter and an instant. `LedgerQueries` (`lib/src/domain/ledger/ledger_queries.dart`) reads every figure from one journal snapshot per generation (`journalSnapshotAtGenerationProvider`), adjustment entries included. Each result carries its generation and an `incomplete` list. A filter picks postings and never changes the rules. It is not a second engine: totals are `LedgerTotals` on posted parts plus `JournalBalances.adjustmentsIn`.

| Switched to the layer | Commit |
|---|---|
| Journal read keeps adjustment entries | `019540d` |
| Home money in and out | `217466b` |
| Activity week and day totals | `63c7164` |
| `readLedgerQueries` / `readBudgetActuals` for providers and jobs | `704c284` |
| Insights month and window totals | `45bb668` (money in and Fuliza from the journal: `72dee99`) |
| Plan, budget alerts (one budget-actuals read) | `a220067` |
| Health | `c083d0e` |
| Ask totals with nothing named | `ea6a5ae` |
| Goals net worth | `226e497` |
| Books, Tax, business profit and report (journal snapshot) | `4e7101b` |
| Exports' category and tag totals (journal snapshot) | `6345fe5` |
| Agreement matrix over one month (Home, Activity, Insights, Plan, alert, Ask, Debts, Goals, Books, exports, Health) | `dad6d65` |
| Your year (#664) | `3140d32` |

| Still on an older path | Why |
|---|---|
| Debts per-loan balances; debts and lending in net worth (`LoanRegisters`) | Loans do not post per loan yet. Moves with group D2 (owner decision). Totals agree |
| Bill reminders: which bills are due | Entries and marked-paid bills (`8d2ae46`). Syncing the journal on each reminder sync wrote a second settings row. Budget alerts read the layer |
| Insights charts, breakdowns and patterns | Read entries (`categoryEntries`) by their posted parts |
| Export tables | Sum entries by posted parts; totals read the snapshot |
| Ask named totals | Sum their entries, by design |
| Safe to spend | Formula and inputs unchanged (E9) |
| Firefly export, share sync | Not touched (doc 20 decision 10) |

### 6.2 Page reads no longer write (`LedgerJobs`, DB-17)

`lib/src/features/ledger/application/ledger_jobs.dart` runs every write a provider used to make while building. Jobs run when a space opens, after messages are read, and after each change to the money tables (debounced), never inside a build. They run one at a time and are idempotent. A run that wrote something runs once more; a job that keeps writing is stopped after a few runs; one failing job leaves the others to run.

- **On open:** pairing own transfers; noting the space kind; the tax upgrade.
- **On change:** matching bills marked paid; closing finished months (with carried arrears); matching invoices; matching sales; filing pay from a business; recording leakage; keeping today's daily amount (Personal).
- **Retry after a failure** (`921ec54`): after 2 s, doubling each time, five times at most, then the next change.
- The journal's sync on read stays: it is a rebuildable cache.

### 6.3 Financial tables registry (DB-11–DB-13)

`lib/src/data/database/financial_tables.dart` puts every table in one of three groups, each with a reason: what the journal posts from, what money views read besides, and what no money view reads. `ledgerTableUpdates`, `ledgerChangesProvider`, the journal generation and `JournalKeeper.start` all read it. A test checks that every table is listed once and that no left-out table holds an amount. The v101 foundation tables (`3c9e6b9`) and the v102 group D4 tables are registered.

### 6.4 Space-switch lock

- **`1ce16ea`:** switching away from a space could leave its connection finishing a journal sync while a second connection opened the same file. This SQLite answers `SQLITE_BUSY` at once, so it failed with "database is locked" about 1 run in 3 to 6. `DatabaseFileLock` now notes the connections being left (`leaving`/`untilLeft`). A new connection waits for them in `beforeOpen`. A close waits for writes under way (`working`); each ledger job is noted there.
- **`921ec54`:** a job that failed on a locked database now runs again without waiting for a change.
- **Test:** `space_left_connection_test`, plus `DatabaseFileLock` unit tests.

---

## 7. UI delivered

All screens use existing components and palette colours. Classic is the default, Glass optional. No new colours.

| Item | Commit | Test |
|---|---|---|
| Personal's Add button at the centre of the tab bar (Home, Activity \| Add \| Plan, Goals, Insights). Businesses keep it on the right | `a645627` | `test/routing/personal_add_centre_test.dart` (Classic, Glass, iPhone, larger text) |
| Screen readers can open the tabs and the Add menu | `37a87b9`, `c18f77f` | `personal_add_centre_test` "a screen reader can open a tab and the Add menu", "screen readers meet Add between Activity and Plan" |
| Bill colour on the Plan bills calendar (Default and six palette colours) | `a2f54b6`, `e93a4f9` | `test/features/plan/bill_colour_test.dart`, `test/data/calendar_colour_test.dart` |
| Work entry colour on the Work calendar (Default is the client's colour, then five more) | `a2f54b6`, `8b762a6` | `test/features/consulting/entry_colour_test.dart` |
| Same payment? under a marked bill: only "Yes, same" and "No" while open | `2503b6d`, `5965227` | `test/features/plan/same_payment_row_test.dart` |
| Same repayment? on the loan screen: Link / Not the same | `b3e2765` | `test/features/debts/same_repayment_card_test.dart` |
| Not yet sorted's All chip counts open Ask first questions | `9b83d52` | `test/features/review/ask_first_count_test.dart` "the KCB card pair is one question: All 1" |
| Was the +X interest? on a savings pocket | `adbf731` | `test/widget/savings_test.dart` |
| "+5,000 on its way" under a Balances row | `c9a6c11` | `bank_balances_screens_test` |
| The owner's 23 Dec screens join the accessibility check | `10e52be` | `test/screenshots/owner_decisions_screens_test.dart` |

---

## 8. Known limitations and open items

| Item | Detail |
|---|---|
| D2 lender says more than records | The gap stays an open item; no question is shown ("Add interest" explains it today). Needs an owner decision |
| D2 leftovers | Per-loan account keys, an Outside the app contra account for hand repayments, D4's "post only the unallocated remainder" rule. Fuliza, supplier debts, customer credits and Business-space loans still read the register; other-currency lines are left out |
| D8 not done | Imports' gap cannot be recomputed (statement lines are not kept; labelled "as at import"). DailyAmounts stays a snapshot (recomputing would change past verdicts and Safe to spend). SACCO shares as dated observations wait (needs a `balance_observations` rebuild; owner: later). Checkpoint readers (journal, balance check) still read the columns. Identity columns not copied into `evidence`. `transactions.goal_id` still read by the space-leak repair |
| Ledger-change stream during the currency settle | An update can be dropped while the currency settings settle |
| Unlistened provider reads | A provider read that nothing listens to can hang |
| Concurrent non-open space connections | Concurrent connections to spaces other than the open one are not serialised |
| Business sales have no customer field | A sale names a customer only through its credit part. A sale with no credit part matches only by a code in its note (DB-19) |
| Personal Pay yourself | Personal's Pay yourself has no suggestion UI |
| DB-33 with several loans | A Got paid that names no loan, from a customer with several, comes off the oldest first. It needs a loan picker |
| Foreign-currency withholding | Withholding in another currency is not in the KES Tax figure (`50169d3` lists consulting withholding in the figures' currency) |
| Stock disagreement flag | `Item.valueDisagrees` has no UI |
| T3-L3 / T3-W3 repros | `test_audit/db_biz_legacy_view_test.dart` T3-L3 expects one payment on the invoice; the fix leaves consulting invoices to consulting (0 payments, still owed 100,000). `test_audit/db_biz_withholding_test.dart` T3-W3 expects invoice two relieved; the fix relieves nothing when no debt is named. Both fail at `c8d7b12` (run for this document). The repros need their expectations set to the chosen behaviour, or the behaviour needs an owner decision |
| Waiting-card wording (DB-19) | The suggestion line in the waiting sheet needs a shorter line and owner review |
| Ledger total vs in − out | With an unexplained Fuliza gap in Not yet sorted, a ledger total no longer equals money in minus money out |
| `test_audit` P3b, P4, P5 | Property failures in `journal_property_test` (P3b, P4) and `d_fuliza_property_test` (P4, P5) existed before this branch |
| C7 | `c7_rate_micros_drift_test` still fails: postings convert with rounded `rate_micros` (§2.2) |
| DB-22 bill reminders | Which bills are due is read from entries, not the journal (§6.1) |
| DB-25 postings | Savings interest and correction postings are not yet on the reconciliation items |
| DB-40 | Retiring tables are not dropped. `position()` and `journal()` stay while about 20 audit-test call sites use them |
| DB-35 cache | `stock_milli` and `average_cost_minor` writes stay: a sale's cost comes from the running average |
| DB-8 | Profit on farm, rental and household spaces waits on doc 20 decision 6 |
| DB-10, DB-36 | Rows that already break a write rule stay and are listed by `integrityViolations`. Nothing repairs them |
| Settings retirement | Dual-written settings, `rate_snapshots` and `books.withheldBookedAsTaxThrough` retire after two releases with no reads |
| Backup from v100/v101 | No backup-restore test starts from v100 or v101 |
| One-off reposts after upgrade | Linked receipts (`f7c3957`), accounts with exchanges or payments abroad (`aea2afb`) and unconfirmed legacy guesses (`f29223f`) repost once by reversal and a new entry. No record is rewritten |
| Figures that change for existing users | C1 legacy guesses count as two transactions; C4 Balances total leaves out money on its way; DB-16 Activity's week with no account picked includes interest a lender added (1,000 → 3,000 in its test); D2/D8 v2 explains charges from 1 Oct 2022; D9 owed stays until proof; E1 new savings rises are not income until confirmed |

---

## 9. Verification

| Check | Result | Where |
|---|---|---|
| Full suite | 6,308 passed, 343 skipped, 0 failed | `33b1445` |
| `flutter analyze --no-pub lib test test_audit` | No issues found | `33b1445` |
| Accessibility (`tool/accessibility.sh`) | 3,081 passed; contrast 1,348 / 1,348 | `fic-ui2`. **Must be re-run on the final head** |
| `test_audit/db_biz_withholding_test.dart`, `db_biz_legacy_view_test.dart` | 5 passed, 2 failed (T3-L3, T3-W3; §8) | `c8d7b12`, run for this document |
| `test_audit/c7_rate_micros_drift_test.dart` | 2 failed (C7a, C7b; §2.2) | `c8d7b12`, run for this document |
