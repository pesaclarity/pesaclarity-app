# 28. Final hardening: report and release readiness

Branch `feat/financial-integrity-hardening`, from `dev` at `6ece7cf` (schema
113). Findings and decisions are in doc 27, the naming matrix in 27a. This
report covers where each figure now comes from, the migration and recovery,
the test results, what is still open, and whether the branch is ready.

Passing tests do not prove the money is right. They show that each fix below
does what its test says, on synthetic records. What no test can show is
listed in section 5.

## 1. Status by finding

| Workstream | Done | Open | Needs genuine samples |
|---|---|---|---|
| Moves between spaces | HX-1 to HX-12 (HX-13 already held) | — | — |
| Account identity | HX-20, HX-23 (space kind in labels); HX-21, 22, 24 already held | — | — |
| Calculations | HX-30, 31, 32 (with the currency note), 35 (D-36), 36, 37, 38, 39, 40 (D-37, v115; D-39, v116), 41, 42; HX-33, 34 already held | — | — |
| Messages, Fuliza, interest | HX-50, 51, 52, 55, 63; HX-53 already held | — | HX-54, HX-56 |
| Your year | HX-60, 61, 62 (with known limits); HX-63, 64 already held | — | — |
| Naming | 27a applied, display text only | Questions in doc 27 section 7 | — |

## 2. Lineage: where the changed figures come from

Each space is its own SQLite database. Personal's also holds
`account_owners` and the ownership settings.

### 2.1 A transaction moving between spaces

```
source space                      target space
------------                      ------------
transactions row  --(1) copy---->  transactions row + tags, edit history
                                   (split parts are not carried: doc 29, L-10)
                                   space_moves row, state 'copied'
                                   (same SQLite transaction as the copy)
remove / unpair / link  <--(2)--
balance record stays (the walk
reads it; comes back as an
observation on a return)
                  --(3) check both sides-->  space_moves 'verified'
```

- Recovery (`SpaceMoveRecovery`) runs on every catch-up and finishes each
  `copied` record from the space it came from. An original whose amount or
  time changed since the copy is never deleted. After five tries the record
  is `failed` and both rows stay for the person.
- Moves out of one database run one at a time (`MoveLock`), and the routing
  rules take the same lock.
- A payment held by an invoice, receipt, credit, reimbursable expense or
  savings account does not move. The move preview lists it under what stays,
  with the reason.
- Money in with no category stays unfiled in a business: never Sales by
  default.

### 2.2 An account changing owner

```
Account ownership screen -> preview (paymentsGoTo)
  -> account_owners row, placement 'pending'   (Personal)
  -> settings ownership.moving {kind, value, to, total}
  -> moves as 2.1, from the account's home space
  -> every move verified -> placement 'placed', ownership.moving cleared
```

- `paymentsGoTo(account, state, countsIn)` is the one rule for the preview,
  the change, finishing after a stop, later payments and Undo (D-35). An
  account a business keeps, set to Shared or Unassigned, keeps its payments
  in that business.
- Finishing after a stop: `SpaceAccounts.finishPending` on start. The screen
  shows "Not confirmed" and "Moving X of Y transactions" until then.
- Owners recorded before this branch keep their payments where they are until
  changed again (`ownership.followingOwner`).

### 2.3 Savings on more than one line

- Identity is product plus line (D-31). The account with no reference keeps
  `ziidi`; line N's is `ziidi:N` in its reference, under its line's wallet
  (`accounts.family_of`). Nothing already kept is rewritten.
- One account already holding two lines asks once on My accounts: Keep two or
  Same account. The answer is in `savings.lineAnswers`. After Keep two, older
  history stays in the shared account (D-34).

### 2.4 Figures that now say what they leave out

| Figure | Source | Left out, and said |
|---|---|---|
| Safe to spend | On hand, journal balances | Withheld when an account in it has no rate (D-30), with Add rate or Leave out this account |
| On hand | Journal balances | Shown with "Without …" for an account with no rate |
| Financial health | Journal balances, base currency | "N records in another currency"; accounts with no anchor are not counted as zero |
| Space summary In, out, profit | `LedgerTotals` / business books, base currency | "Without N records in another currency"; a failed read has its own message |
| Fuliza repaid, older than the records | Journal (D-33) | Debt repaid and cash out; never income, spending or a cost; no borrowing invented |
| Savings estimate | Rate history, money in and out | Never income, never added to a confirmed figure; stops compounding once real interest lands |

### 2.5 Loan interest (HX-35, D-36)

```
filed under Loan interest ─┐
repayment's interest part ─┼─ roleOf / interestOf ─┐
stand-in on no account ────┘  (isLoanInterest)      ├─ loanInterestMinor ⊂ feesMinor
lender-added / hand-paid ─── adjustmentsIn ─────────┘   (financial costs)
  (journal memo, source)
```

- One path per record, so interest counts once. Spending, categories,
  priorities and "Spending by category" leave it out; money out, Health,
  Your year, Insights' costs card (interest incurred; doc 29 D-40) and a category's own plan
  keep it.
  "Fees" labels show fees alone (`feesOnlyMinor`).
- The journal's postings are unchanged (Loan interest stays an expense
  account), so nothing is reposted and no schema changes.

## 3. Migration and recovery

### 3.1 Schema v114 (D-29)

- New table `space_moves`, in the database of the space the transaction moved
  to. Columns: operation id (unique), kind, source space and transaction,
  target transaction, amount, time, link id, kept in Firefly, state
  (`copied`, `verified`, `failed`, CHECK), attempts, error, timestamps. Index
  on state.
