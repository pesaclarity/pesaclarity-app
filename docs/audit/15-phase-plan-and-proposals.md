# 15 — Phase plan and schema proposals (sections 3, 4, 5 of the brief)

Branch `feat/financial-and-consulting-rehabilitation`. §B, §C and §F are
built (schema 71–79, repository tested; screens pending). §A and §D are
approved and not built yet.

**Approval record.** On **2026-12-14** the owner approved the consulting
database changes in §B, §C and §F (canonical clients with stable ids and
safe backfill without auto-merge, engagements/projects, effective-dated
rates with snapshots, timesheet entries, reimbursable expenses with
traceability, invoices with atomic issuance and unique per-space-per-year
numbers, allocations/payments/reversals/credit notes, multi-currency
amounts with rate/source/date snapshots, eTIMS document attachments) and
the screens and PDF package on top of them. **Not covered:** the ledger
items in §A (reconciliation exceptions, period controls, journal reason
and uniqueness, `debt_interest_adjustments`) and the tax engine in §D;
those were approved separately on 2026-12-14 (see below).
Approved mockups: `docs/audit/mockups/` (01–09).

**Further approvals (2026-12-14, relayed by the coordinator).**
- **§A ledger: APPROVED** — reconciliation exceptions as individual
  unresolved items (never net-only gaps), persistent integrity
  diagnostics in production builds, the reconciliation centre
  (mockup 03), investigation of legacy unbalanced entries without
  discarding records, period close and controls, journal reason and
  uniqueness, and `debt_interest_adjustments` for N02 with its UI
  (mockup 03 loan check). Queued after the consulting checkpoints.
- **§D tax engine: APPROVED** with best known Kenyan rules as
  working assumptions; every statutory figure a named, dated,
  versioned constant marked "not verified against KRA — confirm with a
  tax adviser" and shown as "Verify with KRA"; effective-dated values
  so updates never rewrite history; consultancy income excluded from
  TOT. Queued after the ledger and plan-item checkpoints.
- **Mockup 17 (mark a plan item paid without a transaction): APPROVED**
  with owner defaults 1–7 (auto-match by amount or reference ±3 days;
  later message replaces silently only on same account and amount;
  after "Confirm as final" a later match is a possible duplicate; part
  payment stays open; candidates first; parsable pasted SMS imported as
  a real transaction; proof files in the encrypted backup; undo is a
  reversal). Queued after the ledger, before tax.
- **Schema v81 and the period-close policy: APPROVED (2026-12-14)**, the
  owner's words: "Go with recommendations". v81 is one step,
  `_addLedgerControls` (v80 → v81), covering items 1–7 of §A.6. Period
  close is **post-forward**: an edit to a closed period posts a dated
  correction in the current open period with a reference to the
  original; the closed period is never rewritten.

## Owner-approved design decisions (2026-12-14)

These were approved with the mockups and are used in the proposals below.
They are product decisions, not schema approvals.

| # | Decision | Used in |
|---|---|---|
| D1 | Safe to spend = min(budget left, on hand − committed bills due before the next **confirmed** payday). Inferred payday candidates never count until confirmed. | N01 (doc 14), Phase 6 |
| D2 | Historical loan reconciliation: one dated interest adjustment for the gap vs the lender balance, with a reason; past repayments untouched. | N02 (doc 14), §A.4 |
| D3 | WHT on payment: offer "Tax withheld" only when shortfall = 5% of the invoice (±KES 1 tolerance); otherwise part payment / bank charge. Flag a missing certificate 30 days after the payment. | §C.3 |
| D4 | Client merge: manual only, undo within 30 days (recorded as a reversal); KRA PIN not required, but a merge is blocked when both clients have different PINs. | §B.2 |
| D5 | Invoice numbers: one series per business space per year (`INV-2026-047`), unique and idempotent. | §C.2 |
| D6 | USD→KES for tax: CBK rate on the day the money is received; marked "verify with KRA". | §C.4, §D |
| D7 | Retainers: auto-draft 3 days before due; the user presses Issue. | §C.2 |
| D8 | Statutory figures (VAT threshold, instalment dates, WHT 5%) stay named constants marked "verify with KRA/accountant"; nothing hardcoded silently. | §D |

---

## A. Brief §3 — Ledger integrity and reconciliation (Phase 2)

### A.1 Current state (from the code)

- Journal: `journal_entries`, `postings`, `journal_dirty`
  (`lib/src/data/database/tables.dart`), written by `JournalRepository`
  (`lib/src/data/repositories/journal_repository.dart`). Balance is enforced
  on write since PR #610 (`flush` refuses an unbalanced entry, LG-01);
  `unbalanced()` (line ~653) is used after rebuilds and in tests.
- One live entry per source is kept by code (keyed by source and id,
  extras reversed), not by a database constraint (LG-04).
- `JournalRepository.markForRebuild` (used by migration 66) reposts the
  whole journal: past figures can change on upgrade (LG-08). There is no
  record of what changed (see N03 in doc 14 for the income explanation).
- Reconciliation: `balance_check.dart`, `gap_leads.dart`,
  `not_yet_sorted.dart` (`lib/src/domain/ledger/`). Gaps are computed
  and the "Not yet sorted" total is aggregate; opposing gaps net (LG-02).
