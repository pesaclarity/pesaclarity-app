# 24. Phase 1 report: financial correctness and transaction management

Branch `fix/phase-1-financial-correctness`, head `95090d54`, 29 Dec 2026. 59 commits on dev's base; it merges with dev (`7c222897`) without conflict. Not merged, not released. The plan, decisions and per-finding detail are in doc 23; this report is the summary the brief asked for.

## 1. Resolved

Each row is built and covered by the tests doc 23 §7 names.

| Area | Findings | What is now true |
|---|---|---|
| Exact amounts | FX-1 to FX-5, FX-7; FX-6 rate | A rate is kept as the exact ratio of the two amounts and converted with integers. A consulting line keeps its functional value exactly. One rate's lines round together by largest remainder. A rate typed the other way round is kept as typed. With no rate, nothing is invented: the cost reads not known and totals name what they leave out |
| Failed reads | SB-7, SB-8, SB-10, SB-11, SB-12 | An unreadable part of On hand leaves it not known and names the part. Instalments, undated one-offs and arrears are set aside; a missing amount is listed as not known. Safe to spend has no zero fallbacks |
| Liabilities | NW-1 to NW-4 | Debts and unlinked borrowing are added, never the larger of the two (50,000 + 30,000 = 80,000). A Fuliza or overdraft debt counts once, through its linked account; amount matching is gone. Debts, Goals (net worth) and Ask read one "What you owe" |
| Fuliza | FZ-1 to FZ-3 | Handled per M-Pesa line. A typed positive balance never clears Fuliza; it asks "Still owed?". Charges are confirmed from M-Pesa's figures; daily charges since the last message are estimated and never owed |
| Bills | SB-6b, SB-6c, SB-9 | A bill is paid by what is placed on it. Two bills in one category with too little to pay both: nothing is paid by due date, and "Which bills?" places it. "Mark paid" and "Same payment?" pay their own bill. A payment placed on next month's bill pays it |
| Edit, delete, undo | S4; screens 3 to 5; D-11, D-13 | A delete keeps a full snapshot for 30 days in Recently deleted, then a purge keeps only a hash, the account and the day (D-12), which stops reimport. A linked delete says first what changes on each side: an own move deletes and restores both sides; a loan repayment shows owed before and after. A row held by an invoice payment, client receipt or credit is refused, naming the record (D-13). Each edit keeps the row before it, with Undo. Imported rows can be corrected to money out, money in or an own move, or marked not a transaction. Closed months post corrections forward. Clearing a date range goes to Recently deleted |
| Messages | S5, S6; screens 1 and 2 | "Ignore this message" or "Ignore all like this": a rule with any amount, date, time or code, made at once after the count is shown, with Undo. Rules are listed in Profile › Sorting › Message rules with Turn off and Undo this rule. Never offered for a message that says money moved. A balance enquiry's balance can be kept as evidence |
| CI | T-1, D-7, D-9 | Every audit repro and property test runs under `test/`, in the required Check workflow. `test_audit/` is gone; `tool/check` fails on a test kept anywhere else |

### Required scenarios

| Scenario | Expected | Result |
|---|---|---|
| KES 10,000, record 2,000 by hand, delete it | 10,000 | Passes |
| Edit that 2,000 to 3,000 | 7,000 | Passes |
| Delete a linked transfer | Both accounts corrected | Passes |
| Delete a loan repayment | What is owed goes back up | Passes (46,000 → 50,000) |
| Debts of 50,000 and 30,000, unrelated | 80,000 owed | Passes |
| USD 1,000 bought for KES 130,000 | Exactly 130,000 deducted | Passes |
| Two M-Pesa lines with Fuliza | Each line reconciles on its own | Passes |
| Two bills in one category | Only the allocated bill is paid | Passes |
| Ignore a KES 5,000 balance enquiry | Other amounts match the rule | Passes |
| Undo a message rule | Its messages are back for review | Passes |
| Mark a posted message row as information | Money impact removed; balance kept as evidence | Passes |
| A critical read fails | No money total is shown | Passes |

## 2. Test results

Actual runs on this host, last batch first.

