# 04 — Fiscal & tax audit (Kenya)

Scope: `lib/src/domain/tax/`, `lib/src/features/tax/`, `assets/tax/tax_pack.json`, `lib/src/data/repositories/tax_repository.dart`, withholding (WHT) in invoice payments, the tax side of the books (`BookAccount.tax`), VAT and eTIMS flows. Branch `claude/financial-audit` (from `dev`), audited 2026-12-11. All numbers are synthetic.

Tests: `test/domain/tax/tax_pack_test.dart` and `test/features/tax/tax_test.dart` exist. They were not run for this audit; the findings come from reading the code. Every finding below needs a new regression test.

## 1. Summary

The tax screen is a **cash-basis estimator**. It runs on journal lines in KES and uses one shipped `TaxPack` with the current settings. It is not a fiscal ledger. It has no taxpayer profile, no effective-dated rules, no obligations, no payment allocation and no carried credits. All 10 preliminary findings were confirmed. The most serious extra problem is the eligibility test for Turnover Tax (TOT). It uses "sells services", so it gives the wrong answer both ways: salons, repairers and transporters are refused TOT, and consultants who pick "Both" are put on TOT.

| ID | Sev | Status | One line |
|---|---|---|---|
| TX-01 | Critical | Verified defect | TOT eligibility uses `BusinessSells.services`, not the statutory exclusions (management, professional or training fees, rent) |
| TX-02 | High | Verified defect | Turnover below the TOT band shows 0 owed. The person still owes income tax |
| TX-03 | High | Verified defect | Non-KES entries are dropped from sales, profit and the TOT band test |
| TX-04 | Medium | Verified defect | Tax is computed in the display/base currency. There is no statutory KES model; FX rate is missing means WHT is lost |
| TX-05 | High | Verified defect | KRA payments are allocated by the month they were paid, not by obligation |
| TX-06 | High | Verified defect | `owedMinor` counts only last month and this month. Older unpaid TOT drops out |
| TX-07 | High | Verified defect | Every expense line is deductible: no adjustments for capital, private use or missing eTIMS invoices |
| TX-08 | High | Verified defect | The "VAT registered" flag only changes invoices. VAT is not accounted for: output VAT is counted as income and there is no VAT obligation |
| TX-09 | Medium | Verified defect | The TOT band uses a rolling 365 days, not the year of income. Income tax uses year-to-date profit against full-year bands |
| TX-10 | Medium | Verified defect | Overpayments are clamped to 0 and never carried forward |
| TX-11 | Medium | Verified defect | History is recomputed with today's pack, kind and company setting |
| TX-12 | High | Verified defect | WHT is booked only when the invoice is paid in full, as Dr Tax (expense) / Cr owed-to-you. It is not a receivable or credit, and the worked example does not come out right |
| TX-13 | Medium | Verified defect | Instalment tax: next date only, no amounts. The KES 40,000 trigger is unverified. There is no due-date rollover to the next year |
| TX-14 | Low | Partly confirmed | The source citations in the tax pack are inexact (TOT rate date). There is no per-rule `effectiveFrom` |
| TX-15 | Medium | Verified defect | No penalties or interest modelled. Overdue amounts show as plain "left" |
| TX-16 | Low | Product proposal | No WHT KES 24,000/month threshold, and no estimate of what clients should have withheld |

## 2. Kenyan rules as verified

**Network limitation.** `kra.go.ke` and `taxnews.ey.com` could not be fetched from this session (DNS blocked by the network allowlist). Verification therefore relies on web-search excerpts of KRA, PwC and KPMG pages, retrieved 2026-12-11. To confirm the rows marked "Partly" or "Unverified", allow `www.kra.go.ke` and re-fetch.

