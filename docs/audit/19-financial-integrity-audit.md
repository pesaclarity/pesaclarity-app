# 19 — Financial integrity, ledger and reconciliation audit

Date: 2026-12-20. Branch `ledger-phase-1` at `f56d9da`. No changes were made to `lib/`; this document presents findings only. No fix goes in until the owner has reviewed it.

**Principle under test:** money is accounted for deterministically. A difference must never become a fee, income, interest, a loan repayment, a transfer or a missing transaction just because that label closes a gap.

**Verdict:** the principle is **broken in every money area**. When the data is complete and in order, the books are sound: entries balance, the journal ends on the bank's own figure, proven transfers cancel and Fuliza walks correctly. When data is missing, late, out of order or ambiguous, the app routinely picks whichever classification makes the numbers agree, and posts it as fact.

| | Count |
|---|---|
| Confirmed defects (unique) | **62**: 3 critical, 18 high, 3 medium-high, 28 medium, 10 low |
| Failing repro tests (each asserts the correct result) | **103**, in `test_audit/` (15 control tests pass) |
| Hypotheses (not confirmed) | 41 |
| Earlier audit findings found still present | 13 (AR-06, LG-02, LG-08, LG-09, LG-10/PF-07, LG-12, PF-04, PF-06, PF-11, PF-12, PF-13, TX-12, PF-10 for Fuliza) |

Detailed findings per area, with every file:line, example, root cause, fix, migration note, hypothesis and prior-finding status:

- [A — ingestion, identity, dedupe](integrity/A-ingestion.md)
- [B — journal, openings, reconciliation](integrity/B-journal.md)
- [C — transfers, transit, FX, spaces](integrity/C-transfers.md)
- [D — Fuliza, loans, debts](integrity/D-fuliza-loans.md)
- [E — savings, investments, reported figures](integrity/E-savings-reports.md)

---

## 1. Method

- Five independent reviewers each traced one area from the code and from scratch. The existing audit docs (00–18) were read, but none of their claims were taken on trust.
- Every confirmed defect has either a test that asserts the **correct** result and fails, or (for E13 and B13 only) an exact code path with a worked example.
- Each test checks the app against an expected position that the test **computes independently**, not against the app's own functions. The property tests generate random histories (300–500 seeds), keep their own true ledger, and derive reported balances from that ledger.
- Synthetic data only.
- The critical and headline defects were spot-checked by hand against the code: A2, B2, B4, C2, D3, E1.
- Run the repros with `flutter test --no-pub test_audit/`. They live outside `test/`, so CI does not run them. Each moves into `test/` as a regression test once its fix lands.

## 2. The owner's known weaknesses — verdicts

| Lead | Verdict | Defect |
|---|---|---|
| `openGaps()` nets opposing differences | **Confirmed**. It also counts confirmed corrections as open. | B1 |
| First reported balance sets the opening retroactively | **Confirmed**, even when the person typed the opening. Seen in 101 of 300 random histories. | B2 |
| Savings: unexplained positive difference becomes interest income | **Confirmed, critical.** Fully automatic for M-Shwari when one SMS is missed. | E1, E2 |
| Pending incoming transfers count in displayed balances | **Confirmed.** They survive a reversal and never expire; they count in On hand but are missing from net worth. | C3, C4 |
| Own transfers inferred from amount and time before confirmation | **Confirmed.** 500 of 500 random unrelated pairs were paired. | C1, C8 |
| Transfer amount differences classified as fees | **Confirmed.** A printed fee is also counted twice. | C2 |
| `statement_dedupe.dart` suppresses genuine transactions | **Partly.** The matcher is one-to-one and correct. The suppression happens afterwards in `addNew` for lines with no reference (A1). Greedy matching is a latent issue (A3). | A1, A3 |
| Exceptions older than 90 days disappear | **Confirmed.** The account then reads "matches". | B4 |
| Balance-check tolerance disagrees with postings | **Confirmed.** | B3 |
| Fuliza: history, accrual, auto repayment, fee model, timestamps | **Confirmed** (D1–D8). The fee model itself is **unverified**: no official tariff is in the repo (D-H1). | D1–D8 |

## 3. Root causes (what the 62 defects have in common)

