# 12 · Leakage detection rules and lifecycle

## 1. Current model (to be replaced)

`LeakageBreakdown` (`lib/src/domain/insights/leakage.dart:9-169`):
leakage = spending of payees with a `LeakType` (lifestyle, friends,
family, fees, begging, `domain/enums.dart:105`) + Begging category +
**every fee** + Fuliza charges. The Financial Health Index uses the same
total (`domain/health/health_inputs.dart:48-52,120-124`).

Proved [test G-LK-1, G-LK-2]:

- An ordinary rent payment's KES 108 transaction cost counts as leakage.
- A payee marked "lifestyle" makes the whole KES 4,500 dinner leakage.

Both contradict brief §11.2 ("normal financial costs are not automatically
leakage"; "a luxury is not automatically leakage") and §11.5 (partial).
Changing this changes the Financial Health Index — **a financial behaviour
change needing owner approval** (Challenge C-4).

## 2. States

`not_assessed` (implicit: no row) → `potential` → `confirmed` |
`dismissed`. `confirmed` ↔ `dismissed` reversible by the user; every change
appends an event (who, when, reason).

## 3. Unit of assessment

An assessment targets **one component** of one transaction:
`(transaction_id, component, part_position?)` with `amount_minor`.
Components as in 11 §3. This gives partial leakage: the KES 3,200 KPLC
payment holds a KES 200 `part` "Late fee" and only that part is assessed.
Without a stated part, no component amount is fabricated (brief §11.5).

## 4. Detection rules (all produce `potential` only)

| Rule | Evidence | Threshold and rationale |
|---|---|---|
| R1 Duplicate charge | same payee, same amount, within 10 min, different receipts; or fee + separate charge for one receipt (11 §3) | 10 min: M-Pesa retries arrive within minutes; longer windows catch genuine repeat purchases |
| R2 Penalty | component typed `penalty` by the user or a parser rule | none: a stated penalty is evidence |
| R3 Recurring subscription | `subscriptions` row tracking (`tables.dart:809`) and the user has marked it unwanted, or no matching usage evidence **and** user asked to review | never "unused" without user confirmation (brief §11.2) |
| R4 Withdrawal frequency | ≥ 4 agent withdrawals in a month where combining into one would have cost less, using the tariff bands the fees themselves show | compares actual fees with the fee of the largest single withdrawal observed; no external tariff table |
| R5 Recurring Fuliza | Fuliza charges in ≥ 3 of the last 4 months | 3/4: pattern, not a one-off; borrowing cost itself stays a normal cost |
| R6 Currency conversion | exchange cost on an own transfer later reversed within 7 days | round-trip evidence only |
| R7 User-designated | user marks an expense or a part as unwanted | confirmed directly |
| R8 Budget overrun | overspend in a category the user flagged "watch for leakage" | potential for the overspend amount only, never more than the category's luxury-priority spend (13 §4) |

No universal monetary threshold. Confirmed leakage counts from the first
confirmed shilling (brief §11.3).

## 5. Integrity rules

1. One assessment per component: unique `(transaction_id, component,
   part_position)`. Multiple rules that fire on the same component record
   all rule ids on that one row; amount counted once.
2. Potential and confirmed never overlap: a component has exactly one state.
3. `amount_minor ≤` the component's recognised amount (spending part,
   fee, interest, part amount); enforced at write and re-checked at read
   (refund may lower the recognised amount).
4. Refunds: a refund linked to an assessed row (by user, or optional
   `refundOfId`, 08 A-3) reduces recognised leakage; shown as "recovered",
   never as savings.
5. Period by `occurredAt` of the source row, space time zone.
6. Currency: amounts in the row's currency; totals converted with the
   existing reporting rates, as other Insights totals.
7. Never posts to the journal; never changes balances (18 §R).
8. Dismissed suggestions are not re-raised unless the rule's evidence
   fingerprint changes (stored as `evidence_hash`).

## 6. User actions