| Rule | Verified value | Source (retrieved 2026-12-11) | App value (file) | Match |
|---|---|---|---|---|
| TOT rate | 1.5% of gross sales, effective 19 Mar 2024 | KRA TOT page https://www.kra.go.ke/individual/filing-paying/types-of-taxes/turnover-tax-tot ; KRA "Everything About Turnover Tax" https://www.kra.go.ke/images/publications/Everything-About-Turnover-Tax.pdf | 150 bp (`assets/tax/tax_pack.json` turnoverTax) | Yes. The pack cites "Tax Laws (Amendment) Act 2024", but that Act commenced 27 Dec 2024, after the 19 Mar 2024 effective date. Note: PwC taxsummaries (https://taxsummaries.pwc.com/kenya/corporate) still says "1% to 3%", which is stale |
| TOT band | Above KES 1M, not exceeding KES 25M a year (upper limit cut from 50M by Finance Act 2023) | PwC taxsummaries; KRA TOT page | 1,000,000.00 to 25,000,000.00 | Yes |
| TOT exclusions | Rental income; **management, professional or training fees**; income subject to final WHT; employment income; companies outside the band | KRA TOT publications (above); draft Income Tax (Turnover Tax) Regulations 2023 https://www.kra.go.ke/images/publications/Draft-Income-Tax-Turnover-Tax--Regulations--2023_compressed.pdf | Modelled as `services == true` (`tax_estimate.dart:97`) | **No** (TX-01) |
| TOT filing and payment | 20th of the month after the tax period (monthly) | KRA TOT publication | dueDay 20 | Yes |
| TOT penalties | Late filing KES 1,000; late payment 5% of tax due (plus interest) | KRA TOT page | none | No (TX-15) |
| Resident individual bands (annual) | 10% to 288,000; 25% to 388,000; 30% to 6,000,000; 32.5% to 9,600,000; 35% above (from 1 Jul 2023) | KRA PAYE / individual income tax pages https://www.kra.go.ke/en/individual/filing-paying/types-of-taxes/paye | `tax_pack.json` incomeTax bands are identical | Partly. The search excerpts were fragmentary. Finance Act 2026 (assented June 2026): PwC alert https://www.pwc.com/ke/en/assets/pdf/tax-alert-finance-act-2026.pdf says no band change, while press reports a proposal from 1 Jan 2027. **Unverified for 2027** |
| Personal relief | KES 2,400/month = 28,800/yr | KRA individual income tax page | 28,800.00 | Yes |
| Company rate | 30% resident | PwC taxsummaries | 3000 bp | Yes (from secondary source) |
| WHT, resident management/professional/consultancy/training fees | 5% (20% non-resident); not deducted where aggregate payments are KES 24,000 or less in a month | KRA FAQ https://www.kra.go.ke/helping-tax-payers/faqs/more-about-withholding-tax ; KRA WHT pages | 500 bp | Rate matches. Threshold not modelled (TX-16). PwC notes litigation over the treatment of management and professional fees (https://taxsummaries.pwc.com/Kenya/Corporate/Withholding-taxes) |
| VAT registration | Taxable supplies of KES 5M or more in any 12 months | PwC taxsummaries other-taxes https://taxsummaries.pwc.com/kenya/corporate/other-taxes | 5,000,000.00 | Yes |
| VAT rate | 16% standard | PwC (same) | 1600 bp | Yes (from secondary source) |
| Instalment tax | 4 instalments on the 20th day of months 4, 6, 9 and 12 (ITA s.12) | Income Tax Act PDF https://www.kra.go.ke/images/publications/Income-Tax-Act-2026.pdf (listed; text not fetched) | months [4,6,9,12], day 20 | **Unverified** (fetch blocked) |
| Instalment threshold | App uses tax > KES 40,000 | not found | 40,000.00 (`fromTaxMinor`) | **Unverified** |
| Late filing (income tax) | Higher of 5% of tax or KES 2,000 (individual); late payment 5% + interest 1%/month | KRA individual income tax page | none | No (TX-15) |
| eTIMS deductibility | Expenses not backed by an eTIMS invoice are not deductible (Finance Act 2023 s.16(1)(c) ITA, from 1 Jan 2024) | Widely reported; **not verified** from a primary source in this session | counted only (`tax_providers.dart:291-310`) | No (TX-07) |
| Annual return | 30 June following the year of income | Not re-verified | not modelled | **Unverified** |