- No period close; reversals can be backdated (LG-03). Business-book
  entries are generated at read time, never stored (LG-05/06).
- Corrections carry no reason or actor (LG-07).
- Loans: `debts.balance_minor` / `balance_as_of` hold a confirmed lender
  balance; repayments after it come off it. Confirming a new balance
  silently absorbs any interest gap (N02).

### A.2 Proposed schema (approved 2026-12-14)

1. `reconciliation_exceptions`
   - `id` PK, `account_id` FK → accounts (cascade), `found_at`,
     `period_start`, `period_end`, `expected_minor`, `actual_minor`,
     `gap_minor`, `currency`, `status` (`open|explained|written_off`),
     `resolution_transaction_id` FK → transactions (set null), `reason`
     text, `resolved_at`.
   - Unique `(account_id, period_start, period_end)`: one exception per
     gap window; a re-run updates, never duplicates.
   - Backfill: none. Exceptions are created from the next balance check;
     existing gaps appear as open items, nothing is netted.
2. `period_closes`
   - `id` PK, `space_scope` (the space DB is the scope), `period` text
     `YYYY-MM` unique, `closed_at`, `closed_by` (device/user label),
     `reason`, `reopened_at` nullable, `snapshot_json` (totals at close).
   - Posting into a closed period is refused; a correction posts forward
     into the open period with a reference to the original (policy
     "post-forward", needs owner choice vs "block").
3. `journal_entries`: add `reason` text nullable and `reverses_entry_id`
   int nullable FK → journal_entries; add a partial unique index
   `(source, source_id) WHERE reversed_at IS NULL` (LG-04).
4. `debt_interest_adjustments` (from D2 / N02)
   - `id` PK, `debt_id` FK → debts (cascade), `on_date`, `amount_minor`
     (> 0, CHECK), `reason` text NOT NULL (CHECK length > 0),
     `lender_balance_minor`, `app_balance_minor` (the evidence),
     `created_at`.
   - Posts Dr Loan interest (expense) / Cr Loan (liability) on `on_date`.
   - Backfill: none; nothing is guessed for existing loans.

### A.3 Invariants

- Every posted entry balances per currency (already enforced).
- At most one live entry per source (DB-enforced after A.2.3).
- A gap is an item until explained; gaps never net across windows.
- A closed period's totals equal its `snapshot_json` forever.
- Interest adjustments only increase a loan; a lower lender balance is
  never booked as negative interest (domain refuses, doc 14 N02).

### A.4 Test plan

- Migration tests from v64, v66, v70: tables created, no row changed,
  journal `unbalanced()` empty, rerun no-op, failure leaves old version.
- Property test: random postings never violate per-currency balance.
- Reconciliation: two opposing gaps produce two open exceptions.
- Period close: posting into a closed month is refused (or posted
  forward), and the month's report is byte-identical before/after.
- Loan: `LoanReconciliation` (doc 14) → adjustment row → debt balance
  equals lender balance; repayments unchanged; journal balanced.

### A.5 Approval

Approved by the owner 2026-12-14. Originally requested:

A.2.1–A.2.4 (all new tables / columns / indexes), and the period-close
policy (block vs post-forward; whether filing tax auto-closes).

---

## B. Brief §4 — Canonical clients (Phase 4)

### B.1 Current state

- No client entity. A client is a free-text string on
  `contracts.client`, `engagements.client`, `hour_entries.client`,
  `invoices.client` (`tables.dart` ~1330–1460) and `withheld_taxes.person`.
- `Contacts` exists for tabs (customers who owe), unrelated to consulting.
- Grouping is by exact string, so "Acme Ltd" and "ACME Ltd " are two
  clients; renaming one invoice does not rename the client elsewhere.
- Payees have a merge model already (`payee_merges`, `payee_merge_moves`,
  `payees_apart`) that is a good template for an undoable merge.

### B.2 Proposed schema (needs approval)

1. `clients`
   - `id` PK, `name` (1–120), `kra_pin` nullable (CHECK format
     `^[AP][0-9]{9}[A-Z]$` when set; verify the format with KRA),
     `email`, `phone`, `default_currency` (3), `default_due_days`,
     `withholding_rate` nullable (basis points), `notes`,
     `created_at`, `archived_at`.
   - Unique `kra_pin` where not null.
2. `client_id` int nullable FK → clients (set null) on `contracts`,
   `engagements`, `hour_entries`, `invoices`, `withheld_taxes`. The text
   columns stay (history, PDFs) and are not dropped.
3. `client_merges` (D4): `id`, `kept_client_id`, `merged_client_id`,
   `merged_at`, `undone_at`, plus `client_merge_moves` (`merge_id`,
   `table_name`, `row_id`) so an undo restores exactly the rows moved.
   Undo allowed for 30 days and recorded as a reversal (a new row with
   `undone_at`), never by deleting history. A merge is refused when both
   clients have different non-null PINs.

### B.3 Backfill (migration)

- In one transaction, for each table, collect distinct `trim(client)`
  strings. Create one client per **exact trimmed string** (case kept).
  Set `client_id` on rows whose `trim(client)` matches.
- **No automatic merging of similar names** ("Acme", "ACME Ltd"). The
  app lists likely duplicates (case/spacing/punctuation-insensitive
  match) as suggestions; only the person merges (D4).
