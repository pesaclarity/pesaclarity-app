# Pesa Clarity — Settings, Category Management and Financial Intelligence

## 1. Objective

Improve Pesa Clarity's configuration experience, category management and financial intelligence while maintaining accounting-grade accuracy, user autonomy and simplicity.

Approach this assignment from three professional perspectives:

- **Senior accountant:** Financial accuracy, accounting principles, transaction recognition, reconciliation, taxation and reporting.
- **Senior financial consultant:** Financial literacy, spending behaviour, operational efficiency, user needs and actionable financial insights.
- **Senior software engineer:** Architecture, domain modelling, maintainability, performance, security, migrations and regression testing.

Challenge existing implementations and proposed requirements where they introduce unnecessary complexity, incorrect financial treatment or poor user experiences.

Do not simply implement requirements without understanding their financial and architectural implications.

The guiding principle is **accounting-grade accuracy without accounting-grade complexity for the user.**

## 2. Existing work and scope

The previous financial and consulting rehabilitation changes have been deployed to production.

The current Personal and Consulting experience improvements are already underway. This assignment complements that work and must not duplicate, overwrite or destabilise it.

Before making changes:

- Inspect the current implementation.
- Identify overlapping work already in progress.
- Reuse existing components, services and domain models where appropriate.
- Identify technical debt and architectural inconsistencies relevant to this assignment.
- Preserve existing financial behaviour unless a demonstrable defect requires correction.

Do not introduce unrelated features or undertake an unnecessary application-wide rewrite.

## 3. Settings redesign

The existing Settings experience is poorly organised, mixes operational functionality with configuration and contains inconsistent terminology.

Redesign it around a clear hierarchy.

### 3.1 Page structure

The page title must remain **Settings**.

The primary structure should consist of:

- Profile
- Space switcher
- Space settings
- App settings
- Support

Do not introduce vague umbrella labels such as Financial preferences.

Do not append the word Settings to every entry when the user is already within Settings.

### 3.2 Space switcher

Use a shared space switcher rather than separate tabs for Personal, Consulting and Retail.

Requirements:

- Reuse the existing space-switching mechanism.
- Display the actual user-created spaces and their names.
- Support multiple spaces of the same type.
- Clearly identify the active space.
- Dynamically display settings applicable to the selected space.
- Keep application-wide settings unchanged when switching spaces.
- Provide access to existing space creation and management functionality.
- Do not silently switch spaces while the user is editing settings.
- Do not introduce a separate Settings-specific active-space state.

### 3.3 Space settings

Space settings should contain configuration applicable to the selected workspace.

Potential destinations include:

**Personal**

- Accounts
- Categories
- Income sources
- Currency
- Spending priorities
- Tax

**Consulting**

- Accounts
- Categories
- Currency
- Billing
- Invoices
- Tax

**Retail**

- Accounts
- Categories
- Currency
- Business day
- Sales
- Receipts
- Tax

These are proposed destinations, not instructions to introduce unsupported functionality or unnecessary settings.

Audit existing capabilities and determine the appropriate final structure.

### 3.4 App settings

Consolidate application-wide preferences into logical destinations, including where applicable:

- Appearance
- Notifications
- Language & region
- Privacy & security
- Data & backup
- Integrations
- AI assistant

Consolidate related AI configuration rather than scattering assistant visibility, model configuration and related controls across the application.

Keep backup, restoration, security and privacy controls easily discoverable.

### 3.5 Support

Organise existing support-related functionality under concise destinations such as:

- Help & feedback
- Support Pesa Clarity
- About

Application version, build information and update configuration should have logical placement.

Do not create empty or placeholder destinations.

### 3.6 Operational functionality

Settings must not become a dumping ground for operational functionality.

Review whether the following belong in their respective operational workspaces instead:

- Account balances
- Reconciliation
- Transaction sorting
- Clients
- Vendors
- Contracts
- Timesheets
- Invoices
- Tax obligations
- Recurring payments
- Financial reports