## 3. Findings

Line references are to `lib/src/features/tax/application/tax_providers.dart` (TP) and `lib/src/domain/tax/tax_estimate.dart` (TE) unless a file is named.

### TX-01 Critical — TOT eligibility uses the wrong test (Verified defect)
- **Code.** TE:92-101 `taxKindFor` returns `incomeTax` whenever `services` is true. TP:233-238 passes `setup.sells == BusinessSells.services`. `business_setup.dart:7-14` describes "services" as "consulting, salon, repairs, transport" and offers "Both" for mixed businesses.
- **What happens now.** A salon with 3M of sales gets income tax. A consultant who picks "Both" with 3M of fees gets TOT at 1.5%.
- **What the law says.** TOT excludes only management, professional and training fees, rental income and final-WHT income. A salon or matatu operator inside the band is a TOT person. A consultant's fees are never under TOT. A mixed business splits its income: excluded streams go to income tax and the rest to TOT.
- **Impact.** Wrong regime, so the wrong liability and wrong due dates. Example: consultant, 3M fees, 1M costs. TOT gives 45,000. Income tax on 2M profit gives 508,600 before WHT (288k×10% + 100k×25% + 1.612M×30% = 28,800 + 25,000 + 483,600 = 537,400, less relief 28,800). The app understates by 463,600.
- **Fix.** Give the taxpayer profile `regime` plus a per-income-stream `incomeClass` (trading, professional/management/training fee, rent, employment, WHT-final). Assign the class on the category or invoice. TOT eligibility = turnover of non-excluded classes within the band **and** the taxpayer has elected or registered for TOT. Excluded streams always go to income tax.
- **Regression test.** Salon (services, 3M) → TOT 45,000. Consultant (both, 3M of fees) → income tax.
- **Migration.** Default existing `services` spaces to "unclassified" and prompt the user. Do not silently switch the regime.

### TX-02 High — Below the TOT band shows zero liability (Verified defect)
- **Code.** TP:207-211 `owedMinor` returns 0 for `belowTurnover`. TE:98.
- **Law.** Under 1M is outside TOT, but the person stays chargeable to income tax and still files a return (KRA/PwC). For a resident individual, profit under about 288k is in practice covered by personal relief. A company pays 30% from the first shilling.
- **Repro.** Company, 900k sales, 500k costs → app shows 0. Correct: 120,000.
- **Fix.** `belowTurnover` should mean "income tax applies". Compute it with `incomeTax()`.
- **Test.** The company case above.

### TX-03 High — Non-KES sales are dropped (Verified defect)
- **Code.** TP:103 `if (e.currency != currency ...) continue;`. TP:222 sets `currency = BaseCurrency.code`.
- **Repro.** USD 10,000 invoice paid into a USD account at 129 → 1.29M of KES income is missing. The 365-day band test can then show `belowTurnover` when the business is really in the band.
- **Fix.** Convert each entry to KES at the CBK rate on the transaction date (statutory rate). Store the rate. Flag any entry that has no rate as "unconverted" and block "final" status.
- **Test.** Mixed-currency books → sales include the converted USD.

### TX-04 Medium — Display currency vs statutory currency; FX gaps (Verified defect)
- **Code.** All tax runs in `BaseCurrency.code` (TP:222). `invoice_payments.dart:346-372` `_withhold` returns without recording when `referenceRate` is null (around line 360), so the WHT credit is lost.
- **Law.** The statutory currency is KES whatever the user's base currency. The settings have no separate "statutory currency".
- **Fix.** Add `TaxpayerProfile.statutoryCurrency = KES`. Store the rate source and date on every tax amount. Keep WHT pending when there is no rate instead of skipping it.
- **Test.** Base currency set to USD → the tax screen still shows KES. A missing rate leaves WHT pending, not missing.