| Check | Run on | Result |
|---|---|---|
| Full suite (`flutter test -j 8`) | `95090d54` (G) | 6560 passed, 345 skipped, 1 failed: the Home benchmark took 5,243 ms against 5,000 under eight parallel workers. Run alone it passes (3 of 3). G changed no `lib/` code |
| `tool/check --fast` | `95090d54` (G) | All checks passed (70 s), including the new "Tests only under test/" |
| Full suite | `8dd500ba` (F) | 6549 passed, 345 skipped, 0 failed |
| `tool/check --fast` | `8dd500ba` (F) | All checks passed (209 s) |
| Accessibility (`tool/accessibility.sh`) | `8dd500ba` (F), the last batch with new UI | 3091 passed; text contrast 1352 of 1352 screens |
| `flutter analyze`, `tool/layers.dart`, duplication budget | each batch | Clean; no new layer breaks; duplication within budget |

345 skipped is the usual count. Expected values changed in tests are each marked in the file and listed in doc 23 §7; every one encoded either a defect or an owner decision (D-7, D-9, D-14, and the 29 Dec decisions on bills and clearing a range).

## 3. Migrations

Dev is at schema 104; this branch is at 111. Seven steps, each in its own transaction, idempotent and non-destructive, each with a test that rows are kept, that a re-run changes nothing and that a failure leaves the earlier version.

| Version | Change | Kind |
|---|---|---|
| 105 | `transactions.fx_rate_num`, `fx_rate_den`: the exact rate (FX-1) | Additive |
| 106 | `postings.functional_minor` (FX-3) | Additive |
| 107 | `fx_snapshots.inverse_rate_micros` (FX-7) | Additive |
| 108 | `debts.account_id`; `borrowing` items in `reconciliation_items` (S2) | Additive, and a table rebuild for the CHECK |
| 109 | `bill_allocations` (S3) | New table |
| 110 | `deleted_transactions` lifecycle columns, `transaction_versions`; `tombstones` keeps when it was purged (S4) | Additive, and a table rebuild of `tombstones` |
| 111 | `message_rules`, `review_items.rule_id`; `balance_observations` allows `enquiry` (S5, S6) | New table, and a table rebuild for the CHECK |

What an upgrade does to existing data:
- Nothing is reposted or deleted. Rows rated before 105 and postings before 106 read as before.
- Fuliza and overdraft debts are linked to their account by a ledger job only when exactly one account can be it; otherwise Debts asks.
- Remembered notice formats become rules, and messages they already set aside keep that rule, so nothing set aside comes back to check. The old setting is left in place.
- A category with more than one bill owing and too little paid no longer pays by due date: people will see "to place" and "Which bills?" where a bill used to show paid. This is the approved SB-6b behaviour, and the most visible change in the release.

For the release:
- The schema change means a full store release, not a Shorebird patch (`tool/shorebird_patch_guard.sh` refuses a patch that touches the database).
- There is no downgrade. Once a phone runs 111, an older build cannot open its database, so a Play rollback after rollout is not safe; a fix has to roll forward.

## 4. Not done

Nothing here blocks merging. Each is recorded in doc 23 §7.

| Item | State |
|---|---|
| SB-16 | A one-off ticked paid still adds nothing |
| FX-6 | The duplicate rate column is not removed (the rate itself is exact) |
| Card twin with no rate | The two messages stay apart; a "Same payment?" question needs a mockup |
| Health | Has no "What you owe" figure |
| Reimbursable expenses | Can point at a deleted row (outside D-13) |
| Edit history screen | Undo last edit exists; there is no screen listing every version |
| Debt preview on delete | Shows owed before and after for repayments out, not other linked kinds |
| Home benchmark | 5,000 ms limit has little margin on a busy host (§2) |
| `test/screenshots/sheets_screen_test.dart` | Hangs when run alone (it passes in the suite); predates Phase 1 |

Differences from the approved screens (D-14), all in batch F:
1. "Keep the balance as a check" reads "Keep the balance", kept as evidence: the balance check does not yet compare against enquiry balances. Not offered with two M-Pesa lines, since an enquiry does not say which.
2. "Applies to: Line 1 only" is not built: rules cover all of an institution's messages. Narrowing to a line needs the line stored on each waiting message, a further schema change.
3. The count reads "N waiting and later ones", not "12 waiting and 41 earlier". Messages already set aside by an older rule stay with it.
4. Names are not variable fields: a message naming a person or shop matches word for word.

## 5. Decisions for the owner

1. Approve a pull request from this branch into dev. After merge, release as a full store build (§3).
2. Sub-unit differences: a difference of at most KES 1 sits in Not yet sorted and becomes an open item only once such differences add past KES 1 in a month (B3). Keep, or flag every cent?
3. Whether to take any of §4 into a Phase 2: line-scoped message rules (schema), enquiry balances in the balance check, the card twin question (mockup), SB-16, Health's owed figure.
