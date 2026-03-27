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

# Return success if any of the given container names are currently running.
has_running_container() {
  local name
  # If docker is not available, treat as "no containers running" and let other
  # checks (like compose validation) surface any real problems.
  if ! command -v docker >/dev/null 2>&1; then
    return 1
  fi
  for name in "$@"; do
    if docker ps --format '{{.Names}}' | grep -qw "$name"; then
      return 0
    fi
  done
  return 1
}

echo "=== Full Preflight ==="
echo "Project dir: $PROJECT_DIR"

cd "$PROJECT_DIR"

run_step "Compose validation" bash "$PROJECT_DIR/scripts/compose.validate.sh"

if has_running_container "gluetun" "qbittorrent"; then
  run_step "VPN leak test" bash "$PROJECT_DIR/scripts/ops/vpn-leak-test.sh"
  run_step "Backup verification" bash "$PROJECT_DIR/scripts/ops/backup-verify.sh"
else
  echo ""
  echo "=== VPN leak test ==="
  echo "SKIP: media stack containers (gluetun/qbittorrent) are not running."
  echo ""
  echo "=== Backup verification ==="
  echo "SKIP: media stack containers (gluetun/qbittorrent) are not running."
fi

echo ""
echo "PASS: full preflight completed successfully"
