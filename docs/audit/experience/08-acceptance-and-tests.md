# 08 · Acceptance criteria and regression test plan

## 1. M-Pesa reconciliation

Acceptance:
- A1. A reported, parsed, non-superseded wallet balance is the shown
  balance at its time, regardless of earlier gaps.
- A2. Home shows a balance item only when the **latest** checkpoint is off
  (`status == off`), once, in the Financial health section.
- A3. Historical gaps remain listed in Balance check with their hints and
  fixes, labelled as not affecting today's balance.
- A4. Own transfers are never income or spending; matched transfers,
  pending counterparts and Fuliza deductions are explained before any
  "not explained" item.
- A5. No entry is created or edited without the person's tap.

Tests (synthetic fixtures; file `test/domain/ledger/mpesa_reconciliation_rca_test.dart`
already holds RCA-1..3 as characterisation):
| Id | Sequence | Expect |
|---|---|---|
| M1 | checkpoint, unrecorded KES 500, 3 matching checkpoints | 1 historical gap; `currentGap == null`; Home item absent (flip of RCA-1 assertion on Home use) |
| M2 | latest checkpoint off by KES 500 | one Home item; no second notice anywhere on Home |
| M3 | received → M-Shwari out → merchant till → M-Shwari in | no gap; transfer pair not in income/spending totals |
| M4 | Ziidi deposit, merchant, Ziidi withdrawal | as M3 |
| M5 | wallet 100, till 400 → balance 0, Fuliza draw 300 + fee 3, money in 1000 → 697 | no gap; Fuliza owed 0 after |
| M6 | M5 with explicit `fuliza_repayment` message after the money in | repayment counted once |
| M7 | Fuliza notice received 2 min after the payment it funded (out of order) | no gap |
| M8 | same message delivered twice | one entry; dedupe count 1 |
| M9 | reversal credited after a sent | net zero, no gap |
| M10 | KCB M-PESA transfer (owner-confirmed wording) | parses; own transfer; no gap |
| M11 | M-Shwari two-balance message | M-PESA balance used, M-Shwari balance stored apart |

## 2. Personal Home
- H1. Safe to spend is the first financial card (widget test on order of keys `home-safe` before any `needs-you-*`/`home-balance-warning`).
- H2. No balance warning above `home-safe`; at most one reconciliation item on Home.
- H3. Year story card carries no reconciliation notice next to it.
- H4. Financial health links to Balance check; all existing fixes reachable.
- H5. Critical banner only for the listed critical conditions.
- Golden/screenshot tests updated: `test/screenshots`.

## 3. Consulting navigation and Add
- N1. Services space shows Home, Clients, Work, Invoices, More; retail and personal tabs unchanged (extend `test/routing`).
- N2. Add in services opens the sheet with the 8 actions in order; never pushes `/sell`. Retail still pushes `/sell`; personal unchanged.
- N3. Every old `/stock/consulting/*` path still resolves.

## 4. Clients and vendors
- C1. Create a client with no invoice or sale; it appears in the list and search.
- C2. Edit, archive, restore; archived hidden by default, kept in history; invoices keep their client.
- C3. KRA PIN uniqueness still refused with a merge suggestion.
- V1. Vendor CRUD; expense can link a vendor; text supplier kept.

## 5. Import (clients/vendors)
- I1. Template csv/xlsx downloads with headers and one synthetic example row.
- I2. Mapping remembers columns; required fields enforced.
- I3. Preview flags errors per row with a reason and fix hint.
- I4. Duplicates (name normalised, KRA PIN, email) require Merge or Skip; default is Skip; nothing overwritten silently.
- I5. **Transactional**: a forced failure on row n leaves zero rows written (test with a throwing repository).
- I6. **Space isolation**: importing in space A writes nothing to space B's DB (two in-memory DBs).
- I7. Works offline (no network call in the path).
- I8. Summary counts equal rows; undo restores `before_json` (if V2 approved).

## 6. Work calendar and billing
- W1. Entry by duration, by start–end (minutes derived), by timer.
- W2. Billable/non-billable; rate snapshot taken at save, unchanged by later rate edits.
- W3. Bulk entry over selected days creates one entry per day.
- W4. **Duplicate billing prevention**: an entry with `invoice_id` cannot be selected again; issuing the same month twice yields no second line; a voided draft releases entries.
- W5. Issued invoice snapshot (lines, rates, FX) unchanged after editing source entries (edit refused or creates an adjustment).

## 7. Currency separation
- X1. Consulting Home, client workspace and invoice list totals are per currency; no summed cross-currency figure unless a conversion basis is chosen and labelled.
- X2. Manual consultant FX rates and confirmation still required at issue (existing tests remain green).

## 8. Regression
- Full `flutter test`, `test/money_audit/` unchanged expectations, migration tests for each approved schema step (fresh install and 87→N upgrade, idempotent re-run), `tool/check --fast`, `tool/accessibility.sh`.