Configuration can remain in Settings, but day-to-day financial activities should be accessible from their relevant workspaces.

### 3.7 Configuration scope

Produce a settings scope matrix documenting:

- Existing setting.
- Existing location.
- Existing persistence mechanism.
- Current scope.
- Proposed location.
- Proposed label.
- Proposed scope.
- Applicable space types.
- Migration implications.

Distinguish between:

- Application-wide preferences.
- User-level preferences.
- Device-level preferences.
- Space-level preferences.
- Account-level preferences.
- Client or engagement-level preferences.

Do not silently change the scope of an existing setting.

Preserve existing values, permissions, routes, deep links and behaviour.

Commonly used preferences should be accessible within approximately two navigation steps from Settings.

## 4. Application-wide naming and terminology

Conduct a naming audit across the application.

Review:

- Screen titles.
- Navigation destinations.
- Section headings.
- Dialog titles.
- Buttons.
- Menu entries.
- Empty states.
- Financial terminology.

Use concise, conventional and recognisable terminology.

Destinations and sections should generally use nouns or noun phrases. Actions should use clear verbs.

Do not begin ordinary screen titles or section headings with conversational phrases such as How, What or Where.

Examples:

| Avoid | Preferred |
|---|---|
| How money comes in | Income sources |
| Look | Appearance |
| New client | Create client |
| New engagement | Create engagement |
| New invoice | Create invoice |
| Issue report | Report issue |
| Connected services | Integrations |
| Manage your data | Data & backup |
| How this was calculated | Calculation breakdown |
| Financial preferences | Specific setting names |

Use grammatical judgement rather than rigidly enforcing noun-only titles for action-oriented screens.

Avoid verbosity, invented terminology, redundant wording and inconsistent labels for the same operation.

Maintain consistent capitalisation and terminology throughout the application.

Do not remove useful explanatory text merely to shorten labels.

## 5. Optional tax computation

Tax computation must be optional and configurable independently for each space.

### 5.1 Configuration

Provide an appropriate control under:

**Settings → Space settings → Tax**

The primary control should be labelled **Tax computation**.

Requirements:

- Disabled by default for newly created spaces.
- Preserve existing users' tax preferences and applicable configurations.
- Allow users to enable or disable automatic tax computation.
- Display relevant tax configuration when enabled.
- Avoid exposing irrelevant tax configuration for unsupported jurisdictions or regimes.
- Do not force users to complete tax setup to use unrelated financial functionality.

### 5.2 Disabled behaviour

When automatic tax computation is disabled:

- Stop generating automatic tax estimates and projections.
- Stop creating new automatically computed tax obligations.
- Disable reminders specifically associated with automatic tax estimates.
- Remove unnecessary automatic tax prompts from operational screens.
- Preserve access to historical tax records and existing obligations.

Disabling computation must not:

- Delete tax payments.
- Erase historical tax records.
- Reverse existing liabilities.
- Change historical financial statements.
- Imply that the user is legally exempt from taxation.
- Disable unrelated accounting functionality.
- Prevent recording actual tax payments or manually recognised obligations where supported.

Existing liabilities must remain visible and accurately represented.

### 5.3 Re-enablement

Re-enabling tax computation must not silently create duplicate obligations, retrospectively rewrite closed periods or generate unsupported historical liabilities.

Document the effective-date behaviour and obtain user confirmation for any historical recalculation.

**Tax computation is optional. Financial record integrity is mandatory.**

## 6. Category management

Categories must be user-controlled rather than imposed by Pesa Clarity.

### 6.1 Category selection

During space creation, offer two options:

**Default categories**

Use Pesa Clarity's predefined category template, with the ability to customise it.

**Custom categories**

Start with an empty user-facing category structure and create categories independently.

Neither option should compromise the underlying accounting engine.

A clean category structure must not prevent recording transactions or recognising their correct accounting treatment.

Provide a meaningful uncategorised state when necessary.

### 6.2 Category operations

Under Settings → Space settings → Categories, support:

- Creating categories.
- Creating subcategories.
- Renaming categories.
- Archiving and restoring categories.
- Reorganising category hierarchies.
- Merging categories.
- Importing default categories later.
- Searching categories.
- Managing category structures independently per space.

Allow users to create subcategories under both default and custom categories.

Do not force users to retain predefined categories.

Prevent circular hierarchies, invalid parent relationships and accidental destructive operations.

Category merges must preserve transaction associations and accounting integrity.

Archiving a category must not remove historical transactions or make historical reports inaccurate.

### 6.3 Existing users

Existing users must retain:

- Categories and subcategories.
- Transaction associations.
- Category identifiers where applicable.
- Custom categorisation rules.
- Historical reports.
- Budget associations.

Do not force a category reset.

Any optional restructuring of existing categories must include a preview and explicit user confirmation.

### 6.4 Default category taxonomy audit

The current default category list requires a comprehensive review.

The final replacement taxonomy has not yet been approved.

Before implementing new defaults:

1. Extract all existing category definitions from the source code and persistence layer.
2. Identify their identifiers, parent relationships and applicable space types.
3. Identify overlapping, redundant, ambiguous and incorrectly classified categories.
4. Inspect SMS parser mappings, categorisation rules, budgets, reports and accounting dependencies.
5. Identify categories being incorrectly used as substitutes for accounting classifications.
6. Propose revised default templates for Personal, Consulting and Retail.
7. Produce an old-to-new category mapping.
8. Document migration and backward-compatibility implications.

The proposed taxonomy must be:

- Logical.
- Concise.
- Clearly differentiated.
- Relevant to the selected space.
- Extensible.
- Easy to understand.
- Free from unnecessary overlap.
- Appropriate for the application's supported markets.

Consider Kenyan financial behaviour and payment mechanisms, including mobile money, savings products, borrowing facilities and common household expenditure, without making the entire category architecture country-specific.

Avoid unnecessarily deep hierarchies.

Do not approve or implement a replacement taxonomy without owner review.

## 7. Accounting invariants

User-facing categories must remain independent of underlying accounting treatment.

This is a mandatory architectural and financial requirement.

| Transaction | Required treatment |
|---|---|
| Internal transfer | Movement between assets |
| Savings contribution | Asset movement |
| Savings withdrawal | Asset movement |
| Investment purchase | Asset acquisition |
| Investment disposal | Asset disposal with applicable gain or loss recognition |
| Loan disbursement | Asset increase and liability recognition |
| Loan principal repayment | Liability reduction |
| Loan interest | Financial expense |
| Transaction fee | Financial expense |
| Refund | Appropriate reversal or adjustment of the original transaction |
| Client advance | Appropriate liability recognition until earned |

Savings, investments, internal transfers and loan principal repayments must not be classified as ordinary expenses merely because money leaves an account.

Loan disbursements must not inflate income.

Custom category names must never determine whether a transaction represents income, expenditure, an asset movement or a liability movement.

Preserve the accounting treatment of M-Pesa transfers, Ziidi, M-Shwari, Fuliza and other supported financial products.

Where a transaction contains multiple financial components, recognise each component correctly.

For example, a loan repayment may include principal, interest and fees. Only the applicable expense components should affect expenditure.

Validate the effects on:

- Account balances.
- Income.
- Expenses.
- Cash flow.
- Assets.
- Liabilities.
- Net worth.
- Profitability.
- Budgets.
- Tax calculations.
- Financial statements.

Do not regress the previously deployed accounting improvements.

## 8. Financial intelligence architecture

Establish five independent analytical dimensions.

| Dimension | Purpose |
|---|---|
| Category | Identifies where money goes |
| Accounting treatment | Identifies how a transaction affects financial position |
| Spending priority | Identifies how necessary expenditure is to the user |
| Budget performance | Measures actual expenditure against planned expenditure |
| Leakage assessment | Identifies avoidable or inefficient financial expenditure |

Do not combine these dimensions into a single classification field or enum.