- New column `account_owners.placement`, `pending` or `placed` (CHECK),
  default `placed`. Every existing owner becomes `placed`.
- Additive only: no row changed or removed, no column renamed or dropped.
  Runs in one transaction. Each step checks before it creates, so a second
  run changes nothing.
- Tests (`test/data/hardening_schema_test.dart`): from 113, every owner is
  kept and `placed`; runs again safely; values outside the lists are refused.
  The existing upgrade tests from older versions still pass.

### 3.2 New settings (Personal `app_settings`)

| Key | Holds | Removed when |
|---|---|---|
| `ownership.followingOwner` | Accounts whose later payments follow their owner | Never; grows as owners change |
| `ownership.moving` | Per account: where it is going and how many transactions, counted at the start | The owner is placed |
| `savings.lineAnswers` | The person's answer for an account holding two lines | Never |

### 3.3 If something goes wrong

- A stop mid-move: the `copied` record is finished on the next catch-up; the
  owner stays `pending` and is placed once every move is verified.
- A move that keeps failing: `failed` after five tries; both rows stay, so
  nothing is lost and nothing is counted twice without the person seeing it.
- Going back to an older build in place is not supported once v114, v115
  (HX-40) or v116 has run, as for every earlier schema: an older app refuses
  the file ("Schema 116 is newer than this app", `app_database.dart`; RELEASING.md,
  Rollback). A backup taken before the upgrade restores as before.

## 4. Test results

Run on the branch head before push, on a 4-CPU Linux container.

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| Full suite (`flutter test -j 6`) | 6,846 passed, 377 skipped, 0 failed (18 min) |
| `tool/check --fast` | All checks passed (350 s) |
| `dart run tool/layers.dart` | No new breaks; 13 old ones in the baseline |
| `tool/accessibility.sh` | 3,251 screenshots passed (26 min); text contrast 1,416 of 1,416 screens |

New test files on the branch (19): the v114 upgrade, the move journal and
recovery, rule breadth, business month, fee refunds, income back, a partial
On hand, business year cash, the Your year label, year comparison dates,
Health currency, Safe to spend withheld, space summary read failures, savings
per line (message and question), and three Fuliza money audits (older than
the records, credit limit, repaid from savings and across spaces), and loan
interest as a financial cost (HX-35).

Expected values changed, with the reason:

- Tests that expected uncategorised money in to become Sales on a move now
  expect it to stay unfiled (HX-6, a rule change, not a fix to pass).
- Tests that asserted the old labels now assert the 27a labels (display text
  only).
- Tests that expected loan interest inside Spending now expect it in
  financial costs, counted once (HX-35, owner decision D-36, 1 Jan 2027):
  `accounting_invariants_characterisation_test`,
  `loan_interest_adjustment_test`, `cross_feature_agreement_test`,
  `ledger_queries_test` (three tests), `system_category_visibility_test`,
  `loan_interest_adjustment_out_test`. Each notes its old value. Money in
  and money out are unchanged in every one.

## 5. Not proved, and still open

- **Genuine samples (HX-54, HX-56).** Only the 29 December Fuliza sequence is
  genuine. Partial Fuliza repayment with debt still owed; Fuliza, Ziidi and
  M-Shwari balance enquiries; KCB M-Pesa; money received through one's own
  Till or Paybill: all are synthetic or missing. Doc 27 section 4.
- **HX-35 limits.** A loan repayment with no interest given stays all
  principal: no interest is made up, and the payment reads "Interest not
  given". The loan screen cannot yet count such payments, as only the last
  payment carries its interest. Interest a lender added is in financial
  costs and money out, but Insights' costs card lists only interest paid
  (cash), not what a lender added (accrual).
- **Known limits of owner changes.**
  - An account its home space does not read takes the whole-row path, and
    Undo cannot bring its payments back.
  - Live messages follow a new owner at the next catch-up, not at once.
  - The same account present in two databases is not reconciled.
- **Your year.** A friend's QR code carries covered days, not dates, so two
  stretches of equal length are compared. On the first days of a month with
  no record yet, the current year is not compared.
- **Naming questions** in doc 27 section 7.
- **On a device.** SQLCipher 4.22 (from `dev`) has not been opened on a real
  phone with an existing encrypted database. No FOSS Android build has been
  made from this branch.

## 6. Release readiness

| Gate | State |
|---|---|
| All checks green on the branch head | Yes (section 4) |
| Up to date with `dev` | Yes: `dev` merged in (SQLCipher 4.22, drift 2.36, ujumbe v0.7.0); no commits behind |
| Migration additive and tested from 113 | Yes |
| No destructive change to records | Yes: moves copy before they remove, and never remove a changed original |
| Accessibility and contrast | Yes: 3,251 screenshots passed (26 min); text contrast 1,416 of 1,416 screens |
| Approved mockups matched | Yes (Move preview, Account ownership) |
| Owner decisions | HX-35 (D-36), HX-40 (D-37), the naming questions (D-38) and v116 (D-39) decided and done |
| Genuine samples | Missing: partial Fuliza repayment (owner checking), Ziidi and M-Shwari balance enquiries (owner to share), KCB M-Pesa. Fuliza balance enquiry and own Till or Paybill dropped. Affects parser coverage, not these fixes |
| On-device check | Not done: encrypted upgrade to v116 on SQLCipher 4.22 |
| PR to `dev` | #667 and #669 merged; the follow-ups on `feat/hx-followups` |

Recommendation: merged to `dev` (#667, #669). The naming answers (D-38)
and schema v116 (D-39) follow on `feat/hx-followups`. Not ready for `main`
or Play until the on-device check passes.
