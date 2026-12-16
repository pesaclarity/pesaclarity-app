# Intelligence design package

Settings, category management and financial intelligence: audit and
design only (brief `00-brief.md` §17). No `lib/` change. Every schema
change is marked **owner approval**.

| # | Document |
|---|---|
| 00 | [Brief](00-brief.md) |
| 01 | [Settings audit](01-settings-audit.md) |
| 02 | [Settings hierarchy](02-settings-hierarchy.md) |
| 03 | [Settings scope matrix](03-settings-scope-matrix.md) |
| 04 | [Naming audit](04-naming-audit.md) |
| 05 | [Category inventory](05-category-inventory.md) |
| 06 | [Proposed templates](06-proposed-templates.md) |
| 07 | [Category mapping](07-category-mapping.md) |
| 08 | [Accounting dependencies](08-accounting-dependencies.md) |
| 09 | [Tax computation](09-tax-computation.md) |
| 10 | [Spending priorities](10-spending-priorities.md) |
| 11 | [Financial costs](11-financial-costs.md) |
| 12 | [Leakage rules](12-leakage-rules.md) |
| 13 | [Budget variance](13-budget-variance.md) |
| 14 | [Intelligence architecture](14-intelligence-architecture.md) |
| 15 | [Data model](15-data-model.md) |
| 16 | [Migration and compatibility](16-migration-compatibility.md) |
| 17 | [Implementation phases](17-implementation-phases.md) |
| 18 | [Acceptance and tests](18-acceptance-and-tests.md) |
| – | [Mockups](mockups/README.md) |

Proof: `test/domain/intelligence/accounting_invariants_characterisation_test.dart`
(19 tests).

## Key findings

1. Settings is a flat 36-entry screen titled **Profile**, called
   "Settings" from Consulting More (01 S-1, S-7).
2. Two "Show Ask" toggles with different scopes (01 S-2).
3. Business spaces cannot turn tax off: `taxApplies = business || optedIn`
   (09).
4. Accounting treatment reads category **type**, never name — proved
   (08 INV-1). The type is user-chosen, so the risk is a wrong type, not a
   wrong name.
5. Today's "leakage" counts every fee and whole leak-typed payee amounts —
   proved (12 G-LK-1/2); contradicts brief §10–§11 and feeds the Financial
   Health Index.
6. Zero budgets read as 100 % used — proved (13 B-3).
7. Category model lacks archive, merge, reorder, move; names unique per
   space; seeding on migration would undo a "Custom categories" start
   (05 CT-6, CT-7; 16 §2).
8. No investment disposal gain/loss and no parsed loan interest (08 A-2,
   A-4).
9. Only M-Pesa and KCB SMS state the fee; other providers' costs are
   separate or missing and are not invented (11 §1).

## Challenges

- **C-1 Spaces are not Personal/Consulting/Retail.** The code has seven
  kinds and Consulting/Retail are a business sub-mode. The design keys
  Space settings on kind + business setup rather than inventing new kinds.
- **C-2 Switching space in Settings switches the app.** The brief forbids
  separate Settings state; the honest consequence is a global switch, said
  in the UI. A "view another space's settings without switching" mode would
  need the separate state the brief rejects.
- **C-3 "Spending priority breakdown reconciles to total expenditure"**
  only works if financial costs are a line of their own (fees are not
  classified by priority). Otherwise either fees get a priority (wrong:
  a KES 33 M-Pesa fee on rent is not "basic") or the view does not add up.
- **C-4 Replacing today's leakage changes a published metric.** Fees and
  leak-typed payees leave leakage; the Financial Health Index drops for
  many users. Correct per the brief, but a visible behaviour change.
- **C-5 "Custom categories: empty structure"** cannot be literally empty:
  own transfer, savings, loans, Fuliza, tax and charges are accounting
  categories the engine needs. They become protected system categories,
  hidden until relevant. Same-name-under-two-parents (SC-4) is a costly
  table rebuild; recommend deferring.
- **C-6 Noun-only rule** is applied to titles and sections, not to
  prompts the user must answer ("What was this?").
- **C-7 Brief §3.3 destinations**: Consulting "Billing" and "Invoices" and
  Retail "Sales" are mostly operational; only their configuration moves.
  Spending priorities are not offered to business kinds.
- **C-8 Tax default off for new business spaces** contradicts the owner
  decision of 2026-12-15 recorded in code (`domain/tax/tax_estimate.dart:5-8`).
- **C-9 Investment disposal with gain/loss** (brief §7) needs a cost-basis
  model; out of proportion for this phase. Documented as a limitation.
- **C-10 Brief §18 order**: financial costs must precede priorities and
  leakage (17 "Deviations").

## Decisions for the owner

| ID | Decision |
|---|---|
| D-1 | New business spaces: tax computation off (brief) or on (2026-12-15 decision)? Existing business spaces stay on. |
| D-2 | Merge the two Show Ask toggles into one App-scope toggle. |
| D-4 | Show About you in every Personal-kind space. |
| D-5 | One source for clients who withhold. |
| D-7 | Keep original vs revised budgets (SC-9) or rely on month-end snapshots. |
| D-T | Approve or amend the taxonomy in 06 and mapping in 07. |
| D-N | Approve Settings navigation in 02 (navigation redesign gate). |
| D-S | Approve schema SC-1…SC-10 individually (15). |
| D-L | Approve retiring fee/leak-type leakage (C-4). |