### TX-05 High — Payments allocated by payment date (Verified defect)
- **Code.** TP:241-246 and TP:316-321 give `lastMonth.paidMinor` = whatever was paid to KRA this month. TP:254-265 counts the month after as paid against month m. Income-tax months (TP:269-286) count payments made in the month.
- **Repro.** Pay March's TOT 15,000 late, on 25 May. Then March shows unpaid, April shows 15,000 paid (wrong), and an instalment or PAYE payment in April would also count as TOT.
- **Fix.** Add `TaxPayment` (KRA PRN/slip, date, amount, tax head) and `Allocation` (payment → obligation, amount). Auto-allocate by PRN, else to the oldest obligation of the same tax head, with manual override.
- **Test.** The late payment allocates to March. An income-tax payment never reduces TOT.

### TX-06 High — Old unpaid obligations dropped (Verified defect)
- **Code.** TP:209 counts only `lastMonth.leftMinor + thisMonth.leftMinor`. The 6-month history (TP:254) is display-only.
- **Repro.** January's TOT of 30,000 is unpaid. In March "owed" no longer includes it.
- **Fix.** Persist obligations. Owed = Σ open obligations + penalties + interest − unallocated credits.

### TX-07 High — All expenses deductible (Verified defect)
- **Code.** TP:116-118 sends every `BookAccountClass.expense` line except Tax into `costs`. eTIMS is only counted (TP:291-310).
- **Missing.** Capital items (these need capital/investment deductions, not full expensing), personal or drawings misclassified as expense, non-deductible items (fines, entertainment), and costs with no eTIMS invoice (unverified rule; see table). Bank fees are included; they are deductible.
- **Repro.** 400k of costs, 150k without eTIMS. The app deducts 400k. The likely statutory deduction is 250k, so tax is understated by about 45k at 30%.
- **Fix.** Add `TaxAdjustment` lines (add-back / further deduction) driven by flags on categories (`deductible`, `capital`, `needsEtims`). Show "deductible if eTIMS invoice obtained" as a separate figure.

### TX-08 High — VAT flag without accounting (Verified defect)
- **Code.** In TE:5-45 `vatRegistered` is only used by `make_invoice_screen.dart:182-200` (adds VAT to the invoice) and `thresholdWarning` (TE:207+). VAT is not split out on posting. Receipts post whole to income, so output VAT counts as sales and inflates TOT, the band test and profit. There is no input VAT, no VAT return and no due date (20th).
- **Repro.** Invoice 100,000 + 16,000 VAT, paid 116,000. Income shows 116,000 when it should be 100,000. VAT payable of 16,000 is not shown.
- **Fix.** Add a `vatOutput`/`vatInput` liability/asset account and a VAT obligation per month. Exclude VAT from turnover.

### TX-09 Medium — Rolling 365 days vs fiscal periods (Verified defect)
- **Code.** TP:233 `figures(today.addDays(-365), today.addDays(1))` (366 days in a leap year). The income-tax estimate is year-to-date profit against **annual** bands (TE:187-203, TP:328-332). In February that undercounts the marginal rate and overstates relief.
- **Law.** The year of income is the calendar year (or an accounting period) for both TOT eligibility and income tax.
- **Fix.** Make `TaxPeriod` explicit (year, month, accounting year end). Use annualised projection for estimates, labelled as such.

### TX-10 Medium — Overpayment clamped (Verified defect)
- **Code.** TE:148 (`TurnoverMonth.leftMinor`) and TE:181-184 (`IncomeTaxEstimate.leftMinor`) floor at 0.
- **Repro.** WHT 150k against a tax of 100k → shows 0. The 50k credit, which can be carried forward or refunded, is lost.
- **Fix.** Add a `TaxCredit` entity (source: WHT, overpayment), with carry-forward and offset on later obligations.