A transaction may simultaneously belong to a category, represent an accounting expense, satisfy a basic need, exceed a budget and contain a financial leakage component.

These attributes must coexist without creating contradictory financial results.

Financial intelligence must not modify accounting entries merely because an analytical classification changes.

Inspect existing models before proposing additional persistence structures.

Avoid creating redundant sources of truth.

## 9. Spending priorities

Introduce user-controlled spending priorities for Personal spaces.

The primary classifications should be:

### Basic needs

Expenditure the user considers essential to their circumstances.

### Secondary needs

Expenditure that supports productivity, convenience, personal development or quality of life.

### Luxuries

Optional lifestyle expenditure that the user does not consider necessary.

### Unclassified

Expenditure for which a spending priority has not been established.

These classifications are subjective and must remain under user control.

For example, internet access may be a basic need for a remote worker and a secondary need for another user.

Do not enforce universal definitions of needs and luxuries.

### 9.1 Classification rules

Support classification preferences at appropriate levels:

- Category.
- Subcategory.
- Payee.
- Individual transaction or transaction component.

Establish deterministic rule precedence.

Individual transaction overrides must take precedence over automated rules.

Document how conflicts between category, subcategory and payee rules are resolved.

Allow users to apply a classification to future matching transactions.

Historical reclassification must require explicit confirmation and provide a preview of affected records.

Do not force users to classify every transaction.

### 9.2 Financial behaviour

A luxury is not automatically a financial leakage.

Secondary needs are not automatically unnecessary expenditure.

Basic needs can contain avoidable costs.

Do not impose universal spending ratios, moral judgements or unsupported recommendations.

Spending priorities should initially apply to Personal spaces.

Consulting and Retail require different analytical structures, such as direct costs, operating expenses, overheads and avoidable expenditure. Do not impose household spending priorities on business accounting.

## 10. Financial costs

Introduce or improve reliable identification and tracking of financial costs independently of user-facing category names.

Review the following financial cost groups:

| Financial cost | Examples |
|---|---|
| Transaction fees | Mobile money charges, bank transfers, withdrawal fees |
| Account charges | Maintenance fees, card fees, service charges |
| Borrowing costs | Loan interest, overdraft interest, Fuliza charges |
| Penalties | Late payment fees, default charges, tax penalties |
| Currency costs | Conversion fees, explicit exchange commissions |
| Investment costs | Brokerage fees, management fees |

This is a proposed financial cost taxonomy, not the approved default category list.

Financial cost recognition must use reliable transaction information and accounting treatment.

Do not rely exclusively on category names.

### 10.1 Transaction parsing

Audit existing transaction ingestion and SMS parsing to establish whether financial charges are:

- Explicitly identified.
- Embedded in transaction amounts.
- Recorded separately.
- Included in another transaction component.
- Missing from available source information.

Do not invent charges that cannot be established from source data.

Prevent double counting when a charge appears in both a transaction message and a separate fee record.

Where appropriate, preserve the relationship between the underlying transaction and its associated financial charges.

Distinguish exchange fees from genuine foreign exchange gains and losses.

### 10.2 Reporting

Financial costs must be reported as components of existing expenditure, not additional expenditure.

Allow users to understand:

- Total financial costs.
- Financial costs by type.
- Financial costs by account or provider.
- Financial costs over time.
- Recurring charges.
- Borrowing costs.
- Avoidable financial costs.

Do not classify every financial cost as leakage.

## 11. Financial leakage

Financial leakage represents expenditure identified as avoidable, unwanted, wasteful or inefficient.

Leakage is an analytical assessment, not an accounting category.

It must operate independently of spending priorities and user-facing category structures.

### 11.1 Leakage states

Support meaningful states such as:

**Not assessed**

Insufficient information or no assessment performed.

**Potential leakage**

Evidence suggests expenditure may be avoidable or inefficient, but confirmation is outstanding.

**Confirmed leakage**

Reliable evidence or explicit user confirmation establishes that the expenditure was avoidable or unwanted.

