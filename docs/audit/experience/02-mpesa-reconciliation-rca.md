# 02 · M-Pesa message reading and reconciliation: root-cause analysis

Status: **analysis + characterisation tests only. No fix in this phase.**
Reproduction: `test/domain/ledger/mpesa_reconciliation_rca_test.dart`
(7 tests, all pass, i.e. they pin today's behaviour). Fixtures are
synthetic: invented receipts (`TLA00001xx`), amounts and balances. No
owner SMS was read or committed.

Legend: **PROVEN** = reproduced by a test in this branch.
**CODE-READ** = established by reading the code, not by a failing test.
**HYPOTHESIS** = plausible, needs owner data (a redacted message or a
debug export) to confirm.

## 1. Pipeline

| Stage | Where | Notes |
|---|---|---|
| Raw SMS → `ParseResult` | `ujumbe` pack `packs/mpesa/pack.yaml` (pinned `cd6c49c`, `pubspec.yaml:37-40`), run by `parseAll` in an isolate (`features/sms/application/sms_ingestor.dart:77-86`) | first matching rule wins; rule order matters (Ziidi before `sent`/`received`) |
| Line facts / M-Pesa line | `lineFactsOf` (`sms_ingestor.dart:59-70`), ordering oldest first so a balance carries on (`:365-379`) | Pochi prints its own balance and is routed to its own account |
| Multi-balance messages | M-Shwari rules capture only `New M-PESA balance` as `balance`; the M-Shwari balance is read separately by `mshwariBalanceIn` into `otherBalances` (`sms_ingestor.dart:397-418`) | **PROVEN** correct for M-Shwari (RCA-3 control) |
| Dedupe | `dedupeKeyFor(receipt, amount, …)` (`sms_ingestor.dart:685-695`); duplicates counted (`:650`); statement vs SMS twins (`domain/ledger/message_twins.dart`) | |
| Classification | `transactionKindFor` (`features/sms/application/transaction_mapping.dart`), categoriser (`domain/categoriser/rule_categoriser.dart`, Ziidi/M-Shwari rules) | |
| Own-transfer pairing | `findOwnTransfers` (`domain/ledger/own_transfers.dart:386`), `applyTransferPairs` (`:560`); savings links for M-Shwari/Ziidi/Etica (`data/repositories/savings_links.dart`) | affects income/spending totals, **not** the wallet walk |
| Wallet walk (balance selection) | `WalletWalk.of` (`domain/ledger/balances.dart:145-305`) | every trusted reported balance becomes a checkpoint and **resets** the running total (`balances.dart:280-283`) |
| Fuliza | inside the walk: funded draws (`balances.dart:150-163`), repayment twins (`:168-194`), M-Pesa keeping money in to repay (`:250-268`), payment that Fuliza covered (`:269-279`), `FulizaBook` | |
| Reconciliation | `checkAccount` (`domain/ledger/balance_check.dart:162-285`) → `AccountCheck{status, gaps}` | gap = reported − expected between consecutive checkpoints; hints (`:288-389`) |
| Overview | `BalancesOverview.needALook` (any gap) vs `.off` (latest gap) (`features/balances/application/balances_providers.dart:164-174`) | |
| Home | `NeedsYouCard` "Book balance is off" uses `needsALook` (`features/home/presentation/needs_you_card.dart:88-107`); `BalanceWarningLine` uses `off` (`features/balances/presentation/balance_warning.dart:22-24`) | |

## 2. The four quantities the brief asks us to separate

| Quantity | Exists today? | Where |
|---|---|---|
| Latest valid reported wallet balance | Yes | `AccountCheck.lastReported` (`balance_check.dart:139`), `walk.checkpoints` |
| Calculated ledger balance | Yes, but only *between* checkpoints | `running` in `checkAccount`; it is reset to the reported figure at every checkpoint (`balance_check.dart:233`) |
| Historical lineage discrepancies | Yes, mixed with current state | `AccountCheck.gaps` (all, oldest first) |
| Transactions after the latest checkpoint | Not modelled separately | entries after `lastReported` are just walked; shown balance = last checkpoint + later entries |

So the engine *already* treats a valid reported balance as authoritative
for its time and does not carry an old gap into later checkpoints
(**PROVEN**, RCA-1 "the gap is not carried into later checkpoints").
What it does not do is keep the four apart **when deciding what to warn
about**.

## 3. Root cause of the reported Home behaviour

### RC-1 (PROVEN): a historical gap is a permanent Home warning

`AccountCheck.needsALook => gaps.isNotEmpty` (`balance_check.dart:146`)
is true while *any* checkpoint pair in the account's whole history failed
to add up. `NeedsYouCard`, placed **above Safe to spend**
(`personal_home.dart:77-79`), adds "Book balance is off · M-PESA: n items
unexplained" for every such account (`needs_you_card.dart:88-107`).

Test RCA-1 builds: opening checkpoint 10 Nov; KES 500 not recorded between
11 and 12 Nov; checkpoints on 12, 14 and 15 Nov. Result:

- `status == matches` and `lastReported` is the 15 Nov message: the
  latest reported balance is valid and accepted;
- exactly one gap, ending 12 Nov, `gapMinor == -50000`, cause `missed`;
- the 14 and 15 Nov checkpoints have no gap (not carried forward);
- **`needsALook == true`** while `status != off` – Home's Needs-you card
  shows "Book balance is off" today even though the wallet reconciles now,
  and it will keep showing it until someone resolves a months-old gap.

`BalanceWarningLine` correctly hides in this case (it uses `off`). When the
latest checkpoint *is* off, both widgets show the same fact, once above
Safe to spend and once below the year story (duplicate notice).

This matches the owner's report pattern (a persistent reconciliation
warning dominating Home) **without assuming any missing user
transaction**: the warning is driven by lineage history, not by the
current balance.