### TX-11 Medium — History uses current rules and settings (Verified defect)
- **Code.** TP:254-289 recompute the past 6 months with today's `kind`, `pack` (a single version, `taxPackProvider` TP:26-31) and `settings.company`. Settings have no history (TP:34-53).
- **Repro.** Sales go from 900k to 1.2M in the current window, and every past month suddenly shows TOT owed.
- **Fix.** Make rules effective-dated (`TaxRule{head, key, value, effectiveFrom, effectiveTo, source}`) and profile versions effective-dated. Freeze each obligation's computed amount and its rule version once the period closes or is filed.

### TX-12 High — WHT accounting and the worked example (Verified defect)
- **Code.** `invoice_payments.dart:354` records WHT only when `appliedMinor >= view.leftMinor`, so a partial payment never records it. `tax_repository.dart:44-63` stores the record and calls `takeOffOwed` (`quick_records_repository.dart:658`), which reduces **lent loans** by client name. `books.dart:354-366` posts `Dr BookAccount.tax (expense class) / Cr owedToYou`.
- **Problem.** Invoices are not credit sales in the books (`sales_repository.dart:432-447` covers only sale payments by credit), so AR was never raised for the invoice. Income is recognised at 95,000 (cash), and the Cr owedToYou of 5,000 has no matching debit or reduces an unrelated loan. WHT is treated as tax already paid (TE:181-184 subtracts it), which is right for income tax as a credit. But it is classed as an expense line, and it is netted only when there is a certificate-or-not record, with no check on the certificate.
- **Expected (worked example).** See §5.
- **Fix.** Raise AR from invoices at issue. Book WHT as an asset, `WHT credit receivable`. Confirm it when the iTax certificate arrives, then offset it against the income-tax obligation through an allocation.
- **Test.** Invoice 100,000, 5% WHT, bank 95,000 → income 100,000, AR 0, WHT receivable 5,000, income-tax credit 5,000.

### TX-13 Medium — Instalment tax (Verified defect)
- **Code.** In `tax_pack.dart:116-122`, `nextInstalment` returns null after 20 Dec (there is no next-year rollover). No instalment amounts (25% of the estimate or 110% of the prior year) are computed or tracked. TE:199 uses the `fromTaxMinor` 40,000 threshold, which is unverified.
- **Fix.** Add instalment obligations per year with the amount method shown, allocate payments to them, and roll the date over to the next year.

### TX-14 Low — Pack provenance (Partly confirmed)
`tax_pack.json` cites the TOT rate to "Tax Laws (Amendment) Act 2024". KRA dates 1.5% from 19 Mar 2024. Correct the citation. The pack has one `rulesAsOf` (2026-07-01) and no per-rule effective dates. A Finance Act 2026 band change from 2027 is reported but unverified, so add a review date for 1 Jan 2027.

### TX-15 Medium — No penalties or interest (Verified defect)
Overdue TOT is shown as "left". Model a late-filing penalty (TOT KES 1,000; income tax the higher of 5% or KES 2,000), a late-payment penalty of 5%, and interest of 1% a month, each as an `Obligation` of kind penalty or interest, flagged "estimated".

### TX-16 Low — WHT threshold and expectations (Product proposal)
`withholdingClientsProvider` (TP:55-85) lists the clients expected to withhold. There is no KES 24,000/month aggregate threshold and no reconciliation of expected vs certificate amounts (iTax WHT certificates). Add an expected-WHT check per client per month.

## 4. Proposed fiscal model

