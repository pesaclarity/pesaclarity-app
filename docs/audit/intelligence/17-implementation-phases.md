# 17 · Implementation phases (after approval)

Sequenced by dependency. Runs after or beside the experience phases
(`docs/audit/experience/06-phases.md`) without touching their files.

| Phase | Scope | Schema | Depends on | Gate |
|---|---|---|---|---|
| I-0 | This package; characterisation tests (done) | none | – | owner review |
| I-1 Naming | Strings in 04 §1 that are not owned by the experience work; "Profile" → "Settings" | none | I-0 | owner OK on 04 |
| I-2 Settings | Sections, space switcher (reuse `SpacesSheet`), AI assistant merge (D-2), move operational rows; routes kept | none (D-2 is a settings key merge) | I-1 | navigation approval |
| I-3 Tax | `taxApplies = optedIn`, business upgrade write, Tax row for every space, off-state copy, re-enable preview | none | I-2 | D-1 |
| I-4 Categories foundation | SC-1, SC-2, SC-3; seeding guard (16 §2); restrict new user categories to income/expense; archive/restore; reorder; move under parent; search | SC-1..3 | I-2 | schema approval |
| I-5 Category templates | Default vs Custom at space creation; import defaults later; merge (SC-5); opt-in restructure with preview | SC-5 (SC-4 optional) | I-4, taxonomy approval | taxonomy approval |
| I-6 Financial costs | `ExpenditureLine`, `financial_costs.dart`, dedupe rules; Insights card; leakage stops counting fees | SC-8 | I-0 | C-4 approval |
| I-7 Priorities | SC-6, rules, precedence, Settings › Spending priorities, transaction classification sheet | SC-6 | I-4 (categories stable), I-6 (lines) | schema approval |
| I-8 Leakage | SC-7, rules R1–R8, review queue, migration offer for leak types | SC-7 | I-6, I-7 | schema approval |
| I-9 Budgets | utilisation fix B-3, unbudgeted row, parent/child view; SC-9 if D-7 | SC-9 optional | I-6 | D-7 |
| I-10 Insights | priority, costs, leakage, budget views; drill-downs; cross views | none | I-6..I-9 | design OK |
| I-11 Validation | accounting, migration, perf (10k rows < 150 ms per view), accessibility, Android/iOS, upgrade, backup/restore | – | all | release approval |

## Deviations from brief §18

- **Financial costs before priorities** (I-6 before I-7): fees must leave
  leakage and get their own line first, otherwise the priority view cannot
  reconcile to total expenditure (10 §2).
- **Tax before categories**: settings-only, no schema, unblocks a visible
  defect (business cannot opt out).
- **Naming first**: cheapest, removes Profile/Settings ambiguity that the
  Settings restructure depends on.
- Brief Phase 1 "foundations" is this package (I-0) and is done.
