#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

QUIET=false
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --quiet)
      QUIET=true
      shift
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    -h|--help)
      cat <<'EOF'
Normalize ownership and permissions for host bind-mount directories.

Usage:
  bash scripts/ops/fix-config-permissions.sh [--quiet] [--dry-run]

Options:
  --quiet    Suppress progress output
  --dry-run  Print planned changes without modifying files
EOF
      exit 0
      ;;
    *)
      echo "ERROR: unknown option '$1'"
      exit 1
      ;;
  esac
done

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found at $ENV_FILE"
  exit 1
fi

# shellcheck source=/dev/null
set -a
source "$ENV_FILE"
set +a

PUID="${PUID:-1000}"
PGID="${PGID:-1000}"
IMMICH_POSTGRES_UID="${IMMICH_POSTGRES_UID:-999}"
IMMICH_POSTGRES_GID="${IMMICH_POSTGRES_GID:-999}"

CONFIG_BASE="${SSD_VOLUME_ROOT}${CONFIG_ROOT}"
MEDIA_BASE="${HHD_VOLUME_ROOT}${MEDIA_ROOT}"
BACKUP_BASE="${HHD_VOLUME_ROOT}${BACKUP_ROOT}"
PHOTOS_BASE="${HHD_VOLUME_ROOT}${PHOTOS_ROOT}"

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
}

log() {
  if [ "$QUIET" = false ]; then
    echo "$1"
  fi
}

validate_path() {
  local label="$1"
  local path="$2"
  if [ -z "$path" ] || [ "$path" = "/" ]; then
    echo "ERROR: unsafe path resolved for $label: '$path'"
    exit 1
  fi
}

run_cmd() {
  if [ "$DRY_RUN" = true ]; then
    echo "[dry-run] $*"
  else
    "$@"
  fi
}

ensure_dir_with_owner() {
  local path="$1"
  local uid="$2"
  local gid="$3"

  validate_path "bind path" "$path"

  if [ ! -d "$path" ]; then
    run_cmd mkdir -p "$path"
  fi

  run_cmd chown -R "${uid}:${gid}" "$path" || true

  if command -v find >/dev/null 2>&1; then
    run_cmd find "$path" -type d -exec chmod 755 {} +
    # Exclude sensitive files from chmod 644 to preserve secure permissions (e.g., 600)
    # Add more exclusions here if new sensitive files are added in the future
    run_cmd find "$path" -type f ! -name 'wg0.conf' ! -name '*.key' ! -name '*.pem' ! -name 'tailscaled.state' ! -name 'qBittorrent.conf' ! -name 'config.xml' ! -name 'recyclarr.yml' ! -name 'sabnzbd.ini' ! -name 'configuration.yaml' ! -name 'system.xml' -exec chmod 644 {} +
  fi
}

require_command chown
require_command chmod
require_command mkdir

log "=== Normalizing config/media permissions ==="

# Core config paths
ensure_dir_with_owner "${CONFIG_BASE}/pihole/etc-pihole" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/pihole/etc-dnsmasq.d" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/npm/data" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/npm/letsencrypt" 0 0
ensure_dir_with_owner "${CONFIG_BASE}/tailscale/state" 0 0
ensure_dir_with_owner "${CONFIG_BASE}/tailscale/run" 0 0
ensure_dir_with_owner "${CONFIG_BASE}/portainer" "$PUID" "$PGID"

# Media stack config paths
ensure_dir_with_owner "${CONFIG_BASE}/media/gluetun" 0 0
ensure_dir_with_owner "${CONFIG_BASE}/media/qbittorrent" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/sabnzbd" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/prowlarr" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/sonarr" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/radarr" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/jellyfin/config" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/jellyfin/cache" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/seerr" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/bazarr" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/recyclarr" "$PUID" "$PGID"

# Photo stack config paths
ensure_dir_with_owner "${CONFIG_BASE}/media/immich/upload" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/immich/cache" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/immich/redis" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/media/immich/postgres" "$IMMICH_POSTGRES_UID" "$IMMICH_POSTGRES_GID"

# Utility stack config paths
ensure_dir_with_owner "${CONFIG_BASE}/homeassistant" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/duplicati" "$PUID" "$PGID"
ensure_dir_with_owner "${CONFIG_BASE}/uptime-kuma" "$PUID" "$PGID"

# Data directories used by app bind mounts
ensure_dir_with_owner "$MEDIA_BASE" "$PUID" "$PGID"
ensure_dir_with_owner "$BACKUP_BASE" "$PUID" "$PGID"
ensure_dir_with_owner "$PHOTOS_BASE" "$PUID" "$PGID"

log "Permission normalization complete."
