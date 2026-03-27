#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

run_step() {
  local title="$1"
  shift

  echo ""
  echo "=== $title ==="
  "$@"
}

echo "=== Full Preflight ==="
echo "Project dir: $PROJECT_DIR"

cd "$PROJECT_DIR"

run_step "Compose validation" bash "$PROJECT_DIR/scripts/compose.validate.sh"
run_step "VPN leak test" bash "$PROJECT_DIR/scripts/ops/vpn-leak-test.sh"
run_step "Backup verification" bash "$PROJECT_DIR/scripts/ops/backup-verify.sh"

echo ""
echo "PASS: full preflight completed successfully"