- Idempotent: rows that already have `client_id` are skipped; a client
  with the same exact name is reused.
- Non-destructive: no text column changed or dropped.

### B.4 Invariants

- Every consulting row with a non-empty client string has a `client_id`
  after migration; the string is unchanged.
- Sum of invoiced / collected per client equals the totals by the old
  string grouping immediately after backfill.
- A merge followed by undo restores every moved row exactly.

### B.5 Test plan

- Migration from v70 with "Acme Ltd", "Acme Ltd " and "ACME LTD": two
  clients (trim makes the first two equal); "ACME LTD" stays separate and
  appears only as a suggested duplicate.
- Rerun no-op; totals per client equal old string totals.
- Merge blocked on different PINs; undo within 30 days; refused after.

### B.6 Approval

Approved 2026-12-14 (B.2 and the backfill). Open: whether
`withheld_taxes.person` joins.

---

## C. Brief §4/§5 — Invoice accounting and payment reconciliation (Phase 5)

### C.1 Current state

- `invoices` / `invoice_lines` / `invoice_payments`; an invoice creates a
  credit sale (`sale_id`) that holds what is owed. Creation is not one
  transaction (CW-03).
- Number: `DocumentSettings` formats `<prefix>INV-0018`
  (`lib/src/domain/documents/document_settings.dart:108`); no unique
  constraint (CW-06), not per year.
- Non-KES invoices are outside AR in the books (CW-04).
- WHT credit is created only on full payment (TX-12); certificate is a
  date on the invoice (`certificate_on`) and a number on
  `withheld_taxes`.
- Payments auto-match exact amount + name; no unapply (CW-10/11).
- Retainers: `contracts.fee_minor`, `invoice_day`; invoices made by the
  user.

### C.2 Proposed changes (needs approval)

1. Invoice numbering (D5): `invoice_series` (`year` PK, `next_number`)
   per space DB; `invoices.number` UNIQUE; number assigned inside the
   create transaction; creating with an existing idempotency key
   (`invoices.request_id` text UNIQUE) returns the existing invoice.
   Format `INV-YYYY-NNN`. Existing numbers are kept as issued.
2. Atomic create: invoice, lines, credit sale and hour/milestone locks in
   one transaction (no schema).
3. Retainers (D7): a draft invoice (`invoices.status` `draft|issued|void`,
   default `issued` for existing rows) generated 3 days before
   `invoice_day`; only Issue assigns the number.
4. Multi-currency AR: `invoices.fx_rate_micros` and `kes_amount_minor`
   at issue for reporting; realised FX difference on payment posted to
   an FX gain/loss account. Approved with §D (2026-12-14).

### C.3 Payment reconciliation (D3)

- Shortfall on a payment is classified by rule: if
  `|shortfall − round(5% × invoice gross)| ≤ 100` minor units (KES 1),
  offer "Tax withheld"; else offer part payment or bank charge. The 5% is
  `TaxPack.withholdingRate` (named, "verify with KRA").
- WHT becomes a receivable/credit at payment time, not at full payment
  (TX-12): `withheld_taxes.invoice_payment_id` FK.
- Missing certificate flagged 30 days after the payment (a query; no
  schema beyond the FK).
- Unapply: deleting an `invoice_payments` row reverses its journal
  entry with a reason (needs A.2.3).

### C.4 Invariants

- Invoice numbers unique per space; a retry never makes a second
  invoice.
- Owed = gross − applied payments − recognised WHT, per invoice, and
  the sum over invoices equals AR in the books for every currency.
- WHT offered only within the ±KES 1 band.

### C.5 Test plan

- Concurrent/double create with the same `request_id` → one invoice.
- Year rollover → `INV-2027-001`.
- Payment 95,000 on 100,000 → "Tax withheld" offered; 94,000 → not.
- USD invoice: AR in KES at issue rate; payment at CBK rate of the
  receipt day; FX difference posted.
- Certificate flag appears on day 30, not day 29.

### C.6 Approval

Approved 2026-12-14 (C.2.1, C.2.3, C.2.4, C.3 FK, realised FX), with §F.
Unapply depends on A.2.3 (not approved): use an explicit reversal row on
`invoice_payments` instead until §A is approved.

### A.6 Schema version 81 — approved 2026-12-14, built

**Approval (2026-12-14), verbatim: "Go with recommendations".** v81 is one
step, `_addLedgerControls` (v80 → v81), items 1–7 below. Period close
policy: **post-forward** (a dated correction in the current open period,
referencing the original; the closed period is never rewritten).

**As built** (`lib/src/data/database/app_database.dart`,
`test/data/ledger_controls_migration_test.dart`): items 1, 2, 3, 5, 6, 7
as tabled; item 4 adds `journal_entries.reason`. Two deviations, reported
to the owner:

- `reverses_entry_id` is not added: `journal_entries.reverses` has
  linked a reversal to the entry it cancels since before v71; a second
  column would say the same thing twice.
- The partial unique index `(source, source_id) WHERE reversed_at IS
  NULL` is **not created**. Several live entries per source are by
  design (a consulting invoice posts one entry per event and currency
  under its invoice id; a cross-currency transaction posts a transaction
  and an exchange entry), so the index would refuse ordinary postings on
  any file where the check happened to pass. The step runs the
  duplicate-live check and records its result (`indexCreated: false` and
  each source with more than one live entry) under the app setting
  `ledger.v81.journalSources`; nothing is deleted.
