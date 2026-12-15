# 12 — Acceptance criteria (definition of done)

These are the owner's 16 criteria. Status is as of 2026-12-14 on branch `feat/financial-and-consulting-rehabilitation` (from `dev`, which includes PR #610 money correctness and PR #612 money phase 2). Test evidence is doc 13, this branch's runs only.

| # | Criterion | Measurable check | Tests / findings | Status |
|---|---|---|---|---|
| 1 | All posted journal entries balance | `flush` refuses an unbalanced entry; property test over `postJournal`; `unbalanced()` empty after upgrade | LG-01, AR-04; PR #610; 09 §4.5 | **Partly** (enforced on write; legacy entries not yet handled) |
| 2 | Financial totals reconcile across relevant screens | Cross-screen month test over every consumer in 01 §4, with and without a filter, before and after `JournalKeeper.idle` | AR-01, AR-02, AR-03, PF-10; PR #610 test | **Partly** (test added; role-only consumers remain) |
| 3 | Internal transfers do not inflate income or expenses | Golden transfer pairing; own-moves case; P2P money in not income | `golden_scenario_test.dart`, `case_totals_test.dart`; PF-09, LG-11 (PR #612) | **Met** (money_audit 37 passed, doc 13 run 1) |
| 4 | Loans, repayments and interest are correctly classified | Golden: income 100,000 with a bank loan; expenses 25,500; debt 10,000 | PF-01, PF-02, PF-03 (PR #612); PF-04, PF-11; N01, N02 (doc 14) | **Partly** (golden assertions pass, doc 13 run 1; historical interest reconciliation approved 2026-12-14 with doc 15 §A, not built yet, N02) |
| 5 | Spending recommendations respect known liquidity | With no goals and 2,000 on hand, safe-to-spend ≤ 2,000; fees reduce the budget | PF-05, PF-08; PR #610 | **Met** |
| 6 | Unknown balances are explicitly communicated | With an unknown opening, net worth, on hand and available all show "incomplete", never 0 | PF-06, 08 §3 | **Partly** (On hand yes; net worth no) |
| 7 | Tax obligations reconcile with payments and credits | Doc 10 §5 fixtures: late payment goes to the right period; old unpaid stays owed; credits carried; WHT receivable | TX-05, TX-06, TX-10, TX-12; `tax_obligations_test.dart`, `tax_test.dart` (doc 13 run 42) | **Partly** (TOT obligations kept with pack version; explicit oldest-first allocation; old unpaid stays owed; credit carried. Run 48: TOT eligibility by income class and band, resident WHT 5% with the KES 24,000 monthly exemption, VAT 16% / KES 5M line and the instalment schedule computed in `tax_obligation_rules_test.dart`. Owner decision 2026-12-15: VAT and income return due dates stay unsourced, shown as "Verify with KRA" and never kept as obligations (refused in `TaxObligationsRepository.record`). Schema v84: non-KES income counts at the KES rate the person stored, otherwise "needs rate" (`tax_kes_columns_migration_test.dart`, `tax_kes_conversion_test.dart`). Not yet: instalment obligations kept (mockup 09 E awaiting approval), WHT receivable against obligations) |
| 8 | Existing user data survives migrations | Tests from start versions 2, 12, 13, 38, 64; pre/post snapshot diff only where allowed; failure leaves the old version | 09 §2, §5, §7; LG-08 | **Partly** (versions 1, 3-11, 14-37, 39-63 covered; no position check) |
| 9 | Every financial metric is traceable | Each figure maps to one formula (doc 08) and posted entries; reversals carry a reason; past periods reproducible | AR-07, LG-03, LG-05, LG-07 | **Not met** |
| 10 | Consultants can manage engagements from client workspaces | A client record by id; contracts, jobs, hours and invoices under it; tabs for mixed businesses | CW-01, CW-02, UX-01; `client_workspace_test.dart`, `consulting_clients_test.dart` | **Partly** (client workspace by id with KRA PIN, balance per currency, engagements, invoices, hours, payments and activity; engagement detail; manual merge with 30-day undo. Not yet: contracts list; retainer schedule built (run 43); "not the same" is now kept, doc 13 run 35) |
| 11 | Billable work flows directly into invoices | Unbilled hours and milestones appear on the client's invoice; lock can't double-bill; rebillable costs selectable | CW-05, CW-07; `invoices_test.dart` | **Partly** (hours and milestones flow; CW-07 and CW-05 open) |
| 12 | Payments can be reconciled without duplicate entry | Exact match automatic; one certificate entry; same-currency grouping; unapply; WHT recorded without a rate | CW-09, CW-10, CW-11 | **Partly** (exact auto-match works; run 49: one receipt pays several invoices of one client, all or none, within its amount (`payInvoices`); CW-09 sets are one currency; unapply is a reversal with a reason; foreign client credit, refunds and credit applied post without gaps. Open: WHT with no KES certificate amount stays a posting gap, not shown in the UI) |
| 13 | Client profitability is calculated consistently | Client P&L = invoiced − rebilled − attributed costs, equal across report and client page | CW-12, CW-04 | **Not met** |
| 14 | Common workflows are demonstrably simpler | Doc 05 §2 targets met: new client < 30 s, expense < 10 s, time entry < 10 s, payment in 1 action | CW-01, doc 05 §2 | **Partly** (invoice and payment targets met; client, expense and free time entry missed) |
| 15 | All relevant regression tests pass | Full suite green; money_audit with no finding skips left for shipped fixes | doc 13 run 44: full `tool/check` 4941 passed, 0 failed, 193 skipped (screenshots + Firefly only); accessibility 2321 passed, contrast 1008/1008; directory shards 4941 passed | **Met** for this branch so far (re-checked in run 44) |
| 16 | Remaining limitations are documented | Each open finding has ID, status and roadmap item | docs 00–13; doc 11 | **Met** |

Summary: 4 Met, 11 Partly, 1 Not met.

**Schema v81 approved (2026-12-14), verbatim: "Go with recommendations".**
One step, `_addLedgerControls` (v80 → v81), doc 15 §A.6 items 1–7;
period close post-forward (a dated correction in the open period with a
reference to the original; a closed period is never rewritten). Built in
doc 13 run 33; the unique live-entry index is held back (doc 15 §A.6).

## Personal Space mockups (01–03), this branch

| Mockup | Built (no schema beyond v80) | Not yet (needs v81 or later) |
|---|---|---|
| 01 Personal home | "Needs you" first on Home: money in not sorted (Sort), "Is this your salary?" for a candidate payday with Yes (files it as Salary) or No (asks what it was; nothing filed), book balance off (Check); "All sorted" otherwise (`needs_you_test.dart`). Safe to spend and Due soon were already on Home | "No" is remembered in app settings `home.notSalary`; Home stops asking (doc 13 run 37) |
| 02 Account review | Each account on Balances shows "N to sort" (entries with no category, counted as Activity's "no category" filter counts them) and "Old balance" when its balance was last seen over 30 days ago; the account sheet opens Activity on those entries (`data_health_test.dart`). Categorising, splits and payee rules use the existing Activity, Split and Payees screens | Inline category chips and personal/business/split per row (B, C), "make a rule" from the row, ranking accounts by open items (kept to the existing order: no navigation or list redesign) |
| 03 Reconciliation centre | Already there: Balance check lists each gap per account on its own with its likely cause and a fix (never one net gap) and accounts that match. Added: Data health (duplicate records and one-sided transfers counted from the gaps; no transaction without an account, enforced by the schema) and a "Not available yet" card (`data_health_test.dart`) | Built on v81 (doc 13 run 34): loan check with one dated interest adjustment and a required reason, Still waiting / Ignore kept per gap, close a month with a snapshot. Post-forward reposts with a journal reason and transfer FX at the kept rate built (runs 38–39). 03 B built (run 40): the gap sheet has "On the account, not in your book" with Add it (the existing Add what's missing sheet) and "In your book, maybe not on the account" with Delete per entry; Delete needs a reason and goes through Recently deleted (`deleted_transactions`) with the reason kept and shown, restorable for 30 days |

## Supporting criteria

| Check | Findings | Status |
|---|---|---|
| Δ net worth = net income for the golden month (74,500) | PF-02, PF-14 | Met (golden test passes, doc 13 run 1) |
| One live journal entry per source; reversal reason stored | LG-04, LG-07 | Not met |
| Business book history stored and reversible | LG-05, LG-06 | Not met |
| Reconciliation gaps listed as items, never netted | LG-02 | Partly (each gap kept on its own with Still waiting / Ignore, doc 13 run 34) |
| Closed periods reproducible | LG-03, TX-11 | Not met |
| Tax regime correct for Kenyan fixtures (TOT eligibility, VAT, KES) | TX-01, TX-02, TX-03, TX-08 | Partly (run 48): TOT above KES 1M up to KES 25M and never professional fees or rent, gating the kept TOT obligation; VAT 16% and the KES 5M line; owner values in the pack, verify with KRA. KES conversion: schema v84, stored rate per receipt or "needs rate" |
| Invoice creation atomic; numbers unique | CW-03, CW-06 | Not met |

## Consulting billing criteria (doc 16)

| Check | Evidence | Status |
|---|---|---|
| October fixture: 22 days, EUR 1,569.39, KES 231,233.92, eTIMS = fees, no extra revenue | `test/money_audit/consulting_october_fixture_test.dart` | Met (domain) |
| Rate snapshot unaffected by later rate; no double billing; ½ day exact; missing FX rate is an error | same | Met (domain) |
| Invoice status derived (draft, issued, part paid, paid, overdue, forfeited); reversible forfeit; entry status inherited | same | Met (domain/repository); UI: invoices by status, record payment (chosen day, linked bank/M-Pesa transaction or awaiting a match, cash/withholding/charge/settles shown apart, saved once) and forfeit on a chosen day; payment and write-off reversals with day and reason (`invoices_test.dart`); days showing their invoice status (16 C) pending |
| Payment status kept apart from overdue (part paid and overdue at once, days late) | `consulting_as_at_test.dart` | Met (domain and UI: "Overdue · N days late" shown with part paid, `invoices_test.dart`) |
| Books posting per doc 18: issue at the accounting rate, exchange bridge zero per currency, realised FX apart, WHT at certificate amount, no residue on clearing, reversals exact | `consulting_books_posting_test.dart` | Met: per invoice (derived) and posted into the space journal once, with deterministic identities (`consulting_books_journal_test.dart`); client credits (overpayment, unapplied, applied, refund, approved release) and third-currency receipts posted. UI for credits pending |
| Status and balances as at a date: later payments, reversals and write-offs never change an earlier report | `consulting_as_at_test.dart`, `consulting_october_repository_test.dart` | Met (domain/repository); UI pending |
| Cash received excludes WHT, bank charges and write-offs (October with 5% WHT: EUR 1,503.39 cash, EUR 66.00 WHT) | `consulting_october_repository_test.dart` | Met (repository); UI pending |
| One entry named twice in one bill refused up front | `consulting_october_fixture_test.dart` | Met (domain) |
| Paying outside an invoice is all or nothing (repeated, billed or already-paid entries refused before anything is recorded) | `consulting_october_fixture_test.dart`, `test/data/consulting_screen_support_test.dart` | Met (domain/repository) |
| A write-off takes what was outstanding on its own date; back-dated payments and write-offs are checked against every later day; nothing dated before issue; no reversal before its write-off | `consulting_as_at_test.dart`, `consulting_october_repository_test.dart` | Met (domain/repository); UI pending |
| Billing position (earned, invoiced, cash, WHT, charges, outstanding, written off, realised FX) as at a date; later events excluded | `consulting_october_repository_test.dart` | Met (repository); UI pending |
| A typed rate keeps its exact parsed figure, decimal mark and direction; never re-parsed (`1,234` regression) | `consulting_fx_precision_test.dart` | Met (domain); rate picker UI built (mockup 18 A/B, `test/features/consulting/invoice_rates_test.dart`) |
| No native multiplication before the exact BigInt step (currency digit shifts, fee lines) | `consulting_fx_precision_test.dart` | Met (domain) |
| Supplier costs, reimbursements, currencies, rate snapshots and repository money inputs validated at run time | `test/domain/money/amount_checks_test.dart`, `test/data/consulting_screen_support_test.dart` | Met (domain/repository) |
| Money values checked at run time in every build (no assert-only validation) | `test/domain/money/amount_checks_test.dart` | Met (domain) |
| Typed rates: decimal point or comma explicit, ambiguous commas refused; FX exact past 64 bits; pairs are two known ISO codes; inverse typed rate kept exactly | `consulting_rate_parsing_test.dart`, `consulting_fx_precision_test.dart` | Met (domain and rate picker UI, mockup 18 A/B); settlement panel (18 C) built: amount received, settlement rate (derived, or as typed), invoice-rate value, realised FX equal to `realisedFx`, statutory rate apart with "Verify with KRA" or "Not recorded" (`settlement_test.dart`) |
| Persisted end to end (time entry → issue → payment) on real repositories | `consulting_october_repository_test.dart` | Met (repository); UI pending |
| New-path invoices, payments, WHT, charges, FX and write-offs post once to the Books (no duplicate revenue, receivable or payment) | review item 10 | Partly met: consulting postings are in the space journal (business spaces only; Personal gets none), each once with identity `consulting/<invoice>/<event>:<row>/<currency>`; a linked transaction's income line is replaced by Payments to match (§7.3), so cash and revenue count once (golden, same-currency and reversal tests). Over-allocation across one transaction refused (§7.3 rule 1). Legacy duplicate report (§11) with its screen ("Older invoices", resolve as both real, void the older one or same invoice; `legacy_report_test.dart`); a legacy credit sale resolved as voided or merged is skipped in the Books, "both real" still posts (`legacy_credit_sale_skip_test.dart`); reimbursement basis chosen per expense on Expenses ("Paid on the client's behalf" or "Charged on as income", never defaulted; "Basis not set" stays "to classify" in the Books) and fixed once the invoice is issued (`expense_basis_test.dart`, `expenses_test.dart`) |
| Realistic multi-project fixture (several projects and rates, mid-period rate change, partial days, non-billable time, multi-currency expenses, WHT, part payment, overdue, write-off) | `test/money_audit/consulting_multi_project_test.dart` (synthetic: 2 clients, EUR and USD, 3 projects) | Met (repository); user-facing workflow tests pending with the screens; a real redacted invoice from the owner is still wanted |
| Release gate §4: October invoice end to end (176 h, 22 days, 3 projects, EUR 1,320 fees, USD 263.35 → EUR 249.39 at a typed USD/EUR 0.947, EUR 1,569.39, KES 231,233.92 at 147.34) | `test/features/consulting/october_acceptance_flow_test.dart` (UI: timesheet entry on a project, Expenses approval and basis, engagement → time to invoice → draft → typed rate → issue, online never asked); `test/money_audit/consulting_october_acceptance_test.dart` (reopened file, package PDF text, Books, EUR and KES settlement, P&L / balance summary / billing position, consultant rate over an online one); package in `docs/audit/acceptance/` (`tool/acceptance_package.sh`) | Met, all figures as stated (doc 13 run 47). Open: Recoverable from clients stays EUR -249.39 after settlement because the supplier payment cannot be linked (doc 15 §A.6 proposal, skipped test); no screen to create an engagement |
| Monthly package in < 2 minutes after setup | doc 16 §10 | Not met (screens not built; PDF/package done at repository level) |
| Payment reconciliation screen (mockup 08): reported, received, unmatched and matched states; match and undo as reversals; client credit refund and approved release | `reconciliation_test.dart`, `consulting_books_journal_test.dart` | Met, including 08 A/B: a part payment exactly 5% short offers "Tax withheld (WHT 5%)" (rate marked verify with KRA) and an optional certificate number, kept on a withholding row linked to the payment (`invoices_test.dart`) |
| Invoice package (mockup 14): order, include, eTIMS check, export/share | `package_test.dart` | Met: "Add files, photos or receipts" (14 C) keeps files or a camera photo with the invoice and adds them to the end of the package (`package_test.dart`) |
| Invoice template (mockup 15): identity, payment, terms, note, timesheet layout, repeated header, page n of N | `invoice_template_test.dart` | Met, with an in-screen A4 preview of the latest issued invoice drawn with the template (`invoice_template_test.dart`) |
| Monthly billing (mockup 12 A–C): client and period, found, draft lines with originals, KES split, issue with the next number | `new_invoice_test.dart`, `invoice_rates_test.dart` | Met, with the draft's tax line ("Tax · 0%", no VAT charged, treatment to verify with KRA) |
| Consulting Home (mockup 04): do next (unbilled hours, late invoices, money in to match), owed by age per currency with no conversion, expenses to recharge | `consulting_home_test.dart` | Met: WHT certificates missing/received with "Add number" (04 A/C, `consulting_home_test.dart`) |
| Client workspace (mockup 05): one record by id, KRA PIN (shape checked, shown masked, verify with KRA), balance per currency, activity filter; duplicates suggested only, merge on confirm, exact undo within 30 days | `client_workspace_test.dart`, `consulting_clients_test.dart` | Met: "Not the same" is kept (`client_merge_dismissals`, v81; doc 13 run 35) |
| Engagement detail (mockup 06 A, B): budget, billed and collected in its own currency, hours logged and unbilled, expenses to recharge with receipt state | `client_workspace_test.dart` | Met on v81 (doc 13 run 43): retainer schedule (06 C) with Planned / Sent / Paid from the invoice and "At current pace". Open: automatic draft 3 days before, linking a drafted invoice to its month from the screen |
| Time to invoice (mockup 07): pick unbilled hours and expenses, draft with no number, issue numbers and locks in one transaction | `client_workspace_test.dart`, `consulting_clients_test.dart` | Met (preview and issue are the draft screen; reached from the client workspace, the engagement and the timesheet selection) |

## Exchange rates and receiving currencies (doc 16 §5.1)

Tested in `test/money_audit/consulting_fx_rates_test.dart`:

1. An invoice issues with a manual rate (EUR/KES 147.34) whatever an
   online rate says.
2. Drafting, confirming and issuing work with no network (any HTTP
   client creation fails the test).
3. A new client preferred rate leaves issued invoices unchanged; rates
   cannot be re-confirmed after issue.
4. A suggested rate is overridden freely; only validity is checked
   (empty, zero, negative, NaN, exponent or >6 decimals rejected); a
   rate typed the other way round is stored canonically with the typed
   figure and direction.
5. Reference figures and journal use the approved snapshot.
6. Commercial (fees/reimbursement), settlement and statutory rates are
   kept and traced apart; realised FX is against the commercial rate.
7. Receiving currency is any currency: same as the invoice → no FX;
   a third currency → settlement rate derived from the amounts and FX in
   the base currency; a foreign balance converted later realises FX
   against its weighted-average carrying cost; a non-KES base currency
   works the same. USD, GBP, JPY (0 digits), KWD (3 digits) and UGX
   covered; no currency is assumed.

## Mockup 17 (mark a plan item paid), this branch

Built on v81 (doc 13 run 41): Mark paid sheet (amount, date, paid from incl. "An account not in the app", payee from plan, reference, pasted confirmation as proof, note, "What this does"), status waiting / matched / final, Match now, Confirm as final, Undo as a reversal (`undone_at`, row kept). A later message is matched and counts instead of the mark (tested, no double count). Not yet: a transaction on an in-app account at mark time (needs a link column beyond v81), file/photo proof, arrears carry-forward reading marks.

## Schema v86, tax applicability, posting gaps, October on-behalf (2026-12-15)

- [x] `tax_obligation_amendments` (v86): obligations never rewritten; each amendment keeps who, when, reason, previous and new figure and the amendment it supersedes; the figure owed is the latest amendment's, else the original's; a filed obligation needs the amended return; allocations past an amended-down figure are credit. Data only: mockup 09 has no history or amend control.
- [x] Every version 1–85 → 86 with balances unchanged; an amendment chain leaves the original row byte-for-byte unchanged.
- [x] Tax applies only to Business spaces (selling or consulting) or when the person turned it on (`TaxSettings.optedIn`); Personal-only and student users get no tax reminder, WHT certificate item, Tax card or Tax link. No control sets `optedIn` yet (no approved mockup).
- [ ] Mockup 23 (posting gaps in Books and on the invoice): awaiting owner approval; no app UI.
- [x] October: "on behalf: Recoverable from clients clears once settled" runs and passes with supplier payments linked by `linkExpensePayment` at KES 129.00 per USD; expected value unchanged (0).

## Books adjustments in the journal, closed periods, invoice PDF amounts (2026-12-15)

- [x] Credit sales, credit purchases, stock moves, withheld tax and loan interest adjustments are journal entries with deterministic identities `<kind>/<id>/<event>/<currency>` (e.g. `creditSale/12/sale/KES`), posted through `_JournalWrites` (v82/v85 guard, post-forward) and reposted when the fingerprint of their source tables changes. `Books.of` no longer adds them at read time; reports read them from the journal.
- [x] A change dated in a closed month posts forward to `ClosedPeriods.postingDay` with `journal_entries.reason` naming the month and the original date; the closed month's Books are unchanged. The books read a forwarded reversal together with the entry it reverses, so the closed month keeps its figures.
- [x] No schema change.
- [x] Existing data: on a rich synthetic business (four months, KES and USD, every kind) the books built the old way and the new way agree on every open month and statement line; rebuilding twice adds nothing.
- [x] Each of the five kinds added, edited and deleted inside closed October: October unchanged, the delta in the open period with its reason, trial balance zero, a further rebuild adds nothing (15 tests).
- [x] Invoice PDF amounts show the currency's minor digits ("1,320.00"; JPY none, KWD three); October acceptance package regenerated.
- [x] Stock bought to sell, interest paid by hand and what was owed before the records are journal entries too; `Books.of` reads only the journal (run 53).

## Mockups 09 D/E, 20, 21, 22 (owner approved 2026-12-15), no schema change

- [x] 09 D Mark filed: filed on, optional KRA acknowledgement and proof; sets `filed_at` only through `TaxObligationsRepository.markFiled`, amount unchanged; Undo clears it and the undone filing is kept in its history (app setting `tax.filed.<id>`; the proof is an encrypted document of kind `taxFiledProof.<id>`).
- [x] 09 E Create instalments: `instalmentSchedule` (pack dates, equal shares, remainder on the last) kept as `instalment` obligations through `record`, once; a later estimate or pack never rewrites them. Offered for income tax only, for this year until its first instalment date, then the next.
- [x] 09 controls hidden where tax does not apply (`taxAppliesProvider`: Business space, or tax turned on).
- [x] 20 Create engagement: client (shared record), name, currency, quote, payment due days, client withholds (pack rate, verify with KRA), retention; billing basis day / hourly / retainer / fixed with rate, hours in a day and rate-from date (`billing_rates` with `engagement_id`); optional monthly retainer through `RetainerSchedulesRepository.plan`, with a preview. From the client workspace ("New engagement").
- [x] 20 projects with their own rate: built with schema 87 (`engagement_projects`, see the schema 87 section below).
- [x] 21 Link a drafted invoice to a retainer month (`linkInvoice`): only drafts of the client in the engagement's currency not linked to another month; amount differences flagged; linking does not issue or number; "Open draft"; Unlink from the month's menu while the invoice is a draft (issued stays linked).
- [x] 22 Proof on mark paid: Take photo / Choose PDF or image, one file per payment in `plan_payments.proof_document_id` (document in the encrypted database); View, Remove (confirmed; the payment stays paid), Attach on a marked payment; a new file replaces the old and deletes it. With a file attached, a pasted message is kept in the note so it is not lost.

## Mockup 23 (posting gaps) built; 24 and 25 drafted for approval (2026-12-15)

- [x] 23 A: Books "Full records" lists every `ConsultingJournal.gaps()` item under "Not in the Books yet · n" (withholding without a KES certificate amount, third-currency payment without a rate, client credit without a KES value, supplier payment without a rate), each with its action; paid-vs-recovered differences under "To resolve · n"; figures marked Partial while gaps remain.
- [x] 23 B: the affected invoice shows "Books need one thing" with the explanation.
- [x] 23 B certificate KES amount input: built with schema 87 (`invoice_payments.certificate_base_minor`).
- [x] 23 C: the difference sheet shows paid, recovered and the difference, "Needs a decision", copy details for the accountant, and no posting action.
- [x] 24 Turn on tax (Personal spaces, stored `optedIn`, link to the Tax centre): approved and built 2026-12-15 (docs/audit/mockups/24-turn-on-tax.png).
- [x] 25 Tax obligation amendment history and Amend (reason required; amended return when filed): approved and built 2026-12-15 (docs/audit/mockups/25-tax-amendment-history.png).

## Mockups 24, 25 and schema 87 (owner approved 2026-12-15)

- [x] 24: Profile › Tax in a Personal space: "Track my tax" (off: "most students and people paid only through PAYE don't need this"); turning on asks first (who needs it, who usually doesn't; Turn on tax / Not now) and stores `TaxSettings.optedIn` with the day ("On since 15 Dec 2026"); on shows "Open the Tax centre" and that Consulting spaces always show tax. Turning off asks nothing and deletes nothing.
- [x] 25 A: each obligation has Amend and, once amended, "Changes · n" newest first: "From KES X to KES Y", who, when, the reason, and the amended return for a filed one. The obligation row is never rewritten (schema 86 amendments).
- [x] 25 B/C: the amend sheet needs a reason (error "Add a reason so the history explains this change."), and for a filed obligation the amended return; unfiled says no amended return is needed; Save amendment stays off until valid.
- [x] Schema 87, one migration, additive and nullable, no row changed: `engagement_projects`, `hour_entries.engagement_project_id`, `tax_obligations.kra_acknowledgement` (filed date stays `filed_at`), `invoice_payments.certificate_base_minor` (doc 15 §A.7).
- [x] `tax.filed.<id>` acknowledgements copied into the column without loss; the settings are kept until the migration is verified.
- [x] 09 D shows the filed date and KRA acknowledgement on the obligation.
- [x] 20 B: projects with the engagement rate or their own; billing uses the project rate when set, otherwise the engagement rate; existing invoice totals unchanged.
- [x] 23 B: the certificate KES amount clears the withholding gap and the journal posts the documented amount, the difference as realised FX.

## Release candidate at 54fb30f (owner brief §1–§5, 2026-12-15)

The full §1–§5 matrix, with the test, the commit and the log for each
criterion, is in [rc/HANDOVER.md](rc/HANDOVER.md). Every criterion is met at
`54fb30f`. The fiscal values are the owner's and were not checked against
KRA pages (see Known limitations there).

## Owner review at 827a676: corrections and the 16 criteria (2026-12-15)

Four corrections are in: KRA payment evidence, supplier journal
invalidation, exact inverse FX, and this reconciliation. See
[rc/HANDOVER.md](rc/HANDOVER.md), "Owner review corrections". The
original criteria 1–16 at the top of this file are reconciled there, one
by one, against the RC matrix. Met: 3, 5, 12, 15 and 16, and 1 and 8 on
synthetic data only. Partly or not met, deferred with reasons: 2, 4, 6
(unknown balances: net worth), 7 (WHT receivable), 9 (traceability), 10,
11, 13 (client profitability) and 14 (workflow efficiency). "Every
criterion is met" in the RC section above refers to the owner brief
§1–§5 matrix only, not to these 16.
