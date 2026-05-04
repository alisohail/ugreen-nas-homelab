#!/bin/bash

# Update one container to a specific image tag (or tag@digest), validate,
# safely recreate, and print quick health/log output.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
LOG_FILE="$PROJECT_DIR/update.log"
SKIP_VALIDATE=false
SKIP_HEALTH=false

usage() {
  cat <<'EOF'
Update one container to a specific version in .env and safely recreate it.

Usage:
  bash scripts/ops/update-one-container.sh <container-name> <new-version>

Examples:
  bash scripts/ops/update-one-container.sh diun 4.31.0
  bash scripts/ops/update-one-container.sh diun latest@sha256:abc123...
  bash scripts/ops/update-one-container.sh sonarr 4.0.14

Optional:
  --log-file <path>  Append update records to a custom log file
  --skip-validate    Skip compose validation step
  --skip-health      Skip post-recreate health/log checks
  -h, --help         Show this help

Notes:
- <new-version> should match what your compose image tag variable expects.
- For immich-server, this updates IMMICH_VERSION in .env.
EOF
}

require_file() {
  local file_path="$1"
  if [ ! -f "$file_path" ]; then
    echo "ERROR: file not found: $file_path"
    exit 1
  fi
}

append_update_log() {
  local status="$1"
  local note="${2:-}"
  local ts
  ts="$(date '+%Y-%m-%d %H:%M:%S %Z')"
  printf '%s | container=%s | key=%s | from=%s | to=%s | status=%s' \
    "$ts" "$CONTAINER_NAME" "$ENV_KEY" "$OLD_VALUE" "$NEW_VERSION" "$status" >> "$LOG_FILE"
  if [ -n "$note" ]; then
    printf ' | note=%s' "$note" >> "$LOG_FILE"
  fi
  printf '\n' >> "$LOG_FILE"
}

has_env_key() {
  local key="$1"
  local file_path="$2"
  grep -q "^${key}=" "$file_path"
}

get_env_value() {
  local key="$1"
  local file_path="$2"
  grep -E "^${key}=" "$file_path" | head -n1 | cut -d= -f2-
}

set_env_key() {
  local key="$1"
  local value="$2"
  local file_path="$3"

  if grep -q "^${key}=" "$file_path"; then
    sed -i "s|^${key}=.*$|${key}=${value}|" "$file_path"
  else
    echo "${key}=${value}" >> "$file_path"
  fi
}

remove_env_key() {
  local key="$1"
  local file_path="$2"
  sed -i "/^${key}=/d" "$file_path"
}

env_key_for_container() {
  local container_name="$1"

  case "$container_name" in
    pihole) echo "PIHOLE_IMAGE_TAG" ;;
    npm) echo "NPM_IMAGE_TAG" ;;
    tailscale) echo "TAILSCALE_IMAGE_TAG" ;;
    portainer) echo "PORTAINER_IMAGE_TAG" ;;
    deunhealth) echo "DEUNHEALTH_IMAGE_TAG" ;;
    gluetun) echo "GLUETUN_IMAGE_TAG" ;;
    qbittorrent) echo "QBITTORRENT_IMAGE_TAG" ;;
    sabnzbd) echo "SABNZBD_IMAGE_TAG" ;;
    prowlarr) echo "PROWLARR_IMAGE_TAG" ;;
    byparr) echo "BYPARR_IMAGE_TAG" ;;
    flaresolverr) echo "BYPARR_IMAGE_TAG" ;;
    sonarr) echo "SONARR_IMAGE_TAG" ;;
    radarr) echo "RADARR_IMAGE_TAG" ;;
    jellyfin) echo "JELLYFIN_IMAGE_TAG" ;;
    seerr) echo "OVERSEERR_IMAGE_TAG" ;;
    bazarr) echo "BAZARR_IMAGE_TAG" ;;
    recyclarr) echo "RECYCLARR_IMAGE_TAG" ;;
    immich-postgres) echo "IMMICH_POSTGRES_IMAGE_TAG" ;;
    immich-redis) echo "IMMICH_REDIS_IMAGE_TAG" ;;
    immich-server) echo "IMMICH_VERSION" ;;
    immich-machine-learning) echo "IMMICH_ML_IMAGE_TAG" ;;
    homeassistant) echo "HOMEASSISTANT_IMAGE_TAG" ;;
    duplicati) echo "DUPLICATI_IMAGE_TAG" ;;
    uptime-kuma) echo "UPTIME_KUMA_IMAGE_TAG" ;;
    diun) echo "DIUN_IMAGE_TAG" ;;
    *) echo "" ;;
  esac
}