- **Superseded by v82 (owner approved 2026-12-15):** the narrower guard
  on `(source_kind, source_id, currency, memo)` for live entries. The
  table has no `reversed_at` (a reversal is a later row with `reverses`)
  and the currency is on `postings`, so SQLite cannot express it as a
  partial unique index; it is the trigger `journal_live_duplicate_guard`
  on `postings` with plain indexes `journal_entries_source` and
  `journal_entries_reverses` (`lib/src/data/repositories/journal_guard.dart`).
  Entries with no memo are not checked (as NULLs in a unique index); a
  reversal written before its replacement frees the key, as every repost
  does. The v82 step only reads the journal: if live entries already
  break the key, no guard is made and the setting records
  `indexCreated: false` with `conflictingEntryIds`; otherwise
  `indexCreated: true`. Consulting posting skips a wanted entry it already
  handled in the same run, so a repost neither throws nor double-posts.
  Not yet: surfacing `conflictingEntryIds` in Data health.

**Approved by the owner 2026-12-15 and implemented as schema v84**
(`_addTaxKesColumns`, `lib/src/data/database/app_database.dart`;
`test/data/tax_kes_columns_migration_test.dart`,
`test/domain/tax/tax_kes_conversion_test.dart`, every version → v84 in
`test/data/upgrade_every_version_test.dart`). The three columns are
nullable and additive; existing rows stay NULL ("needs rate"), no rate is
invented. `TaxRepository.setTaxKesRate` stores a rate the person typed or
took from an optional online suggestion, works out the KES amount exactly
(`convertMinor`, BigInt, each currency's minor digits) and refuses to
rewrite a set rate unless the person asks (`replace: true`). The tax
figures (`taxFigures`) count non-KES income at its stored rate and show
the rest per currency as "needs a KES rate; not counted yet". Foreign
costs still stay outside the KES figures.

**Owner decision 2026-12-15: VAT and income tax return due dates stay
unsourced.** The app shows "Verify with KRA" instead of a date and does
not keep VAT or income return obligations
(`TaxObligationsRepository.record` refuses those kinds; the rules list
says the dates are not in a source). Mockup 09 revised accordingly.

**Original proposal (2026-12-15): KES conversion for tax
(§D.2.4).** Statutory conversion to KES needs, per non-KES receipt, the
KES amount and the rate used: two nullable additive columns on
`transactions`, `tax_kes_amount_minor` and `tax_kes_rate_micros`, plus
`tax_kes_rate_source` (text, e.g. "CBK, day of receipt"). No backfill:
existing foreign receipts show "needs rate" until the person enters or
confirms one (D6). The existing `fx_rate_micros` is the person's own
transfer rate and is not reused, so a statutory rate never rewrites it.
Not built; the obligations keep counting non-KES apart as "needs rate"
(`whtCreditsInKes`). Rate source and date rule: verify with KRA.

**Proposal (2026-12-15, needs owner approval): supplier payment link for
reimbursements (release gate §4, doc 18 §8 and §12 item 2).** The October
acceptance test (`test/money_audit/consulting_october_acceptance_test.dart`)
shows that an expense paid on the client's behalf credits Recoverable from
clients at issue (EUR -249.39) but nothing ever debits it, because the
supplier payment (USD 263.35 out of the bank) cannot be linked to the
expense. After the client pays in full the account still shows EUR
-249.39, and the bank outflow sits in a spending category, so the cost is
counted as an expense and the recovery is left hanging. One nullable
additive column, `reimbursable_expenses.transaction_id` (the supplier
payment), with no backfill: the posting then replaces that transaction's
category line with Recoverable from clients (doc 18 §8 table), and a
USD-paid, EUR-recovered difference goes to realised FX. The skipped test
"on behalf: Recoverable from clients clears once settled" is the
acceptance check. Not built; no schema change made.

*Update (release gate §1, 2026-12-15): no schema needed.* The column
already ships in v80 (`_addBooksLinks` adds
`reimbursable_expenses.transaction_id`); only the code to write and post
it was missing. Built in doc 13 run 49 (`linkExpensePayment`, commits
2db0be7 and 0aefe30). A cost paid in one currency and recovered in
another clears in both currencies on the issue day; the functional
difference is **not** taken to realised FX, because the person types the
recovery amount (owner default 2) and the app cannot tell a rate move from
a markup: it stays on Recoverable from clients in KES and is listed as a
posting gap to resolve (doc 18 §8, policy 3). The acceptance test can be
switched on by linking each supplier payment, with a rate on it, before it
is settled; it is the acceptance agent's file and was left as it is.

**Approved by the owner 2026-12-15 and implemented as schema v85**
(`_guardNullMemoEntries`, `lib/src/data/database/app_database.dart`;
`createJournalGuard` / `journalGuardConflicts` in
`lib/src/data/repositories/journal_guard.dart`;
`test/data/null_memo_guard_migration_test.dart`, every version → v85 in
`test/data/upgrade_every_version_test.dart`). Key for live entries:
source kind, source id, `account_id` (`IS`), memo or empty, posting
currency. The step reads first: with conflicts it keeps the v82 trigger,
touches no row and records `v85: {indexCreated: false,
conflictingEntryIds}` under `ledger.v81.journalSources`; otherwise it
replaces the trigger and records `indexCreated: true`. The v82 functions
stay for the v82 step (`createJournalGuardV82`).

**Answer to the open question (from the code):** yes, one legitimate
path posts two live exchange entries for one transaction in one currency
and account. A transaction that moved in another currency than its
account posts its account-side exchange entry (`_postOne` with
`accountSide`: money account against Currency exchange), and if it is also
one side of a cross-currency own transfer through Money in transit,
`_exchange` posts a second exchange entry (transit against Currency
exchange, plus Exchange cost on the money out), both under its id, in the
account's currency, on its account; on the money-in side both are dated
the same. So exchange entries also compare the posting account, leaving
out Currency exchange, which both share: a second copy of either entry is
still refused (it repeats the money-account or transit posting).
Revaluation entries (`_revalued`, keyed by account id) are made at read
time and never stored, so they are outside the guard.

**Original proposal (release gate §2, 2026-12-15).**
Entries with no memo (every transaction, exchange, opening and balance
entry) are outside `journal_live_duplicate_guard`, so the database does
not refuse a second live copy of them; only the repost code keeps one per
source. Proposed v84 step `_guardNullMemoEntries`, one transaction,
idempotent, no row rewritten:

1. `DROP TRIGGER IF EXISTS journal_live_duplicate_guard` and recreate it
   with `COALESCE(o.memo, '') = COALESCE(n.memo, '')` and
   `o.account_id IS n.account_id` in the join, and without
   `n.memo IS NOT NULL`, so the key is (source kind, source id, account,
   memo-or-empty, posting currency) for live entries.
2. Run `journalGuardConflicts` with the same key first; if any live pair
   already breaks it, keep the v82 trigger, record
   `ledger.v84.journalSources` = `{indexCreated: false,
   conflictingEntryIds}` and delete nothing.
3. Tests: every version 1 … 83 → 84; a second live transaction entry in
   the same currency and account is refused; a reversal before its
   repost frees the key; rebuild twice adds nothing; existing duplicates
   leave every row unchanged.

Open question for the owner: whether one transaction may legitimately
post two live exchange entries in one currency and account (cross-currency
transfer and account-side entries share `source_kind = exchange`); the
conflict check in step 2 answers it on real files before the guard is made.

**Approved by the owner 2026-12-15 and built as schema v86**
(`_addTaxObligationAmendments`; `TaxObligationsRepository.amend`,
`history`, `effectiveByObligation`, `excessByObligation`;
`test/data/tax_obligation_amendments_test.dart`). As proposed, plus
`previous_minor` (the figure the amendment replaces) so each row reads
from what to what on its own; a filed obligation's amendment appends the
amended return to the reason. Data only: no approved place to show the
history yet (mockup 09 has none).

**Tax applicability (owner decision 2026-12-15):** tax shows only in a
Business space or where the person turned it on (`taxApplies`,
`TaxSettings.optedIn`, stored under `tax.settings`). No control sets
`optedIn` yet; it needs an approved mockup, so Personal-only and student
users see no tax.

**Mockup 23 (posting gaps), awaiting approval:** `mockups/23-posting-gaps.png`
from `gen23.js`.

Original proposal: auditable tax obligation amendments. `tax_obligations` is
unique on `(kind, period)` and `record` never changes a kept row (TX-11),
so a corrected figure for a period (an amended return, a reclassified
income line, a pack correction) has nowhere to go but a silent rewrite,
which is refused. Proposed step `_addTaxObligationAmendments` (the next free schema version; v84 is taken by the KES columns), one
transaction, additive, no backfill, no row rewritten:

1. New table `tax_obligation_amendments` (`id`, `obligation_id` →
   `tax_obligations.id`, `amount_minor` (the new figure, KES),
   `pack_version`, `reason` (required, not blank), `amended_at`,
   `amended_by`, `supersedes_id` (the previous amendment, nullable)).
2. The figure owed for a period is the latest amendment's, else the
   obligation's own; the original row and every amendment stay, so each
   period's history reads in order (who, when, why, from what to what).
3. A filed obligation can only be amended with a reason that names the
   amended return; allocations stay on the obligation and are re-checked
   against the amended figure (an excess becomes credit, never deleted).
4. Tests: every version → the new one; amend twice and read the chain; filed
   amendment needs a reason; allocations past an amended-down figure are
   credit; `record` with a newer pack still never rewrites.

No UI is proposed with it: mockup 09 shows obligations by period but no
amend control, so one would need an approved mockup first.

**Mockups awaiting owner approval (2026-12-15), no app UI built:**
`docs/audit/mockups/09-tax-centre.png` revised with D "Mark filed" and
E "Create instalments" (and the return and VAT dates as "Verify with
KRA"); `20-create-engagement.png` (client, projects, currency, day or
hourly rate, billing basis, optional retainer; existing columns only);
`21-retainer-invoice-link.png` (06 C: link a drafted invoice to a
schedule month through `RetainerSchedulesRepository.linkInvoice`);
`22-mark-paid-proof.png` (17: photo or PDF receipt next to the pasted
message, view and remove, kept locally and encrypted; one file per
payment as `plan_payments.proof_document_id` allows). Generated by
`docs/audit/gen09.js`, `gen20.js`, `gen21.js`, `gen22.js` with
`docs/audit/mockkit.js`.

**Superseded: schema v86 (`reimbursable_expenses.transaction_id`).** The
column exists since v80 and the Books work links it
(`linkExpensePayment`, commits 2db0be7 and 0aefe30); no v86 is made.

**Salary "No" on Home:** no schema needed (coordinator, 2026-12-14): kept
in the space's app settings under `home.notSalary` (transaction ids),
like `ledger.v81.journalSources`. Built in doc 13 run 37.

The original proposal follows.

The rehabilitation run was told to stop any item that needs schema beyond
v80 and propose it here. Every part of §A does, so **none of §A is built**;
the approved design above stands, and this is the migration it needs.
Also included, because they need tables too: mark a plan item paid
(mockup 17), the tax obligations of §D.2, and two client-workspace gaps.

One step, `_addLedgerControls` (v80 → v81), in one transaction, each part
`CREATE ... IF NOT EXISTS` / `_addColumnIfMissing` (idempotent, rerun is a
no-op), no row rewritten, no backfill except none-by-design:

| # | Change | For | Backfill |
|---|---|---|---|
| 1 | `debt_interest_adjustments` (A.2.4: `debt_id` FK cascade, `on_date`, `amount_minor` CHECK > 0, `reason` NOT NULL CHECK length > 0, `lender_balance_minor`, `app_balance_minor`, `created_at`) | N02 loan check (mockup 03): one dated interest adjustment with a required reason; repayments untouched; Dr loan interest / Cr loan | none |
| 2 | `reconciliation_exceptions` (A.2.1, unique `(account_id, period_start, period_end)`) | gaps as individual items, never netted | none; created by the next balance check |
| 3 | `period_closes` (A.2.2, `period` unique) | period close; **post-forward, approved 2026-12-14** | none |
| 4 | `journal_entries.reason`, `journal_entries.reverses_entry_id`, partial unique index `(source, source_id) WHERE reversed_at IS NULL` | LG-04/LG-07 | none; the index is created only after `unbalanced()` and a duplicate-live check pass, otherwise the step records the duplicates for the report and skips the index (never deletes) |
| 5 | `plan_payments` (`id`, `recurring_id` FK cascade, `due_on`, `amount_minor` > 0, `paid_on`, `account_id` nullable, `reference`, `proof_document_id` FK set null, `status` `waiting|matched|final`, `matched_transaction_id`, `note`, `created_at`, `undone_at`) | mockup 17 mark paid without a transaction (owner defaults 1–7) | none |
| 6 | `tax_obligations`, `tax_payment_allocations`, `categories.income_class` (D.2.1–3) | §D obligations and allocation | none; `income_class` prompts, never defaulted |
| 7 | `client_merge_dismissals` (`client_a`, `client_b`, `dismissed_at`, PK pair) and `retainer_schedules` (`engagement_id`, `period`, `amount_minor`, `currency`, `invoice_id`) | mockup 05 "Not the same" kept; mockup 06 C | none |

Transfer FX (§A, own transfers between currencies) needs no table:
`transactions.fx_rate_micros` / `fx_rate_currency` exist since before
v71. It is not built in this run; it belongs with the ledger step so a
transfer's realised FX is posted with the same controls.

Tests the step must pass before merge: the every-version upgrade test
(1 … 80 → 81), rerun no-op, a failure mid-step leaves v80, row counts
and the journal unchanged by the upgrade, and the A.4 test plan.

**Asks the owner:** go-ahead for v81 as one step (or split 1–4 / 5 / 6 /
7), and the period-close policy (block or post-forward).

---

### A.7 Schema version 87 — approved 2026-12-15, built

**Approval (owner, 2026-12-15):** one migration, all additive and
nullable, no backfill guesses, no existing row changed; mockups 24 and 25
approved for build. One step, `_addFilingRatesAndCertificates` (v86 → v87,
`lib/src/data/database/app_database.dart`), in one transaction, safe to
run twice:

1. **Projects with their own rate without a contract.** `contract_projects`
   keeps `contract_id NOT NULL`, and SQLite cannot drop a NOT NULL in
   place, so changing it would need a table rebuild. The least invasive
   additive design is a small table beside it, **`engagement_projects`**
   (`id`, `engagement_id` → `engagements.id` on delete cascade, `name`,
   `rate_minor` nullable with `CHECK (rate_minor IS NULL OR rate_minor >
   0)`, `created_at`): a nullable rate on the engagement's project, null
   meaning the engagement's rate. Plus **`hour_entries.engagement_project_id`**
   (nullable, no foreign key, like `hour_entries.project_id`). No row is
   written by the migration.
   - Billing (`ConsultingBillingRepository.projectRateOn`, `logTime(...,
     engagementProjectId:)`): an entry logged against a project snapshots
     the project's rate when set, otherwise the engagement's day or hourly
     `billing_rates` row in force that day, in the engagement's currency
     and unit; an hourly rate is snapshotted as a rate for 60 minutes, so
     invoice pricing (which reads snapshots) is unchanged. Entries without
     a project are priced exactly as before; issued and drafted invoices
     keep their snapshots, so their totals cannot change.
   - Mockup 20 B: "Projects" on the Create engagement screen (day and
     hourly bases): name and an optional own rate ("Empty: the engagement
     rate"), Add project, remove. The time entry sheet offers the
     engagement's projects.
2. **Tax filing details:** **`tax_obligations.kra_acknowledgement`**
   (nullable text). The filed date already has a column, `filed_at`
   (set by Mark filed to the "Filed on" day), so no second date column is
   added. The migration copies a non-blank, trimmed `acknowledgement` from
   a readable `tax.filed.<id>` app setting into an empty column only; the
   setting is **kept** (it also holds the history of undone filings) until
   the migration is verified in the field. Mark filed writes both; reads
   prefer the column. Mockup 09 D: the obligation row reads "filed 12 Jun
   2026 · KRA ack …".
3. **WHT certificate KES amount:** **`invoice_payments.certificate_base_minor`**
   (nullable), on the withheld-tax row the certificate documents. When it
   is set on a foreign-currency invoice, the Books post the withholding as
   received in the functional currency at that amount (doc 18 §6.5, owner
   policy: WHT credit valued at the documented amount); the receivable is
   relieved at carrying value and the difference is realised FX (golden
   case: certificate KES 9,695.40, FX loss KES 29.04). The gap disappears.
   `setCertificateAmount` fills an empty amount only; a different amount
   later is refused, never overwritten. Mockup 23 B: "KES on the
   certificate" and Save amount on the invoice's "Books need one thing".

Tests: `test/data/schema_v87_migration_test.dart` (v86 file: every value
unchanged, acknowledgements copied, blank/unreadable settings skipped,
settings kept, idempotent), `test/data/upgrade_every_version_test.dart`
(1–86 → 87, balances unchanged), `test/money_audit/engagement_project_rates_test.dart`,
`test/money_audit/wht_certificate_amount_test.dart`.

## D. Brief §5 — Fiscal and tax (Phase 3)

### D.1 Current state

- `TaxPack` (`lib/src/domain/tax/tax_pack.dart`) holds rates, thresholds
  and dates with sources; shipped in the app, never fetched. Good basis
  for D8.
- `tax_estimate.dart` estimates TOT / income tax for the display
  currency; findings TX-01..TX-16 (doc 04) stand: TOT eligibility by
  "services" flag instead of statutory exclusions (TX-01), non-KES
  dropped (TX-03), payments allocated by pay month (TX-05), only two
  months owed (TX-06), VAT not accounted (TX-08), history recomputed with
  today's pack (TX-11).
- Savings withholding (15%) now a named constant set (doc 14 N04).

### D.2 Proposed schema (approved 2026-12-14)

1. `tax_obligations`: `id`, `kind` (`tot|vat|instalment|income|wht`),
   `period` (`YYYY-MM` or `YYYY`), `due_on`, `amount_minor` (KES),
   `pack_version` (the pack it was computed with), `computed_at`,
   `filed_at`, `status`. Unique `(kind, period)`.
2. `tax_payment_allocations`: `transaction_id` FK, `obligation_id` FK,
   `amount_minor`. A KRA payment is allocated to obligations explicitly
   (oldest first suggested; person confirms), never by pay month (TX-05).
   Overpayment stays as a credit row (TX-10).
3. `categories.income_class` nullable (`professional|rent|goods|other`)
   for TOT eligibility (TX-01); existing services spaces get a prompt,
   never a silent default.
4. KES model (D6): store `kes_amount_minor` and `cbk_rate_micros` on
   receipt for non-KES income; the rate source is "CBK, day of receipt,
   verify with KRA". Without a rate the entry is shown as "needs rate",
   never dropped (TX-03/04).

### D.3 Invariants

- Each obligation is computed with the pack version stored on it; a
  new pack never changes a filed period (TX-11).
- Sum of allocations ≤ payment; unallocated is a credit.
- All statutory numbers come from `TaxPack` named fields with a source
  and "verify with KRA/accountant" note (D8).

### D.4 Test plan

Doc 10 §5 fixtures: late payment to the right period; old unpaid TOT
stays owed; credit carried; WHT receivable; USD income converted at the
receipt-day rate; filed period unchanged after a pack update.

### D.5 Approval

Approved by the owner 2026-12-14. Originally requested:

All of D.2. Statutory values to verify with KRA (kra.go.ke was not
reachable from the build network): TOT rate and band, VAT threshold,
WHT 5% on professional fees and its KES 24,000 threshold, instalment
dates and trigger, WHT 15% on interest, 5% SACCO dividends, exempt
infrastructure bonds, KRA PIN format.

---

## F. Consulting billing schema (doc 16) — approved 2026-12-14

Requirements in `16-consulting-billing-requirements.md`. The calculation
core already exists as pure domain code
(`lib/src/domain/consulting/billing/`, October fixture in
`test/money_audit/consulting_october_fixture_test.dart`); these tables
persist it. One migration step per group, each transactional, idempotent,
non-destructive, tested from the current version and from v60.

| Group | Tables / columns | Notes |
|---|---|---|
| Clients | `clients`, `client_merges`, `client_merge_moves`; `client_id` FKs (§B) | Backfill exact trimmed names; no similar-name merge |
| Engagements & projects | `engagements.client_id`; `contract_projects` reused; `projects` per client | Many projects per client |
| Rates | `billing_rates` (`engagement_id`/`project_id`, `unit` day/hour/retainer/fixed, `amount_minor`, `currency`, `minutes_per_day`, `effective_from`) | Effective-dated; never edited in place once used |
| Timesheets | `hour_entries` gains `task`, `client_id`, `engagement_id`, `timer_started_at`, `approved_at`, `rate_snapshot_minor`, `rate_currency`, `minutes_per_day_snapshot` | Exact minutes; billed lock via `invoice_id` (unique per entry) |
| Expenses | `reimbursable_expenses` (supplier, date, original amount/currency, tax part, discount, receipt document id, payment status, eligible, reimbursed amount + source, status); `expense_allocations` (expense → invoice line) | Many → one line; unique per expense; recoveries ≠ revenue |
| Invoices | `invoices` gains `status` (draft/issued/void only; paid/part/overdue derived), `request_id` UNIQUE, `service_from/to`, `reference_currency`, `fx_rate_micros`, `fx_source`, `fx_date`; `invoice_series` | Atomic issue; `INV-YYYY-NNN` per space |
| Payments | `invoice_payments` gains `reverses_id`; `invoice_write_offs` (amount, reason, on, reversed_on, reversal_reason); `credit_notes` + lines; `client_receipts` with `client_receipt_entries` ("paid outside an invoice") | Status derived (§16.9); nothing deleted |
| FX | `fx_snapshots` (from, to, rate_micros, date, source) referenced by invoices and payments; realised gain/loss posted on settlement | Missing rate = error |
| eTIMS & package | `etims_documents` (invoice id, reference, date, amount, currency, document id, matched component); `invoice_package_items` (invoice id, document id or generated kind, position, included) | Never revenue; originals preserved |

### F.1 As built (schema 71–79)

| Step | Group | Built |
|---|---|---|
| 71 | Clients | `clients` (KRA PIN shape CHECK, partial unique PIN), `client_merges`, `client_merge_moves`; `client_id` on contracts, engagements, hour_entries, invoices, withheld_taxes. Backfill: one client per exact trimmed name (case kept); `withheld_taxes` not backfilled (§B.6 open) |
| 72 | Projects | `contract_projects.client_id` from its contract (projects reused, as §F says) |
| 73 | Rates | `billing_rates` (client/engagement/contract/project, unit, amount, currency, minutes per day, `effective_from` yyyymmdd) |
| 74 | Timesheets | hour_entries: contract/engagement links, task, timer, approval, `rate_id` + rate snapshot; triggers: a used rate cannot be edited, an entry cannot move to a second invoice |
| 75 | Expenses | `reimbursable_expenses`, `expense_allocations` (PK expense: billed once) |
| 76 | Invoices | status draft/issued/void (existing rows issued), `request_id` unique, service period, reference currency + FX columns, `series_year/number` unique, `invoice_series`; fee lines carry minutes/rate snapshot |
| 77 | Payments | invoice_payments `kind`, `reverses_id`, `reason`; `invoice_write_offs`, `credit_notes` + lines, `client_receipts` + entries (an entry settled outside an invoice cannot be billed, trigger); `withheld_taxes.invoice_payment_id` |
| 78 | FX | `fx_snapshots` (purpose fees/reimbursement/settlement/statutory, source, typed figure and direction, confirmed at), `preferred_fx_rates` (client/engagement, effective-dated); invoices `fx_snapshot_id` + `reimbursement_fx_snapshot_id`; payments settlement `fx_snapshot_id` + `statutory_fx_snapshot_id` (doc 16 §5.1). The reference currency is the space's base currency, never a fixed KES |
| 79 | eTIMS & package | `etims_documents`, `invoice_package_items`, `client_package_defaults` (owner default 6) |

Deviation (not material): invoice numbers are unique only for series
numbers; numbers issued before the series were never checked and may
repeat, so a unique index on all numbers could fail the upgrade. The
journal for consulting invoices is read-time (`invoicePostings`), like
the business books; issuing on the new path does not yet create the
legacy credit sale, so Books does not show these invoices until the
ledger checkpoints wire them. Sync: consulting tables are not shared
(share log covers accounts, categories, transactions, budgets), so older
peers are unaffected. Backup: whole-database snapshot, so the new tables
are included; an older backup upgrades through these steps.

## E. Phase status

| Phase | Status on this branch |
|---|---|
| 1 Personal finance integrity | N01, N03, N04 done; N02 domain done, persistence awaits approval (A.2.4) |
| 2 Ledger integrity & reconciliation | Approved 2026-12-14; schema v81 built (doc 13 run 33) |
| 3 Fiscal & tax | Approved 2026-12-14 (working assumptions, verify-flagged); not started |
| 4 Canonical clients | Schema done (v71: clients, merges, backfill by exact trimmed name; v72 projects' client). Merge/undo UI not started |
| 5 Invoice accounting & payment reconciliation | Schema done (v73–v79); `ConsultingBillingRepository` runs the October fixture end to end against the database (draft → atomic issue → part payment → rest with WHT; forfeit/reversal; payment reversal). PDF/package and screens not started |
| 6 Personal UX | Mockups approved; implementation not started |
| 7 Consulting UX | Mockups 04–09 approved; not started. Timesheet entry/timer/views, invoice template/branding settings, invoice package builder and payment-status screens await mockups |
| 8 Production readiness & regression | Not started |