**Dismissed**

The user has reviewed the assessment and determined that it should not be treated as leakage.

Determine the appropriate internal representation after auditing existing models.

### 11.2 Leakage recognition

Examples of potential or confirmed leakage include:

- Duplicate charges.
- Unwanted recurring subscriptions.
- Avoidable late payment penalties.
- Unnecessary transaction charges.
- Excessive withdrawal frequency.
- Recurring borrowing charges associated with avoidable borrowing patterns.
- Unnecessary currency conversions.
- User-designated unwanted expenditure.
- Avoidable portions of budget overruns.

Normal financial costs are not automatically leakage.

Ordinary loan interest, legitimate transaction fees and necessary financial services may represent reasonable expenditure.

Do not assume a subscription is unused without supporting evidence or user confirmation.

### 11.3 When leakage starts counting

Confirmed leakage starts counting from the first qualifying expenditure.

Do not impose an arbitrary universal monetary threshold.

Potential leakage must remain separate from confirmed leakage.

A detection rule may use relevant evidence such as:

- Frequency.
- Recurrence.
- Magnitude.
- Historical patterns.
- Relative cost.
- Duplicate transaction evidence.
- Established user preferences.
- Verified alternatives.

Any threshold or heuristic must have a documented rationale.

Do not classify expenditure as confirmed leakage solely because a heuristic has been triggered.

### 11.4 User control

Users must be able to:

- Confirm potential leakage.
- Dismiss incorrect suggestions.
- Mark expenditure as leakage.
- Review the reason for an assessment.
- Reverse previous classifications.
- Establish preferences for future matching transactions.
- Inspect the transactions contributing to leakage totals.

Do not automatically apply historical classifications without confirmation.

Avoid repeatedly suggesting dismissed assessments unless materially new evidence exists.

### 11.5 Partial leakage

Leakage must support individual expense components rather than assuming an entire transaction is wasteful.

Example:

An electricity payment contains:

- Electricity consumption: KES 3,000.
- Avoidable late payment penalty: KES 200.

The total expenditure is KES 3,200.

Only KES 200 should count as confirmed leakage if the penalty is established as avoidable.

The underlying electricity expenditure remains a basic need.

Where a transaction cannot be reliably decomposed, do not fabricate component amounts.

### 11.6 Leakage integrity

Ensure that:

- Confirmed and potential leakage do not overlap for the same assessed amount.
- Multiple detection rules do not count the same amount repeatedly.
- Leakage cannot exceed the applicable recognised expenditure.
- Refunds, reversals and recoveries are handled correctly.
- Historical trends use appropriate transaction dates.
- Assessments remain traceable to source transactions.
- Currency conversion follows existing reporting policies.
- Leakage assessments never alter journal entries or account balances.

Do not present hypothetical savings as money already recovered.

## 12. Budget intelligence

Budget performance must remain independent of financial leakage.

### 12.1 Budget variance

Overspending occurs when actual applicable expenditure exceeds the budget for the relevant period.

For a budget of KES 10,000 and actual expenditure of KES 14,000:

- Budget: KES 10,000.
- Actual expenditure: KES 14,000.
- Overspending: KES 4,000.
- Budget utilisation: 140%.

Overspending begins counting immediately when the applicable budget is exceeded.

Use the existing budget model and accounting semantics where correct.

Audit handling of:

- Budget periods.
- Category and subcategory budgets.
- Nested budgets.
- Budget revisions.
- Carryovers.
- Refunds.
- Transaction splits.
- Multi-currency expenditure.
- Archived categories.
- Unbudgeted expenditure.
- Zero-value budgets.

Prevent double counting between parent and child budgets.

### 12.2 Overspending and leakage

Overspending is not automatically leakage.

Examples:

| Scenario | Overspending | Leakage |
|---|---|---|
| Emergency medical expense | Yes | No |
| Grocery expenditure affected by inflation | Yes | Not necessarily |
| Unplanned luxury purchase | Yes | Potential |
| Avoidable late payment penalty | Possibly | Confirmed when established |
| Unwanted subscription within budget | No | Confirmed when established |

