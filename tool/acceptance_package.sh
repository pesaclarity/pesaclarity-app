#!/usr/bin/env bash
# Writes the October acceptance package (PDF, JSON summary, reconciliation
# report) to docs/audit/acceptance/ from the end-to-end acceptance test.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter test test/money_audit/consulting_october_acceptance_test.dart \
  --dart-define=WRITE_ACCEPTANCE=true
ls -l docs/audit/acceptance/
