# Working agreement for agents (and humans) on Pesa Clarity

This file records the owner's workflow for the "Second Audit and Next
Implementation Phase" programme. It **supersedes** any earlier guidance that
asked for a separate branch or pull request per phase or per fix.

## Branch and pull request

- All work for the programme goes on **one branch**:
  `feat/financial-and-consulting-rehabilitation`, cut from `dev`.
- Do not create other branches or git worktrees for this work.
- There is **one pull request**, into `dev`, opened as a draft.
- Nothing is merged without the owner's explicit approval.
- Never force-push. Never push to or touch `main`.

## The eight phases

1. Personal finance integrity
2. Ledger integrity and reconciliation
3. Fiscal and tax
4. Canonical clients
5. Invoice accounting and payment reconciliation
6. Personal UX
7. Consulting UX
8. Production readiness and regression

## Commits

- Conventional Commits: `<type>(<scope>): <description>`
  (types: feat, fix, perf, refactor, docs, test, build, ci, chore, revert,
  style; see `tool/check.env`).
- Atomic, reviewable commits, one per checkpoint. No "WIP" commits.
- No co-author trailers, model names, session links or agent identifiers.

## Approval gates

Stop and ask the owner before:

- any major schema change (new tables, foreign keys, destructive or
  backfilling migrations beyond small additive columns);
- any navigation redesign.

Write the proposal under `docs/audit/` and wait.

## Financial rules

- Never change expected values in tests (especially `test/money_audit/`)
  to make a test pass. Fix the code, or document the discrepancy.
- Never silently rewrite financial history. Corrections are explicit,
  attributable entries with a reason; inferred data is shown as inferred
  and must be confirmed before it drives planning.
- Migrations are transactional, idempotent, non-destructive and tested.
- Use synthetic data only in tests, fixtures, docs and screenshots.

## Checks

Before each push: `flutter analyze`, `flutter test`, `tool/check --fast`
(layer baseline and duplication budget must not grow), and
`tool/accessibility.sh`. Record evidence in
`docs/audit/13-test-execution-results.md`.