A user can remain within budget while experiencing financial leakage.

Unbudgeted expenditure is not automatically leakage.

Overspending may trigger a potential leakage assessment when supported by relevant evidence.

Do not automatically classify the entire budget overrun as leakage.

### 12.3 Historical budget integrity

Budget revisions must not silently erase historical budget variances.

Preserve the distinction between original plans, revised plans and actual expenditure where supported by the architecture.

Propose an appropriate effective-date or budget revision model if the current implementation cannot represent this accurately.

Do not introduce unnecessary schema complexity without demonstrating the need.

Budget variance and leakage must never be added together as though they represent independent financial losses.

## 13. Insights redesign

Improve Insights to provide understandable and actionable financial intelligence.

Do not overload Home with every available analytical metric.

Insights should contain appropriate drill-downs and period comparisons.

### 13.1 Spending priorities

Display expenditure across:

- Basic needs.
- Secondary needs.
- Luxuries.
- Unclassified expenditure.

Show amounts, percentages and historical trends.

Allow users to inspect contributing categories and transactions.

The spending priority breakdown must reconcile to the applicable total expenditure.

Do not exclude unclassified expenditure to make the percentages appear complete.

### 13.2 Financial costs

Display:

- Total financial costs.
- Cost breakdown.
- Recurring financial charges.
- Historical trends.
- Account or provider breakdowns where reliable.

Clearly distinguish ordinary financial costs from avoidable financial costs.

### 13.3 Financial leakage

Display:

- Confirmed leakage.
- Potential leakage.
- Leakage breakdown.
- Historical trends.
- Reasons for assessments.
- Relevant transactions.
- Review actions.

Potential leakage must not be presented as established financial loss.

Avoid exaggerated savings claims.

### 13.4 Budget performance

Display:

- Planned expenditure.
- Actual expenditure.
- Remaining budget.
- Overspending.
- Budget utilisation.
- Relevant category breakdowns.
- Historical comparisons.

Distinguish budget performance from leakage.

### 13.5 Cross-dimensional analysis

Where useful, allow users to understand:

- Basic needs that exceed their budgets.
- Luxury expenditure that remains within budget.
- Avoidable charges associated with essential expenditure.
- Recurring financial costs.
- Confirmed leakage within budget.
- Spending priorities associated with budget overruns.

Avoid unnecessary dashboards or duplicated charts.

Use progressive disclosure and meaningful drill-downs.

### 13.6 Example reconciliation

Given total monthly expenditure of KES 80,000:

| Spending priority | Amount |
|---|---:|
| Basic needs | KES 44,000 |
| Secondary needs | KES 20,000 |
| Luxuries | KES 12,000 |
| Unclassified | KES 4,000 |
| Total | KES 80,000 |

If confirmed leakage is KES 1,850 and potential leakage is KES 2,400, these amounts are already included within the KES 80,000 expenditure.

They must not increase total expenditure to KES 84,250.

Likewise, budget overruns and financial costs are analytical views of applicable existing expenditure, not additional expenses.

## 14. Financial literacy and recommendations

Financial intelligence should help users understand their financial behaviour without imposing financial decisions.

Recommendations must:

- Be grounded in available data.
- Explain their reasoning.
- Distinguish observations from assumptions.
- Respect user-defined priorities.
- Avoid shaming users.
- Avoid unsupported financial advice.
- Avoid arbitrary universal spending ratios.
- Allow users to dismiss irrelevant recommendations.

Do not require AI to perform deterministic financial calculations.

Accounting, budget calculations and leakage totals must remain reproducible and testable.

AI may assist with explanations or suggestions where appropriate, but must not become the source of truth for financial records.

Preserve offline functionality for core financial operations.

## 15. Data integrity and architecture

Before introducing new models, inspect the existing architecture and determine whether current structures can be extended safely.