if [ $# -lt 2 ]; then
  usage
  exit 1
fi

CONTAINER_NAME="$1"
NEW_VERSION="$2"
shift 2

while [ $# -gt 0 ]; do
  case "$1" in
    --log-file) LOG_FILE="${2:-}"; shift 2 ;;
    --skip-validate) SKIP_VALIDATE=true; shift ;;
    --skip-health) SKIP_HEALTH=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "ERROR: unknown argument '$1'"
      echo ""
      usage
      exit 1
      ;;
  esac
done

require_file "$ENV_FILE"

ENV_KEY="$(env_key_for_container "$CONTAINER_NAME")"
if [ -z "$ENV_KEY" ]; then
  echo "ERROR: unsupported container '$CONTAINER_NAME'"
  echo "Supported containers: pihole npm tailscale portainer deunhealth gluetun qbittorrent sabnzbd prowlarr byparr flaresolverr sonarr radarr jellyfin seerr bazarr recyclarr immich-postgres immich-redis immich-server immich-machine-learning homeassistant duplicati uptime-kuma diun"
  exit 1
fi

echo "=== Update one container ==="
echo "Container : $CONTAINER_NAME"
echo "Env key   : $ENV_KEY"
echo "New value : $NEW_VERSION"
echo "Log file  : $LOG_FILE"
echo ""

if has_env_key "$ENV_KEY" "$ENV_FILE"; then
  HAD_OLD_KEY=true
  OLD_VALUE="$(get_env_value "$ENV_KEY" "$ENV_FILE")"
else
  HAD_OLD_KEY=false
  OLD_VALUE="<unset>"
fi

set_env_key "$ENV_KEY" "$NEW_VERSION" "$ENV_FILE"
echo "Updated $ENV_KEY in $ENV_FILE"
append_update_log "started"

if [ "$SKIP_VALIDATE" = false ]; then
  echo ""
  echo "Running compose validation..."
  if ! bash "$PROJECT_DIR/scripts/compose.validate.sh"; then
    echo "ERROR: compose validation failed."
    if [ "$HAD_OLD_KEY" = true ]; then
      set_env_key "$ENV_KEY" "$OLD_VALUE" "$ENV_FILE"
      echo "Restored $ENV_KEY to previous value."
    else
      remove_env_key "$ENV_KEY" "$ENV_FILE"
      echo "Removed newly added $ENV_KEY after validation failure."
    fi
    append_update_log "rolled_back" "env key reverted after validation failure"
    append_update_log "failed" "compose.validate.sh failed; reverted env key"
    exit 1
  fi
fi

echo ""
echo "Recreating container safely..."
bash "$PROJECT_DIR/scripts/ops/safe-recreate-container.sh" "$CONTAINER_NAME"

if [ "$SKIP_HEALTH" = false ]; then
  echo ""
  echo "Container health summary:"
  bash "$PROJECT_DIR/scripts/ops/container-health.sh" "$CONTAINER_NAME" || true

  echo ""
  echo "Recent logs:"
  docker logs --tail 80 "$CONTAINER_NAME" 2>/dev/null || true
fi

append_update_log "success"

echo ""
echo "Done. If behavior is good, optionally run:"
echo "  bash scripts/ops/print-image-lock-env.sh"