1. **Classification to close a gap.** Leftover amounts are plugged into whichever account balances the entry: Fees (C2), Fuliza charges (D1, D2, D7), Interest income (E1, E2) or Opening balances (B2). There is no "unexplained" outcome on these paths.
2. **Resemblance treated as identity.** Amount, time window, tolerance or "same bank" decide that two records are one (A4, A6, A12, D3, D4), or that two movements are one transfer (C1, C8, C10). Receipt codes exist but are not used where they would settle the question (D3: the draw and its payment share one code).
3. **No evidence status.** A guessed pair, a proven pair and a person-confirmed pair are stored in the same field (`transfer_pair_id`), and an inferred posting looks the same as a verified one. Nothing downstream can tell them apart (C1, D8, B8).
4. **Several sources of truth for one figure.**
   - Three Fuliza engines (D5–D7).
   - Three "On hand" calculations (E13).
   - Net worth built from three registers instead of the journal (E8, D11, D14).
   - Two definitions of a gap (B3).
   - Two period models (B5).
   - Four dedupe mechanisms (A).
5. **Summing instead of itemising.** Suspense is read as one balance, so items net to zero (B1). Opposing pocket gaps create income (E1).
6. **History changed without a trail.** Undo, auto-repairs and interest settlement hard-delete or update rows in place (B7, B11, E1, E5).
7. **Display rules feeding accounting results.** A 90-day window hides open items (B4); the "Track Fuliza" switch hides a liability (D12); a tolerance hides postings (B3).
8. **Currency boundary ignored.** On hand, net worth and debts add minor units of different currencies (E3, E4, E12). FX rates are stored lossily (C7, LG-09).

## 4. Confirmed defect register

Severity reflects the money at stake and how silently it happens. "Stored" means the defect has already written wrong data rows. "Derived" means a re-post or re-read corrects it.

### Critical

| ID | Defect | Location (`lib/src/…`) | Repro | Effect |
|---|---|---|---|---|
| A2 | An SMS read after its statement line is stored a second time | `data/repositories/message_twins_store.dart:19-31`, `transactions_repository.dart:229` | `statement_dedupe_audit_test` | Balances 8,000 vs statement 9,000; income and spending doubled. Stored. |
| D3 | A Fuliza draw is matched to its payment by a 10-minute window, ignoring amount, order and the shared receipt code | `domain/ledger/balances.dart:150-165, 266-276` | `d_fuliza_core_test` D3/D3b, property P3 | Fuliza owed 808 vs 404, opening −400, negative charges, check silent. Derived. |
| E1 | An unexplained rise in a savings balance becomes interest income; automatic for M-Shwari readings from SMS | `domain/savings/savings_pockets.dart:18, 112-193`, `data/repositories/savings_links.dart:1024-1070, 1220-1300` | `e1_*` (6 tests) | One missed 2,000 deposit SMS adds 2,000 income; interest is later rewritten in place. Stored. |

### High