Confirm · Dismiss · Mark as leakage · Show reason · Reverse · "Apply to
future from this payee" (creates a payee rule that raises `potential` on
new rows, never confirms automatically) · Inspect contributing
transactions.

## 7. Migration of today's data

`payees.leak_type` is **not** converted to confirmed leakage. The Begging
category is the exception (owner, 2026-12-16, §9). Offer: "You marked 6 payees as lifestyle, friends or family.
Review them as spending priorities?" — maps to priority rules on confirm.
Fees stop counting as leakage; Insights shows them under Financial costs.

## 8. Implemented metric change (D-L, approved 2026-12-16)

What changed in `LeakageBreakdown` (`domain/insights/leakage.dart`) and the
Financial Health Index (`domain/health/health_inputs.dart`):

| Before | After |
|---|---|
| Leakage = leak-type payee spending + Begging + every fee + Fuliza charges | Leakage = **confirmed** assessments plus spending in the Begging category (§9) (`LeakageAssessment`, `domain/insights/leakage_assessment.dart`), counted once per `(transaction, component, part)` and capped at the component's recognised amount |
| A "fees" leak-type payee's whole payment counted as a fee | It is ordinary spending |
| Fees and Fuliza charges were leakage groups | They are financial costs (`costsMinor`, `costGroups`), shown on the Insights card as "Financial costs …, not counted as leakage" |
| Health Index "Leakage share" used the total above | It uses confirmed leakage; with no assessments it is 0 (full marks) |

States: not assessed (no row) → potential → confirmed | dismissed;
potential is reported apart (`potentialMinor`) and never in the total.
Assessments are analytical only: no journal posting, no balance change.
Until SC-7 stores assessments, none exist, so every space's leakage and
leakage share read 0; the Health Index can therefore rise for people whose
fees or leak-type payees used to count. Spending, essentials and fee totals
are unchanged.

## 9. Begging stays leakage (owner, 2026-12-16)

Begging stays its own Personal category (key `begging`, name Begging, not
renamed Handouts, not moved under Family and giving). Filing spending under
it is the person's established choice, so `LeakageBreakdown.of` counts it as
**confirmed** leakage without review, with the traceable reason
`beggingCategoryRule` ("Begging category") and its own figure
`confirmedByCategoryMinor`. The person can still dismiss one transaction: a
`dismissed` assessment of the whole transaction takes it out, and any other
assessment of the whole transaction replaces the category's (counted once).
A payee marked Begging without the category is not leakage. Ledger entries
carry `inLeakageCategory`, set where a transaction is read
(`transactions_repository.dart`); nothing is posted or changed in the books.

## 10. Review queue (implemented)

Rules R1, R4 and R5 run over the last four months
(`domain/insights/leakage_rules.dart`) whenever Insights or the review
screen loads, and record what they find as `potential`
(`LeakageRepository.raise`) with the rule id and an evidence fingerprint.
A rule never confirms. A component the person confirmed, or dismissed with
the same evidence, is left alone; a dismissed one returns only when its
fingerprint changes (§5.8).

- **R1**: the later of two equal payments to one payee within 10 minutes
  under different receipts; the whole payment is the component.
- **R4**: four or more withdrawals in a month; one withdrawal is taken to
  cost the fee of the largest one taken. Only the difference is raised,
  spread over the month's fees newest first, never more than a fee.
- **R5**: Fuliza access fees in at least 3 of the last 4 months; those
  months' fees are raised.

Insights › Leakage shows "Review N potential" when anything waits
(mockup 13 A); each finding opens its reason and transactions with Confirm
leakage and Dismiss (13 B). Every decision appends an event; nothing posts
to the journal or changes a balance.

Not built yet: R2, R3, R6, R8 (need a penalty type, an "unwanted"
subscription mark, a reversal link or a "watch for leakage" flag), and
mockup 13 C (mark part of a payment, and "flag future" payee rules), which
need transaction parts typed as penalties and a payee rule store.
