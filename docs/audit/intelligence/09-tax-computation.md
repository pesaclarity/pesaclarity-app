# 09 · Tax computation configuration

## 1. Today

| Fact | Source |
|---|---|
| Switch `TaxSettings.optedIn`, stored in each space's `tax.settings` | `domain/tax/tax_estimate.dart:13-28`, `features/tax/application/tax_providers.dart:39-56` |
| `taxApplies = kind == business || optedIn` — business is always on | `tax_estimate.dart:9-10` |
| UI "Track my tax", Personal kind only | `features/tax/presentation/tax_opt_in_card.dart:16-48`, `profile/presentation/profile_screen.dart:394-399` |
| Gates: filing and amendment controls, tax reminders | `tax_filing_controls.dart:62,194`, `tax_amendment_controls.dart:49`, `reminders/application/reminders_controller.dart:352` |
| Obligations are written **only** by user actions (Keep last month's TOT, Create instalments) | `tax/application/tax_obligations_providers.dart:229-243`, `tax_filing_actions.dart:91-104` |
| `record` returns the existing row for the same (kind, period); never rewrites | `data/repositories/tax_obligations_repository.dart:20-50` |
| Amendments are append-only | `tables.dart:2783-2814` |
| Turning off "only hides tax; no record is deleted" | `tax_opt_in_card.dart:43-48` |

So most of brief §5 already holds for Personal. The gap is business spaces
and the label/location.

## 2. Specification

**Control**: Settings › Space settings › Tax › **Tax computation** (switch).
Stored in the existing key `tax.settings.optedIn` (no schema change).

| Case | Value |
|---|---|
| New Personal / Household / Other space | off (as today) |
| New business space (Consulting, Retail) | **off** (brief §5.1) — changes `taxApplies` (D-1) |
| Existing Personal with `optedIn` | unchanged |
| Existing business space | **on**, written once as `optedIn: true, optedInOn: <upgrade day>` so behaviour is preserved (brief §5.1 "preserve existing users' tax preferences") |

Implementation sketch (Phase 2): `taxApplies = settings.optedIn`; a one-off
settings upgrade writes `optedIn: true` for business spaces whose
`tax.settings` lacks the key. Idempotent; settings-only, no table change.

**When on**, Tax shows: Files as (individual/company), VAT registered, Set
aside share, Clients who withhold (Consulting), Effective from (read-only
`optedInOn`). Regime rows the pack does not support for the space kind are
hidden (e.g. VAT returns stay "Verify with KRA", `tax_obligations_repository.dart:26-28`).

**When off**:

| Stops | Keeps |
|---|---|
| Estimates, set-aside prompts, TOT/instalment offers | Tax screen reachable from Settings › Tax › "Tax records" |
| New obligations (no Keep / Create buttons) | Existing obligations, amendments, allocations, filed status |
| Tax-estimate reminders | Recording a KRA payment (Tax system category) and allocating it to an existing obligation |
| Tax prompts on Home / Insights | Statements: tax paid stays a `tax` expense in books (`book_account.dart:46`) |

Copy when off: "Tax computation is off. Existing records stay. This does
not mean no tax is owed."

**Re-enable**: shows "Compute from" = first day of the current month
(default) or a chosen earlier month. Earlier months are **previewed** (list
of periods, estimate, already kept?) and need confirmation. Kept periods
are never recomputed (`record` returns the kept id). Closed periods
(`period_closes`, `tables.dart:2687`) are excluded from recalculation.

## 3. Proof

- Re-enable cannot duplicate: same (kind, period) returns the kept id —
  covered by `test/data/tax_obligations_test.dart`.
- Disable deletes nothing: switch writes only `tax.settings`
  (`tax_providers.dart:45-50`).

## 4. Owner decision

**D-1**: new business spaces default off (brief) vs on (current owner
decision 2026-12-15, `tax_estimate.dart:5-8`). The brief and the earlier
decision conflict; this doc follows the brief and preserves existing
spaces. Needs explicit confirmation.