Preserve:

- Existing accounting records.
- Transaction identifiers.
- Category associations.
- Financial statements.
- Historical balances.
- Reconciliation records.
- Budgets.
- Tax records.
- Invoice and payment records.
- Existing preferences.
- Space isolation.
- Backup and restoration compatibility.
- Existing supported export and integration functionality.

Use existing canonical monetary representations and rounding policies.

Do not introduce floating-point financial calculations where exact monetary arithmetic is required.

Ensure deterministic rule evaluation, stable identifiers and appropriate indexing.

Avoid expensive repeated full-history calculations when incremental or cached approaches can safely produce equivalent results.

Do not introduce unnecessary database migrations for presentation-only changes.

Where schema changes are necessary, provide:

- Justification.
- Proposed schema.
- Migration strategy.
- Backward-compatibility analysis.
- Recovery strategy.
- Performance implications.
- Test coverage.

Any new user preferences or analytical assessments must have clearly documented persistence, backup and restoration behaviour.

## 16. Testing and acceptance criteria

Provide comprehensive regression coverage.

At minimum, test the following scenarios.

### Settings

- Switching between multiple spaces of the same type.
- Switching between Personal, Consulting and Retail.
- Preservation of existing settings.
- Correct scope of preferences.
- No cross-space configuration leakage.
- Existing routes and deep links remain functional.

### Tax

- New space with computation disabled.
- Existing space with computation enabled.
- Disabling computation with outstanding liabilities.
- Preservation of historical tax payments.
- Re-enablement without duplicate obligations.
- No unintended retrospective computation.

### Categories

- Space created with default categories.
- Space created with custom categories.
- Recording transactions without predefined categories.
- Creating and reorganising subcategories.
- Renaming, merging and archiving categories.
- Importing defaults without overwriting custom categories.
- Preservation of existing transaction and budget associations.
- Prevention of circular hierarchies.

### Accounting

- Internal transfers.
- Savings contributions and withdrawals.
- Investment purchases and disposals.
- Loan disbursements.
- Principal repayments.
- Interest and fees.
- Fuliza transactions.
- Refunds and reversals.
- Split transactions.
- Custom category names that conflict with accounting terminology.

### Spending priorities

- Basic, secondary and luxury classifications.
- Unclassified expenditure.
- Conflicting automated rules.
- Transaction-level overrides.
- Future-only classification changes.
- Explicit historical reclassification.
- Space isolation.

### Leakage

- Ordinary transaction fee not automatically classified as leakage.
- Confirmed avoidable penalty.
- Potential recurring subscription leakage.
- User-confirmed unwanted expenditure.
- Dismissed assessment.
- Duplicate detection rules.
- Partial transaction leakage.
- Refunds and reversals.
- Confirmed leakage within budget.
- Necessary expenditure exceeding budget without leakage.
- Luxury expenditure without leakage.
- Accurate handling of financial costs and multi-currency records.

### Budgets

- Expenditure below budget.
- Expenditure exactly equal to budget.
- Expenditure exceeding budget.
- Zero-value budget.
- Unbudgeted expenditure.
- Nested budgets.
- Budget revisions.
- Refunds and reversals.
- Historical budget variance preservation.
- No double counting between leakage and budget variance.

### Financial reconciliation

Demonstrate that all analytical breakdowns reconcile to their applicable source expenditure.

Changing a spending priority or leakage assessment must not change account balances, recognised income, expenses, assets, liabilities or net worth.

Run existing accounting, migration, integration and financial regression suites.

Do not remove or weaken existing tests to make new changes pass.

## 17. Design approval and implementation gates

Do not immediately implement the proposed architecture.

First deliver a comprehensive design and audit package containing:

