#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
SECRETS_FILE="$PROJECT_DIR/.secrets.env"

failures=0
warnings=0

pass() {
  echo "PASS: $1"
}

warn() {
  echo "WARN: $1"
  warnings=$((warnings + 1))
}

fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "FAIL: required command '$command_name' is not available"
    exit 1
  fi
}

check_path_exists() {
  local path="$1"
  local label="$2"
  if [ -e "$path" ]; then
    pass "$label exists at $path"
  else
    fail "$label is missing at $path"
  fi
}

check_recent_backup() {
  local backup_root="$1"
  local recent_file
  recent_file="$(find "$backup_root" -type f -mtime -7 2>/dev/null | head -n 1 || true)"
  if [ -n "$recent_file" ]; then
    pass "recent backup artifact found: $recent_file"
  else
    warn "no backup file newer than 7 days found in $backup_root"
  fi
}

check_container_health() {
  local container_name="$1"
  local label="$2"
  local exists state health

  exists="$(docker inspect "$container_name" >/dev/null 2>&1; echo $?)"
  if [ "$exists" -ne 0 ]; then
    warn "$label container '$container_name' is not present"
    return
  fi

  state="$(docker inspect --format '{{.State.Status}}' "$container_name")"
  health="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$container_name")"

  if [ "$state" = "running" ] && { [ "$health" = "healthy" ] || [ "$health" = "none" ]; }; then
    pass "$label container '$container_name' is $state/$health"
  else
    warn "$label container '$container_name' is $state/$health"
  fi
}

require_command docker
require_command df
require_command find

if [ ! -f "$ENV_FILE" ]; then
  echo "FAIL: .env file not found at $ENV_FILE"
  exit 1
fi

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

for var in SSD_VOLUME_ROOT HHD_VOLUME_ROOT CONFIG_ROOT BACKUP_ROOT PHOTOS_ROOT MEDIA_ROOT; do
  if [ -z "${!var:-}" ]; then
    echo "FAIL: required variable $var is not set in $ENV_FILE"
    exit 1
  fi
done

CONFIG_BASE="${SSD_VOLUME_ROOT}${CONFIG_ROOT}"
BACKUP_BASE="${HHD_VOLUME_ROOT}${BACKUP_ROOT}"
PHOTOS_BASE="${HHD_VOLUME_ROOT}${PHOTOS_ROOT}"
MEDIA_BASE="${HHD_VOLUME_ROOT}${MEDIA_ROOT}"

echo "=== Backup Verification ==="

check_path_exists "$ENV_FILE" ".env"
check_path_exists "$SECRETS_FILE" ".secrets.env"
check_path_exists "$PROJECT_DIR/compose" "compose directory"
check_path_exists "$CONFIG_BASE" "config root"
check_path_exists "$BACKUP_BASE" "backup root"

if [ -d "$PHOTOS_BASE" ]; then
  pass "photos root exists at $PHOTOS_BASE"
else
  warn "photos root not found at $PHOTOS_BASE"
fi

if [ -d "$MEDIA_BASE" ]; then
  pass "media root exists at $MEDIA_BASE"
else
  warn "media root not found at $MEDIA_BASE"
fi

if [ -d "$BACKUP_BASE" ]; then
  available_kb="$(df -Pk "$BACKUP_BASE" | awk 'NR==2 {print $4}')"
  if [ -n "$available_kb" ] && [ "$available_kb" -ge 5242880 ]; then
    pass "backup root has at least 5 GB free space"
  else
    warn "backup root has less than 5 GB free space"
  fi

  if [ -w "$BACKUP_BASE" ]; then
    pass "backup root is writable"
  else
    fail "backup root is not writable"
  fi

  check_recent_backup "$BACKUP_BASE"
fi

check_container_health duplicati "Duplicati"
check_container_health immich-postgres "Immich Postgres"
check_container_health uptime-kuma "Uptime Kuma"

echo ""
if [ "$failures" -gt 0 ]; then
  echo "Backup verification completed with $failures failure(s) and $warnings warning(s)."
  exit 1
fi

echo "Backup verification completed with $warnings warning(s)."