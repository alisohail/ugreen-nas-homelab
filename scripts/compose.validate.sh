#!/bin/bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
SECRETS_FILE="$PROJECT_DIR/.secrets.env"
COMPOSE_DIR="$PROJECT_DIR/compose"

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available in PATH"
    exit 1
  fi
}

require_env_var() {
  local var_name="$1"
  if [ -z "${!var_name:-}" ]; then
    echo "ERROR: required variable $var_name is not set in env files"
    exit 1
  fi
}

validate_file() {
  local path="$1"
  if [ ! -e "$path" ]; then
    echo "ERROR: required path not found: $path"
    exit 1
  fi
}

run_config_check() {
  local label="$1"
  shift

  echo "=== Validating: $label ==="
  docker compose --project-name "${COMPOSE_PROJECT_NAME:-nas}" --env-file "$ENV_FILE" --env-file "$SECRETS_FILE" "$@" config >/dev/null
  echo "OK: $label"
  echo ""
}

run_preflight_checks() {
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  # shellcheck source=/dev/null
  source "$SECRETS_FILE"
  set +a

  for var in PIHOLE_PASSWORD TS_AUTHKEY VPN_USER VPN_PWD IMMICH_DB_PASSWORD; do
    require_env_var "$var"
  done
}

require_command docker
require_command chmod

validate_file "$ENV_FILE"
validate_file "$SECRETS_FILE"
validate_file "$COMPOSE_DIR/base.yml"
validate_file "$COMPOSE_DIR/core.yml"
validate_file "$COMPOSE_DIR/media.yml"
validate_file "$COMPOSE_DIR/photo.yml"
validate_file "$COMPOSE_DIR/utility.yml"

chmod 600 "$SECRETS_FILE"

run_preflight_checks

run_config_check "core only" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml"

run_config_check "arr stack" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml" \
  -f "$COMPOSE_DIR/media.yml"

if [ -e "$COMPOSE_DIR/helper/hwaccel.ml.yml" ]; then
  run_config_check "photo stack" \
    -f "$COMPOSE_DIR/base.yml" \
    -f "$COMPOSE_DIR/core.yml" \
    -f "$COMPOSE_DIR/photo.yml"
else
  echo "SKIP: photo stack (compose/helper/hwaccel.ml.yml not found)"
  echo ""
fi

run_config_check "utility stack" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml" \
  -f "$COMPOSE_DIR/utility.yml"

if [ -e "$COMPOSE_DIR/helper/hwaccel.ml.yml" ]; then
  run_config_check "all stacks" \
    -f "$COMPOSE_DIR/base.yml" \
    -f "$COMPOSE_DIR/core.yml" \
    -f "$COMPOSE_DIR/media.yml" \
    -f "$COMPOSE_DIR/photo.yml" \
    -f "$COMPOSE_DIR/utility.yml"
else
  echo "SKIP: all stacks (compose/helper/hwaccel.ml.yml not found; photo stack skipped)"
  echo ""
fi

echo "Compose validation completed successfully."
