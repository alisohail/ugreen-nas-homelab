#!/bin/bash

set -euo pipefail

# Default config path matches the volume mount in compose/media.yml:
#   ${SSD_VOLUME_ROOT}${CONFIG_ROOT}/media/qbittorrent:/config
# The linuxserver image stores qBittorrent.conf at /config/qBittorrent/qBittorrent.conf
DEFAULT_CONFIG_FILE="/volume2/docker/config/media/qbittorrent/qBittorrent/qBittorrent.conf"
CONFIG_FILE="$DEFAULT_CONFIG_FILE"
RESTART=false
STOP_FIRST=true

usage() {
  cat <<'EOF'
Fix qBittorrent WebUI "Unauthorized" error by disabling host header validation.

The container MUST be stopped before editing qBittorrent.conf — if it is
running, the conf is overwritten on shutdown and any edits are lost.
This script stops the container, applies the fix, then optionally restarts it.

Usage:
  bash scripts/ops/fix-qbittorrent-webui.sh [options]

Options:
  --config-file PATH   Path to qBittorrent.conf on the host
                       default: /volume2/docker/config/media/qbittorrent/qBittorrent/qBittorrent.conf
  --no-stop            Skip the automatic container stop (use only if it is
                       already stopped — skipping this while running means your
                       changes will be overwritten when the container shuts down)
  --restart            Start the qbittorrent container after applying the fix
  -h, --help           Show this help

What it does:
  - Stops the qbittorrent container (unless --no-stop is set)
  - Adds/updates WebUI\HostHeaderValidation=false in qBittorrent.conf
  - Creates a timestamped .bak backup before making any changes
  - Optionally restarts the container with --restart
EOF
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --config-file)
      CONFIG_FILE="${2:-}"
      shift 2
      ;;
    --no-stop)
      STOP_FIRST=false
      shift
      ;;
    --restart)
      RESTART=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument '$1'"
      usage
      exit 1
      ;;
  esac
done

require_command awk
require_command cp
require_command date
require_command docker
require_command mktemp

if [ -z "$CONFIG_FILE" ]; then
  echo "ERROR: empty config file path"
  exit 1
fi

# ---------------------------------------------------------------------------
# Stop the container before touching the conf file.
# qBittorrent writes its full config to disk on shutdown, so any edits made
# while it is running will be silently overwritten.
# ---------------------------------------------------------------------------
if [ "$STOP_FIRST" = true ]; then
  container_state="$(docker inspect --format '{{.State.Status}}' qbittorrent 2>/dev/null || true)"
  if [ "$container_state" = "running" ]; then
    echo "Stopping qbittorrent container..."
    docker stop qbittorrent
    echo "Container stopped."
  elif [ -z "$container_state" ]; then
    echo "WARNING: container 'qbittorrent' not found — proceeding with file edit only"
  else
    echo "Container 'qbittorrent' is already stopped (state: $container_state)."
  fi
else
  echo "WARNING: --no-stop set. Make sure the qbittorrent container is already stopped,"
  echo "         otherwise your changes will be overwritten when the container shuts down."
fi

# ---------------------------------------------------------------------------
# Validate the config file exists.
# ---------------------------------------------------------------------------
if [ ! -f "$CONFIG_FILE" ]; then
  echo "ERROR: qBittorrent.conf not found at: $CONFIG_FILE"
  echo ""
  echo "Tip: If your SSD or CONFIG_ROOT paths differ from the defaults, pass the"
  echo "     correct path with --config-file. For example:"
  echo "       bash scripts/ops/fix-qbittorrent-webui.sh \\"
  echo "         --config-file /your/path/qBittorrent/qBittorrent.conf"
  exit 1
fi

# ---------------------------------------------------------------------------
# Backup, then patch the conf file.
# ---------------------------------------------------------------------------
backup_path="${CONFIG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
cp "$CONFIG_FILE" "$backup_path"
echo "Backup created: $backup_path"

tmp_file="$(mktemp)"

# The conf is an INI file.  The setting must live under [Preferences].
# This awk script:
#   - Tracks when we are inside the [Preferences] section
#   - Updates the key in-place if it already exists
#   - Appends it at the end of the [Preferences] block if it is missing
awk '
BEGIN { in_prefs = 0; found_key = 0 }

/^\[Preferences\]/ {
  in_prefs = 1
  print
  next
}

/^\[/ && !/^\[Preferences\]/ {
  if (in_prefs && !found_key) {
    print "WebUI\\HostHeaderValidation=false"
    found_key = 1
  }
  in_prefs = 0
  print
  next
}

in_prefs && /^WebUI\\HostHeaderValidation=/ {
  print "WebUI\\HostHeaderValidation=false"
  found_key = 1
  next
}

{ print }

END {
  if (in_prefs && !found_key) {
    print "WebUI\\HostHeaderValidation=false"
  }
}
' "$CONFIG_FILE" > "$tmp_file"

# Verify the key is present in the patched output before overwriting.
if ! grep -q '^WebUI\\HostHeaderValidation=false' "$tmp_file"; then
  echo "ERROR: patch did not produce expected output — original file was not modified"
  echo "       Inspect the backup at: $backup_path"
  rm -f "$tmp_file"
  exit 1
fi

cp "$tmp_file" "$CONFIG_FILE"
rm -f "$tmp_file"
echo "Applied: WebUI\HostHeaderValidation=false"

# ---------------------------------------------------------------------------
# Optionally restart the container.
# ---------------------------------------------------------------------------
if [ "$RESTART" = true ]; then
  echo "Starting qbittorrent container..."
  docker start qbittorrent
  echo "Container started."
else
  echo ""
  echo "Done. Start the container when ready:"
  echo "  docker start qbittorrent"
  echo "  -- or --"
  echo "  bash scripts/docker-compose-up.sh"
fi