1. Current Settings implementation audit.
2. Existing and proposed Settings navigation hierarchy.
3. Settings scope matrix.
4. Application-wide naming audit.
5. Existing category taxonomy inventory.
6. Proposed default category templates for Personal, Consulting and Retail.
7. Old-to-new category mapping.
8. Accounting dependency analysis.
9. Tax computation configuration specification.
10. Spending priority classification specification.
11. Financial cost recognition specification.
12. Leakage detection rules and lifecycle.
13. Budget variance specification.
14. Proposed financial intelligence architecture.
15. Data model and persistence implications.
16. Migration and backward-compatibility assessment.
17. Implementation phases.
18. Acceptance criteria and regression test plan.

Provide UI mockups for:

- Settings.
- Space switcher.
- Space-specific settings.
- Tax.
- Categories.
- Default versus custom category selection.
- Category hierarchy management.
- Spending priority configuration.
- Transaction classification.
- Spending priorities in Insights.
- Financial costs.
- Financial leakage.
- Leakage review.
- Budget performance.

The mockups should use realistic data and the existing Pesa Clarity design system.

Identify reusable components and avoid unnecessary visual redesign.

Stop for owner approval before implementing the replacement category taxonomy, major Settings restructuring, new financial intelligence architecture or schema changes.

Previously approved Personal and Consulting work may continue independently where there is no dependency or conflict.

## 18. Implementation priorities

After approval, sequence implementation according to dependencies.

**Phase 1 — Foundations**

- Accounting and classification dependency audit.
- Settings scope audit.
- Category taxonomy design.
- Financial intelligence domain design.

**Phase 2 — Configuration**

- Settings restructuring.
- Shared space switcher.
- Naming improvements.
- Optional tax computation.
- Category management.

**Phase 3 — Financial intelligence**

- Financial cost recognition.
- Spending priorities.
- Classification rules.
- Leakage assessment.
- Budget intelligence.

**Phase 4 — Insights**

- Spending priority reporting.
- Financial cost reporting.
- Leakage reporting.
- Budget performance.
- Drill-downs and explanations.

**Phase 5 — Validation**

- Accounting regression tests.
- Migration tests.
- Performance testing.
- Accessibility testing.
- Android and iOS validation.
- Existing user upgrade testing.
- Backup and restoration testing.

Adjust the sequence where the source audit establishes a better dependency order.

Explain any deviations.

## 19. Development workflow

Coordinate this work within the existing improvement branch:

`feat/personal-and-consulting-experience`

Use atomic Conventional Commits.

Maintain a single coherent PR for the current improvement initiative.

Do not reopen the previously deployed rehabilitation PR.

Do not overwrite unrelated changes already in progress.

Document architectural decisions, implementation trade-offs, known limitations and unresolved issues.

Do not merge, publish or deploy to production without explicit owner approval.

## 20. Final deliverables

Following implementation and validation, provide:

- Implementation summary.
- Architecture and domain model documentation.
- Final Settings hierarchy.
- Final category taxonomy.
- Classification rule documentation.
- Leakage detection specifications.
- Budget calculation specifications.
- Migration documentation.
- Screenshots.
- Test results.
- Known limitations.
- Performance findings.
- Upgrade and recovery instructions.
- PR reference and commit summary.
- Appropriate test builds.

Clearly distinguish verified functionality from assumptions, incomplete work and untested scenarios.

Do not declare the work complete solely because the application builds.

## 21. Non-negotiable principles

- Users control their financial preferences.
- Tax computation is optional.
- Categories are customisable.
- Accounting treatment is independent of category names.
- Spending priorities are subjective.
- Luxuries are not automatically leakage.
- Overspending is not automatically leakage.
- Financial costs are not automatically leakage.
- Potential leakage is not confirmed financial loss.
- Analytical classifications must not modify accounting records.
- Financial amounts must not be double counted.
- Existing users must not lose data or preferences.
- Financial calculations must be deterministic and explainable.
- Core financial functionality must remain accessible without unnecessary complexity.
- Major design and architectural decisions require owner approval.

Pesa Clarity should evolve beyond conventional expense tracking into a reliable, personalised financial intelligence platform while remaining simple, accessible, free and open source.

Begin with the audit and design package. Do not proceed directly to implementation.