### RC-2 (CODE-READ): the gap wording blames the user by default

The last-resort hint is `GapCause.missed` – "Nothing recorded explains it:
probably a message that never arrived" (`balance_check.dart:24-25`,
`:388`). Any message the parser cannot read (RC-3) lands here too, so the
app tells the person they missed a transaction when the app missed a
format.

### RC-3 (PROVEN for the assumed wording; real wording HYPOTHESIS): KCB M-PESA transfers are not read

The bundled M-Pesa pack has Ziidi (`ziidi_deposit`, `ziidi_withdraw`),
M-Shwari (`mshwari_deposit`, `mshwari_withdraw`), Fuliza (`fuliza`,
`fuliza_repayment_full`, `fuliza_repayment`), `reversal`, Pochi and Airtel
rules, but **no KCB M-PESA rule** (`pack.yaml` rule ids, lines 24-155). The
KCB pack only reads KCB's own bank messages and `Ksh… sent to KCB Pay Bill`.
RCA-3 shows a KCB M-PESA transfer in the M-Shwari layout is not parsed.
Every such transfer moves the wallet with no entry, so the next
checkpoint shows an exact-amount `missed` gap. **To confirm**, the owner
should supply one redacted real KCB M-PESA "transferred to/from" message.

## 4. Audit by message family

| Family | Parsing | Wallet walk | Own-transfer pairing | Status |
|---|---|---|---|---|
| Ziidi deposit / withdrawal | rules `ziidi_deposit`, `ziidi_withdraw` (`pack.yaml:24-57`) | normal | savings link to the Ziidi account | covered by existing `test/features/sms/mpesa_family_messages_test.dart` |
| M-Shwari in / out | `mshwari_deposit/withdraw` (`pack.yaml:135-145`); two balances, M-PESA one used | normal | savings link | **PROVEN** parse (RCA-3 control); walk reconciles (RCA-2) |
| KCB M-PESA | **no rule** | becomes a `missed` gap | n/a | RC-3 |
| Other own-account (bank paybill, Pochi, Airtel) | paybill/sent rules; Pochi routed to own account | normal | `findOwnTransfers` by code/number/guess | pairing never changes wallet maths (**PROVEN**, RCA-2 walk does not use `transferPairId`) |
| Fuliza draw + fee | `fuliza` rule; access fee owed to Fuliza, not wallet (`balances.dart:350-355`) | funded-draw logic | n/a | **PROVEN** reconciles (RCA-2 Fuliza test) |
| Fuliza repayment (message) | `fuliza_repayment(_full)` | paired with the money in that printed the same balance (`balances.dart:168-194`) | n/a | existing `fuliza_*_test.dart` |
| Automatic repayment (no message) | – | inferred from money in landing lower than expected (`balances.dart:255-268`) | n/a | **PROVEN** (RCA-2) |
| Fuliza daily charges | `owed` total on draw message | `chargeAllowance` | n/a | CODE-READ; no new test |
| Transfer charges | `fee` group | `signedMinor - feeMinor` (`balances.dart:354`) | own_transfers_fee_test | CODE-READ |
| Reversals | `reversal` rule, credited/debited (`pack.yaml:126-132`) | normal | – | CODE-READ; add fixture in phase E |
| Duplicates | dedupe key + twins; `countedTwice` hint with safe `RemoveCopy` | – | – | existing balance_check_test |
| Out-of-order | entries sorted by `occurredAt`, then `order` (`balances.dart:58-66`, `:396-399`); Fuliza notices use receive time (`pack.yaml:92-94`) | | | CODE-READ; risk: a Fuliza notice received late sorts after the payment it funded; `fundedWithin` window mitigates |
| Claimed balances | typed/read during review: checkpoint only if within 1 unit (`balances.dart:294-300`), else `doubtfulBalance` gap | | | existing tests |

## 5. What is not concluded

- We have **not** shown the owner's specific discrepancy is RC-3. It may
  be RC-3, an unparsed variant of another family, or a genuine missing
  message. RC-1 explains *why it dominates Home* regardless of cause.
- No transaction was invented; no history rewrite is proposed.

## 6. Proposed correction (for approval, not implemented)

1. Split `AccountCheck` consumers: Home uses **current state only**
   (`status == off`, i.e. the latest checkpoint), surfaced once in the
   new compact "Financial health" section *below* Safe to spend.
   Historical gaps are listed in Balance check under "Earlier differences
   (do not affect today's balance)".
2. Add an explicit `AccountCheck.sinceLastCheckpoint` (entries after the
   latest checkpoint) and `currentGap` getters; keep `gaps` unchanged so
   the books and existing tests keep working.
3. Rename `missed` wording to "Not explained by any message the app read"
   and list known deductions/pending transfer counterparts first.
4. Add a KCB M-PESA rule in `ujumbe` after the owner supplies a redacted
   sample; pin the new pack version.
5. Interruptive (top-of-Home) warning only for critical conditions: wallet
   below zero not explained by Fuliza, a latest checkpoint off by more
   than a threshold the owner sets, or a parse failure streak.

None of this needs a schema change.