| ID | Defect | Location | Repro | Effect |
|---|---|---|---|---|
| A1 | Statement lines with no reference share a key; the second genuine line is dropped and reported as a duplicate | `transactions_repository.dart:215-240`; ujumbe `parser.dart:203-214` | `statement_dedupe_audit_test` | Two KES 30 charges become one; two reversals leave +400 missing. Stored (lost). |
| A4 | Two payments with the same amount in the same minute and no reference are merged | `transactions_repository.dart:229-240` | `sms_identity_audit_test` | Second card payment vanishes. Stored. |
| A6 | An "alert" twin merges into an unrelated payment of the same amount within 15 min; counterparty not compared | `domain/ledger/message_twins.dart:155-163` | `sms_identity_audit_test` | Co-op card payment absorbed into a paybill. Stored. |
| B2 | First reported balance replaces a known (typed/statement/bank) opening | `domain/books/journal.dart:249-256`, `domain/ledger/balance_check.dart:235` | `journal_domain_test`, P2 101/300 | Missing history hidden in Opening balances; no gap shown. Derived. |
| B4 | Open differences older than 90 days are dropped; the account shows "matches" | `features/balances/application/balances_providers.dart:323-342` | `reconciliation_repo_test` | Journal holds −5,000 unsorted; UI says matches. Derived. |
| B5 | Closed-month totals change after an edit (journal post-forward works; period totals don't) | `domain/books/journal_balances.dart:145-157` | `reconciliation_repo_test` | Closed October spending 2,500 → 3,000. Derived. |
| C1 | Amount/time guesses are written as own transfers before the person confirms | `domain/ledger/own_transfers.dart:443-497`, `transactions_repository.dart:787-883` | `c1_*`, property 500/500 | Spending and income hidden, fees invented. Stored. |
| C2 | Difference between paired amounts booked as Fees; printed fee counted twice (B6 is the same) | `domain/books/journal.dart:356-369`, `own_transfers.dart:76-82, 114-148` | `c2_*`, `journal_domain_test` B6 | KES 150 / 400 fees invented; 30 printed → 60 booked. Derived. |
| C3 | "Waiting for the bank" survives a reversal and never expires | `domain/ledger/bank_balances.dart:155-175` | `c3_*` | On hand 31,000 vs 21,000. Derived. |
| C4 | Money in transit counts in On hand but not in net worth | `domain/ledger/on_hand.dart:57-61`, `domain/goals/net_worth.dart:41-45` | `c4_*`, `c3_*` C3c | Net worth shows a 10,000 "loss"; On hand overstated. Derived. |
| C8 | Cross-currency pairs form on rate, time and "same bank", are never asked about, and post Exchange cost | `domain/ledger/cross_currency_transfers.dart:237-294`, `data/repositories/own_moves.dart:116,168` | `c8_*` | 13,000 spending and USD 97 income hidden; 390 exchange cost invented. Stored. |
| D1 | Fuliza owed from before the records (or beyond what is known) posted as charges | `domain/books/journal.dart:292, 378-394`, `domain/ledger/fuliza.dart:104-114` | D1/D1b/D1c | A 1,000 repayment becomes a 1,000 charge. Derived. |
| D2 | Unexplained shortfalls become "daily charges" via the 1%/day allowance; total jumps unbounded | `balances.dart:256-265`, `domain/ledger/fuliza_debt.dart:115-127, 220-224` | D2/D2b | 303 charges invented with a 1,687 gap still open; missed draw → 516 charges. Derived. |
| D11 | Fuliza registered under Debts is subtracted twice from net worth | `features/goals/application/goals_overview_provider.dart:56-72`, `net_worth.dart:42-60` | `d_debts_test` | −2,020 vs −1,010. Stored (user debt row). |
| D12 | Fuliza owed hidden from net worth/On hand when "Track Fuliza" is off or no Fuliza SMS is stored | `data/repositories/journal_repository.dart:1452`, `fuliza_tracking.dart:26-33` | `d_loans_test` | Liability of 1,010 vanishes. Derived. |
| E2 | Investment rise is income, fall is a neutral correction | `savings_pockets.dart:176-193` | `e2_*` | Up 3,000 and back leaves 3,000 income. Stored. |
| E3 | On hand / Safe to spend cap / Until next money add different currencies raw | `domain/ledger/on_hand.dart:40-61` | `e3_*` | KES 5,000 + USD 1,000 = "KES 6,000". Derived. |
| E8 | Net worth is not the journal's balance sheet (prior PF-04) | `domain/goals/net_worth.dart:28-67` | `e8_*` | Saving 10,000 lowers net worth; unregistered 15,000 loan raises it. Derived. |

### Medium-high and medium

| ID | Defect | Location | Repro |
|---|---|---|---|
| C5 | **My "It went to <account>" fix** offers income filed as Salary as an exact explanation | `domain/ledger/balance_check.dart:381-400`, `domain/ledger/gap_leads.dart:79-85` | `c5_*` |
| C10 | A reversed payment pairs with a later unrelated credit; transit −10,000 forever | `own_transfers.dart:152-162` | `c10_*` |
| D4 | A real new draw within 30 min of a repayment is ignored | `balances.dart:217-229` | D4 |
| A5 | Identical-text deposits minutes apart become one (no platform SMS id) | `domain/ledger/message_identity.dart:21-29` | `sms_identity_audit_test` |
| A7 | Manual entry, then its SMS or statement line, counted twice | `features/activity/data/hand_entries.dart:33`, `data/repositories/manual_records.dart:6-35` | `reversal_manual_audit_test` |
| A8 | Several reversals pair with one payment; extra inflow hidden | `transactions_repository.dart:617-651` | same |
| A10 | Reversal with no original makes spending negative | `domain/ledger/ledger_role.dart:161-162, 237` | same |
| A12 | USD card payment merged with unrelated KES payment within 10%; rate invented | `message_twins_store.dart:334-388`, `message_twins.dart:224` | `card_twin_audit_test` |
| A13 | A deleted transaction comes back on rescan | `data/repositories/message_reads_repository.dart:40-47` | `deleted_rescan_audit_test` |
| B1 | `openGaps()` nets opposing differences, counts confirmed corrections (LG-02) | `data/repositories/journal_repository.dart:912-926` | `reconciliation_repo_test` |
| B3 | Check tolerance (1 unit) vs journal (any amount) | `balance_check.dart:195, 237`, `journal.dart:304` | `journal_domain_test`, P4 64/300 |
| B7 | Undo of a correction hard-deletes; corrections carry no reason or link | `data/repositories/balances_repository.dart:157-207` | `reconciliation_repo_test` |
| B8 | **My one-tap "Cash withdrawal"**: only evidence is a KES 50 multiple; adds unverifiable cash | `gap_leads.dart:101, 205-210`, `balance_actions.dart:182-224` | `reconciliation_repo_test` |
| B10 | A coincidental arithmetic hint marks a 10,000 gap "explained" | `domain/home/home_health.dart:43-46` | `explanations_test` |
| B11 | Automatic repairs hard-delete transactions with no trail | `data/repositories/balances_repair.dart:496-514` | `explanations_test` |
| B12 | "It went to Fuliza" lead is exact on size alone | `gap_leads.dart:56-65, 186-200` | `explanations_test` |
| C6 | Matching by hand remembers "Yes" for a third-party sender; Undo keeps it (reached from my own-move fix) | `transactions_repository.dart:898-907` | `c6_*` |
| C7 | FX rate stored as rounded micros in the low direction; 5.20 drift per USD 1,000 | `message_twins_store.dart:416,430`, `transactions_repository.dart:767-775` | `c7_*` |
| D5 | Message-only Fuliza views ignore automatic repayments | `domain/debts/fuliza_tracker.dart:38-71`, `domain/ledger/ledger_totals.dart:161,192` | D5 |
| D6 | Several Fuliza charge figures for one month | `journal.dart:292`, `fuliza_debt.dart:284-293` | D6 |
| D7 | Hand-added repayment beyond owed: journal books the excess as charges | `journal.dart:378-394` | D7 |
| D9 | Hand + message loan repayment both reduce the debt | `data/repositories/debts_repository.dart:272-289, 511-549` | `d_debts_test` |
| D13 | Bank-credited loan in a business space counts as income (PF-01 residual) | `ledger_role.dart:183-205` | `d_loans_test` |
| D14 | Journal Borrowed has no opening for pre-record loans; goes negative | `domain/books/adjustment_postings.dart:99-121` | `d_loans_test` |
| D15 | Interest proven by consecutive lender balances never recognised | `data/repositories/message_links.dart:174-222` | `d_loans_test` |
| E4 | Net worth: unknown opening = 0, other currencies dropped (PF-06, PF-07) | `net_worth.dart:41-57` | `e4_*` |
| E5 | Editing SACCO shares moves the opening; contribution counted twice | `data/repositories/sacco_repository.dart:76-90` | `e5_*` |
| E6 | Money back from outside savings never leaves the Savings asset | `domain/books/books.dart:504-505, 534-540` | `e6_e7_*` |
| E7 | Tax refund filed under Tax counts as income | `ledger_role.dart:203-206` | `e6_e7_*` |
| E12 | Debts in other currencies summed as shillings (PF-13) | `domain/goals/debt_progress.dart:47-48` | `e12_*` |
| E13 | Three different On hand figures at the same moment (untracked lines, other-space money, stale reads) | `balances_providers.dart:434-460`, `features/home/application/safe_to_spend_provider.dart:65-98`, `features/income/application/income_providers.dart:336-396` | code path |

### Low

| ID | Defect | Location |
|---|---|---|
| A3 | Greedy statement matching (latent; no shipped pack triggers it) | `domain/statements/statement_dedupe.dart:92-112` |
| A9 | Reversed payment's fee drops out of year money-out | `ledger_role.dart:97-125` |
| A11 | Own transfer fee drops out of year money-out | `ledger_role.dart:97-125` |
| A14 | Reversal pairing compares receipt codes without trim/case | `transactions_repository.dart:640-647` |
| B9 | Confirmed gap not linked to the correction that authorised it | `journal.dart:304-322` |
| B13 | `reconciliation_exceptions` keyed by time window; orphans on insert | `data/repositories/ledger_controls_repository.dart:16-74` |
| D8 | Inferred Fuliza draw posted as fact with a hard-coded 1% fee, never unwound (high in principle) | `fuliza_debt.dart:182-203` |
| D10 | Debt overpayment floored at 0 (PF-11) | `debts_repository.dart:591` |
| E9 | Plan and Home disagree on a budget's remainder by the fee | `domain/budget/safe_to_spend.dart:232-237`, `domain/plan/month_plan.dart:411-447` |
| E10 | Rows hidden from totals still count in Your year | `ledger_role.dart:97-103` |

### Defects I introduced this session

Three of my own one-tap balance-check fixes (commits 1e560d2, ddd17a7) break the principle. They need a tap and they have Undo, but each one presents a guess as an explanation:

- **B8 — Cash withdrawal:** its only evidence is a round amount. **Recommendation:** remove the automatic offer. Keep "Cash withdrawal" as a kind the person chooses in Add missing, and mark those rows as inferred and linked to the gap.
- **C5 — It went to <account>:** **Recommendation:** offer only rows that are uncategorised or filed as a transfer and not yet paired. Make the lead a question, not marked exact.
- **C6 — remembered "Yes":** **Recommendation:** stop remembering sender answers from a hand match, and make Undo restore the earlier answers.

## 5. Invariants (acceptance gates)

Each becomes an executable check in the test suite and, where cheap, an in-app data-health check. The status column records whether it holds today.

| # | Invariant | Today |
|---|---|---|
| I1 | Opening + inflows − outflows − charges = closing, per account, to the minor unit | Holds for complete data; broken by A1, A2, A4, D3 |
| I2 | Every journal entry balances exactly per currency | **Holds** |
| I3 | Integer minor units; exact FX (no float, no lossy stored rate) | Broken: C7, LG-09 |
| I4 | A known opening (typed, statement, bank) is never altered | Broken: B2, E5 |
| I5 | Own transfers create no income, expense or fee beyond printed fees | Broken: C1, C2, C8, C10 |
| I6 | Loan disbursement raises a liability, never income | Broken: D13 (business), E8/PF-04 |
| I7 | Principal repayment reduces the liability; interest/fees recognised once, from evidence | Broken: D1, D2, D7, D9, D15 |
| I8 | Savings contributions/withdrawals are not spending/income; returns only from evidence | Broken: E1, E2, E6 |
| I9 | Pending money is never available funds; it stays in net position | Broken: C3, C4 |
| I10 | Re-import / rescan / read-again never adds or resurrects | Broken: A2, A13; holds for plain rescans |
| I11 | Every unexplained difference is its own item until resolved; no netting, no ageing out | Broken: B1, B4, B13, E1 |
| I12 | Presentation thresholds and switches never change accounting results | Broken: B3, B4, D12 |
| I13 | No classification is chosen solely because it closes a gap | Broken: B2, B8, B12, C2, C5, D1, D2, D7, E1 |
| I14 | One figure, one source: On hand, Fuliza owed, net worth and period totals agree across screens | Broken: B5, D5, D6, E9, E13 |
| I15 | Net worth = Σ journal assets − Σ journal liabilities, converted with a dated rate or flagged incomplete | Broken: C4, D11, D12, E3, E4, E8, E12 |
| I16 | Every change to stored history has a trail (who, when, why, before/after) and can be undone | Broken: B7, B11, E1, E5 |

## 6. Proposed model and architecture

### 6.1 Evidence status on every posting

Each transaction, pair, Fuliza event, savings outcome and correction carries one of these statuses:

| State | Meaning | Posting | Who moves it |
|---|---|---|---|
| `verified` | A primary source states it: receipt code, statement line, printed total, the same message's balance arithmetic | normal | system |
| `inferredSupported` | Two or more independent facts agree (e.g. a payment beyond the wallet ⇒ a Fuliza draw) | normal, flagged as inferred, unwound when contradicted | system; the person can reject |
| `ambiguous` | Candidates exist (size match, time window, round amount) | stays in Not yet sorted or transit; candidates are listed | person only |
| `pendingSettlement` | Money has left one account and not yet been seen on the other | Money in transit; **not** available; **in** net position; expires into a question | system |
| `unexplained` | Reported balance ≠ records | one Not yet sorted item per checkpoint segment | person |
| `authorisedCorrection` | The person accepted a figure | Balance corrections, with reason, time, link to the item and the original values | person; Undo keeps the trail |

**Rule:** only `verified`, `inferredSupported` and `authorisedCorrection` can become a fee, income, interest, a repayment or a transfer.

### 6.2 Identity: one matcher, one evidence table

- **One `EvidenceMatcher`** returns `same | possibleSame(reason) | different` for any pair of records, whatever their sources.
- **Automatic merges only on deterministic keys:** the same normalised receipt + amount + direction + account, or the same platform SMS id.
- **Everything else** becomes a "possible duplicate" item; nothing is silently merged or dropped.
- **An `evidence` table** links each SMS hash, statement line and manual entry to one transaction. A merge adds evidence; a split moves it back out.
- **Tombstones** for deleted items, so a rescan never brings them back.
- **Receipts are normalised on write.**

### 6.3 Transfers and pending money

- **`pair_evidence`:** a `suggested` pair renders as two ordinary transactions with "Was this a move?". Only pairs tied by code, account number or the person post as transfers.
- **A `pending_settlement` record:** pending → settled / reversed / expired / disputed.
- **Shortfalls and rate differences** post to "unexplained transfer/exchange difference" until a printed fee or the person explains them.

### 6.4 Fuliza as compound events (one engine)

- **`FulizaEvent`:** draw, access fee, daily charge, repayment, automatic repayment, opening owed, write-off. Each event has evidence and a status.
- **A payment funded by Fuliza is one compound event,** keyed by the shared receipt code:

  ```
  Dr expense
  Cr wallet part
  Cr Fuliza owed (draw + access fee)
  Dr Fuliza charges (printed access fee)
  ```
- **Money in with an automatic repayment** is one event. Charges are recognised only when stated or exactly derived.
- **Daily charges** post on the days they accrue, bounded by a **versioned tariff with a source**. Any excess is a "missing draw" lead.
- **Opening Fuliza owed** is its own liability event, never a charge.
- **One reader:** Debts, Insights, totals and Where it went all read these events.

### 6.5 Four figures per account, kept distinct

| Figure | Definition |
|---|---|
| Ledger balance | journal money account |
| Reported balance | last checkpoint |
| Available | confirmed balance − holds − pending in; never an unused Fuliza or overdraft limit |
| Net position | Σ assets (incl. transit, Savings, Owed to you) − Σ liabilities (Fuliza owed, Borrowed per debt), converted or flagged incomplete |

**Changes this implies:**
- On hand, Until next money and the Safe to spend *input* read one `onHandAt(day)`.
- Net worth reads the journal.
- The Debts register becomes a sub-ledger of `Borrowed(debtId)`.

### 6.6 Periods and history

- **Period totals** sum only entries dated in the period, so closed months stay fixed.
- **One `reconcile()` function** serves both the balance check and the journal, with zero tolerance for printed balances.
- **Recognised income is immutable:** a later explanation posts a dated reversal with a reason.
- **Repairs** follow dry-run → diff → apply in one transaction → log → undo.

## 7. Protecting existing users: migration and replay

Most fixes are **derived**: the journal, roles and balances are recomputed from stored rows. A few touch **stored** rows: A1, A2, A4, A6, A12, A13, A14, C1, C6, C8, D9, D11, E1, E2 and E5. The plan treats the two kinds differently:

1. **Snapshot first.** Per space, record the journal fingerprint (`journal_fingerprint.dart`), every account's balance, each month's income, spending, fees, Fuliza charges, interest, Not yet sorted, Borrowed, net worth and On hand. Keep the snapshot for rollback.
2. **Repost into a shadow generation.** Never overwrite in place. Compare it with the snapshot and attribute each difference to a rule ID (e.g. "E1: 2,000 was an unseen deposit, not interest").
3. **Stored-row changes become review items,** never automatic rewrites:
   - possible duplicates (A2, A7, D9)
   - guessed pairs that become suggestions (C1, C8)
   - interest rows that become unexplained (E1)
   - SACCO openings to confirm (E5)
   - Fuliza-typed debts to remove (D11)
   - unpaired third-party "Yes" answers (C6)

   Rows the person already confirmed are kept as they are.
4. **Closed periods** receive forward adjustments with a reason. Nothing is backdated.
5. **"What changed"** shows each material change per account and month in one line, with the rule and the evidence. The money balances shown by the bank do not move; what moves is the explanation (income, spending, fees, unsorted).
6. **Idempotent and repeatable.** Each step is versioned: running it twice changes nothing, and the same inputs produce the same fingerprint.
7. **Rollback** restores the previous generation and reverses the review-item actions from their log.
8. **Unrecoverable cases** are named, not hidden:
   - A1: lines lost from past statement imports. Flag the imports whose recorded gap and counts point to a loss, and ask for a re-import.
   - A5: second messages that were never stored need a rescan with platform ids.
   - B11: past hard-deleted repairs.

**Risks:**
- Users will see income, fees and Fuliza charges fall, and Not yet sorted rise. This is correct, but it can alarm, so the "What changed" screen is essential.
- Business and tax figures for filed periods must stay at their snapshot.
- The 8 existing tests that use `openGaps(), isEmpty` as a reconciliation check have to be re-read; some may start failing legitimately.
- Test helper `test/helpers/balance_oracle.dart:41-48` shares the B2 assumption, so the current suite agrees with itself.

## 8. Prioritised implementation plan

Each step ships with its repro tests moved into `test/` and turned green. Expected values are never edited to pass. Each step is its own commit series and its own reviewable PR.

**P0 — stop inventing and double-counting money** (local fixes; no schema change unless marked)

1. **Withdraw my guess leads (B8, C5, C6, B12).** Remove the automatic cash offer; restrict and de-exact the own-move and Fuliza leads; stop remembering a third-party "Yes" from a hand match.
2. **Savings never invents income (E1, E2).**
   - Default to unknown.
   - Never infer interest from message readings or the first reading.
   - Net opposing pocket gaps first.
   - Investments: net revaluation.
3. **Fuliza draw ↔ payment by receipt code (D3, D4).** Carry `receiptNo` on `LedgerEntry`; never let money in "fund" a draw.
4. **No dedupe on empty-receipt keys (A1, A4); SMS ↔ statement both directions (A2); alert twins need a pack allow-list and agreeing counterparties (A6, A12).**
5. **Transfer shortfall → unexplained, not Fees; printed fee counted once (C2).**
6. **Pending money:** exclude reversed outflows and add an expiry (C3); transit out of available, into net worth (C4); reversed sides never pair (C10).
7. **Open items never age out (B4); known openings preserved (B2); one gap definition (B3).**
8. **Net worth:** Fuliza counted once (D11) and always (D12).
9. **Tombstones (A13): schema change, needs approval.**

**P1 — single sources of truth**

10. Guesses as suggestions, not pairs (C1, C8). **Schema: `pair_evidence`. Needs approval.**
11. One Fuliza engine from the journal (D1, D2, D5–D8); versioned tariff (D-H1).
12. Net worth from the journal with currency conversion or an incomplete flag (E8, E4, E12, C4); `Borrowed(debtId)` sub-ledgers (D14).
13. Period totals by entry date (B5).
14. On hand, one calculation (E3, E13). **The Safe to spend input changes: owner decision (see §10).**
15. Items, not sums (B1, B13); a correction trail and soft-deleting repairs (B7, B9, B11).
16. Loans: duplicate hand/message repayments (D9), signed overpayment (D10), business-space disbursements (D13), interest derived from lender balances (D15).
17. Savings and tax roles (E5, E6, E7), hidden rows (E10), fees in year money-out (A9, A11), reversals (A8, A10, A14), manual vs evidence (A7), exact FX (C7, LG-09).

**P2 — architecture**

18. Evidence table, reconciliation item states, `pending_settlement`, `FulizaEvent`. **All schema changes; each needs approval per AGENTS.md.**
19. Migration/replay framework (§7) with the "What changed" screen, built before the first stored-row change ships.
20. Platform SMS id (A5): needs a ujumbe change or a side map.

**Sequencing:** P0 steps 1–8 can start straight away. They change derived figures only, and each is guarded by its repro tests. Step 19 (replay plus "What changed") must land before any release that changes figures for existing users.

## 9. Regression and acceptance testing requirements

**Gate for every fix**
- Its repro test(s) move from `test_audit/` to `test/` and pass.
- The full suite passes.
- `tool/check --fast` and `tool/accessibility.sh` pass.

**One shared oracle generator** (`test/helpers/true_ledger.dart`)
- Generates random true histories: accounts, openings known or unknown, payments, income, transfers with and without fees, Fuliza draws, repayments and daily charges, savings flows and true interest, loans, reversals, refunds, failed payments, FX at dated rates, and cross-space moves.
- Emits evidence from those histories:
  - SMS with and without references
  - statements that overlap the SMS
  - manual entries
  - **dropped, duplicated, delayed and reordered** deliveries, including notices before their payments
  - equal-amount unrelated pairs
  - opposing discrepancies
- Every property test compares the app with this generator, **never with app functions**. The generator has no imports from `lib/`.

**Properties** (300+ seeds each; each failure prints its seed)

1. **No invented money:** Σ recognised income, interest, fees and charges ≤ the true totals, for any dropped subset. The shortfall appears as unexplained items.
2. **Order independence and idempotence:** shuffled delivery, double delivery, rescans, re-imports and `sync()` twice all give the same rows and journal fingerprint.
3. **No silent merge:** distinct true transactions never become one row. When the evidence cannot tell them apart, the result is two rows or a review item.
4. **Item exactness:** one item per unexplained segment, Σ items = Σ true missing movements, no netting, and no item lost by age.
5. **Opening preserved** when known; flagged as derived when not.
6. **Transfers:** printed fees only; zero auto-pairs for unrelated pairs; transit Σ = Σ pending.
7. **Fuliza:** wallet ≥ 0, owed ≥ 0, charges ≥ 0 every month, Σ charges = printed fees + generated daily charges, and the three views agree.
8. **Savings:** recognised interest ≤ true interest credited; ±5-minute timestamp jitter never changes income; misallocation between pockets leaves income unchanged; investments: gains − losses = final value − net paid in.
9. **Cross-figure:**
   - Home = Insights = Activity for every month.
   - Plan left = the Safe to spend contribution for each day-to-day category.
   - On hand, net of other spaces' money, is identical across the three providers.
   - Net worth = journal assets − liabilities.
10. **Currency:** every total equals Σ convert(balance) or reports incomplete; FX round trips are exact.
11. **Closed periods:** a closed month's figures stay byte-identical after any later edit or late evidence; the deltas land forward.
12. **Role symmetry:** an outflow then an inflow of the same amount in the same category type returns every total and every journal asset to where it started.

**End-to-end scenarios required** (database + real parser packs, synthetic text)
- Full and partial loan repayments, including accrued fees.
- Simultaneous transactions.
- Missing, duplicate and delayed SMS.
- Overlapping statements.
- Equal-amount unrelated transactions.
- Reversals, refunds, and failed and pending payments.
- Savings contributions, withdrawals and returns.
- Multi-currency with rate differences.
- Opposing discrepancies.
- Known and unknown openings.
- Cross-space moves.
- Historical edits in closed periods.
- Delete-then-rescan.
- Hand entry then its SMS.

**Migration acceptance**
- Snapshot before and after on fixture databases from every past schema version.
- Every difference is attributed to a rule ID and a transaction id.
- Rerunning gives an identical result.
- Rollback restores the snapshot fingerprint.
- No hard deletes.

## 10. Decisions needed from the owner

1. **Approve the plan order** (§8) and starting P0 steps 1–8 (derived-only fixes).
2. **Safe to spend inputs.** E3, E9 and E13 show it adds mixed currencies, counts untracked M-Pesa lines and uses stale reads. Fixing the *input* changes its value. You said "Do not change Safe to spend": should I fix the input (On hand) while leaving its formula untouched?
3. **Schema changes** (tombstones, `pair_evidence`, evidence table, reconciliation states, `pending_settlement`, `FulizaEvent`, a correction trail). Approve each one or all of them.
4. **Fuliza tariff:** the source of truth for the daily charge bands (D-H1). Until there is one, inferred charges will only be offered as leads.
5. **Closed-period edits:** block them, or warn and post forward (B5)?
6. **Rounding:** zero tolerance for printed balances, or a named "Rounding differences" account (B3)?
7. **Existing users:** ship figure-changing fixes only together with the "What changed" screen (recommended).

## 11. Hypotheses and enhancements

Not confirmed; each area file lists them with what would confirm them:

| Area | Hypotheses |
|---|---|
| A | H1–H8: card date shift, fee guess, M-Pesa fee refund on reversal, twin windows, minute mismatch, wrong M-Pesa line, shared first name, `openEarlier` |
| B | H1–H8: double tap, key collision, pre-opening entries, wallet walk shortfall, 0.1% repair, day close, same-minute repair, rebuild with no report |
| C | H1–H10: one-sided space switch, late bank side, under-count, time-zone rate day, three exchange-cost formulas, own rate for all days, leak repair hard-deletes, orphan transit, generic "Yes", transit remainder |
| D | H1–H8: tariff, split repair, `FulizaLead`, hand loan payments, top-ups, overdraft double count, `linkRepayment`, balance-equal pairing |
| E | H1–H7: pre-registration SACCO payments, business MMF withdrawals, interest rewrites in closed months, reclassification mismatch, space summary role path, gross vs net interest, Your year totals |

The proposed enhancements (beyond the fixes) are in each area file's "Proposed enhancements" section.

**What holds today (verified):**
- Balanced entries are enforced at write.
- The journal ends at the bank's figure.
- Each segment after the first checkpoint posts exactly its missing amount.
- Proven transfers cancel.
- The Fuliza walk is exact on complete, in-order data.
- Plain rescans are idempotent.
- Overlapping KCB imports are handled.
- Closed months are not rewritten in the journal itself.