| Entity | Key fields | Notes |
|---|---|---|
| `TaxpayerProfile` (effective-dated) | kind (individual/company/partnership), residency, PIN, regimes[] (TOT, income tax, VAT, PAYE-employer), VAT reg date, accounting year end, statutoryCurrency=KES, validFrom | Replaces `TaxSettings` booleans |
| `TaxRule` (effective-dated) | head, key, value, validFrom/To, source URL, verifiedOn | Pack becomes a list of these; history uses the rule valid at the period |
| `IncomeClass` on category/invoice line | trading, professional/management/training, rent, employment, exempt, final-WHT | Drives TOT exclusion and WHT expectation |
| `TaxableIncomeComputation` | accounting profit, add-backs (capital, private, no-eTIMS, fines), deductions (capital allowances), taxable income | Stored per period with its lines |
| `Obligation` | head (TOT/IT/instalment/VAT/WHT-agent/penalty/interest), period, due date, amount, **state**: estimated → assessed (filed/self-assessed) → payable; rule version | Frozen when filed |
| `TaxPayment` | PRN, date, amount, head, bank/M-Pesa txn link | Detected via paybill 572572 (`tax_pack.json`), then confirmed |
| `Allocation` | payment or credit → obligation, amount | Oldest-first default, manual override |
| `WhtCredit` | client, invoice, gross, rate, amount, certificate no/date, status (expected/received/disputed) | Asset `WHT receivable`; allocated to IT obligation |
| `TaxCredit` / overpayment | source, amount, remaining | Never clamped; carried forward |
| `TaxReserve` | target (Σ payable + estimated − credits), set aside, account | Replaces `setAside` % only |
| VAT | output/input accounts, monthly VAT obligation, VAT excluded from turnover | |

Each figure shown is one of five: **Estimated** (projection from records), **Assessed** (filed or self-assessed return amount), **Payable** = assessed + penalties + interest − allocations, **Credits** = unallocated WHT + overpayments, **Reserved** = cash set aside. The screen shows "Owed now = Σ payable on due obligations − credits", with the reserve compared against Estimated + Payable.

## 5. Worked example — invoice with 5% WHT

Consultant (income class: professional fees), invoice 100,000 KES, client withholds 5% = 5,000, and 95,000 reaches the bank.

| Step | Dr | Cr |
|---|---|---|
| Issue invoice | Accounts receivable 100,000 | Fee income 100,000 |
| Receive bank | Bank 95,000 | AR 95,000 |
| Recognise WHT | WHT receivable (asset) 5,000 | AR 5,000 |
| Certificate received | (status change: expected → received, cert no.) | |
| Year-end IT obligation, e.g. 120,000 | Income tax expense 120,000 | Income tax payable 120,000 |
| Offset credit | Income tax payable 5,000 | WHT receivable 5,000 |

Result: AR 0, income 100,000 (not on TOT, because the fees are excluded), WHT receivable 5,000 until it is offset, IT payable 115,000.

The app today: no AR entry; income is about 95,000 cash; Dr Tax (expense class) 5,000 / Cr owedToYou 5,000 is posted only once the invoice is fully paid, and it may reduce an unrelated loan to the same client name (TX-12).

## 6. Migration notes
- Add tables `tax_profile_versions`, `tax_obligations`, `tax_payments`, `tax_allocations`, `wht_credits` and `tax_adjustments`. Backfill `wht_credits` from `withheld_taxes` (certificate → received).
- Backfill payments from KRA-detected transactions (`TaxPack.isKra`) as unallocated, then auto-allocate oldest-first and ask the user to confirm.
- Reverse past `JournalSource.withheld` postings and repost them to WHT receivable. This needs AR from invoices first (coordinate with the books audit).
- Do not change the regime for existing services spaces without a user prompt (TX-01).

## 7. Implementation status
Nothing has been changed in `lib/`. None of the findings overlap the claude/money-correctness PR. The P2P-as-income fix in that PR does affect `taxFigures` income (TP:108-109), and so the TOT base: Fix in progress (claude/money-correctness).
