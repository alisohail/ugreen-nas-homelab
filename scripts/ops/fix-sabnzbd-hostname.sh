#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

DEFAULT_CONFIG_FILE="/volume2/docker/config/media/sabnzbd/sabnzbd.ini"
CONFIG_FILE="$DEFAULT_CONFIG_FILE"
RESTART=false
STOP_FIRST=true
HOST_WHITELIST=""
LOCAL_RANGES=""

join_csv_unique() {
  awk -v RS=',' '
    {
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", $0)
      if ($0 != "" && !seen[$0]++) {
        out = out (out ? "," : "") $0
      }
    }
    END { print out }
  '
}

usage() {
  cat <<'EOF'
Fix SABnzbd "Hostname verification failed" by setting both host whitelist and local subnet ranges.

Usage:
  bash scripts/ops/fix-sabnzbd-hostname.sh [options]

Options:
  --config-file PATH      Path to sabnzbd.ini on host
                          default: /volume2/docker/config/media/sabnzbd/sabnzbd.ini
  --host-whitelist VALUE  Comma-separated hostnames for host_whitelist
                          default from .env: SABNZBD_HOST_WHITELIST or SUBDOMAIN_SABNZBD.DOMAIN_NAME
  --local-ranges VALUE    Comma-separated subnets/CIDRs for local_ranges
                          default from .env: LAN_SUBNET + PROXY_SUBNET
  --no-stop               Skip stopping sabnzbd (not recommended)
  --restart               Start sabnzbd after patching
  -h, --help              Show help

What it does:
  - Stops sabnzbd (unless --no-stop)
  - Backs up sabnzbd.ini with timestamp
  - Updates [misc] host_whitelist and local_ranges
  - Optionally restarts sabnzbd
EOF
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
}

trim_spaces() {
  local value="$1"
  value="${value#${value%%[![:space:]]*}}"
  value="${value%${value##*[![:space:]]}}"
  printf '%s' "$value"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --config-file)
      CONFIG_FILE="${2:-}"
      shift 2
      ;;
    --host-whitelist)
      HOST_WHITELIST="${2:-}"
      shift 2
      ;;
    --local-ranges)
      LOCAL_RANGES="${2:-}"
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

if [ -f "$ENV_FILE" ]; then
  # shellcheck source=/dev/null
  set -a
  source "$ENV_FILE"
  set +a
fi

if [ -z "$HOST_WHITELIST" ]; then
  HOST_WHITELIST="${SABNZBD_HOST_WHITELIST:-${SUBDOMAIN_SABNZBD:-sabnzbd}.${DOMAIN_NAME:-domain.com}}"
fi

if [ -z "$LOCAL_RANGES" ]; then
  default_ranges=""
  if [ -n "${LAN_SUBNET:-}" ]; then
    default_ranges="$LAN_SUBNET"
  fi
  if [ -n "${PROXY_SUBNET:-}" ]; then
    default_ranges="${default_ranges:+$default_ranges,}${PROXY_SUBNET}"
  fi
  LOCAL_RANGES="$default_ranges"
fi

HOST_WHITELIST="$(trim_spaces "$HOST_WHITELIST")"
LOCAL_RANGES="$(trim_spaces "$LOCAL_RANGES")"
LOCAL_RANGES="$(printf '%s' "$LOCAL_RANGES" | join_csv_unique)"

if [ -z "$HOST_WHITELIST" ]; then
  echo "ERROR: host whitelist is empty. Set --host-whitelist or SABNZBD_HOST_WHITELIST in .env"
  exit 1
fi

if [ -z "$LOCAL_RANGES" ]; then
  echo "ERROR: local ranges is empty. Set --local-ranges or LAN_SUBNET/PROXY_SUBNET in .env"
  exit 1
fi

require_command awk
require_command cp
require_command date
require_command docker
require_command mktemp

if [ "$STOP_FIRST" = true ]; then
  container_state="$(docker inspect --format '{{.State.Status}}' sabnzbd 2>/dev/null || true)"
  if [ "$container_state" = "running" ]; then
    echo "Stopping sabnzbd container..."
    docker stop sabnzbd
    echo "Container stopped."
  elif [ -z "$container_state" ]; then
    echo "WARNING: container 'sabnzbd' not found; continuing with file edit only"
  else
    echo "Container 'sabnzbd' is already stopped (state: $container_state)."
  fi
else
  echo "WARNING: --no-stop set; running container may overwrite config on shutdown."
fi

if [ ! -f "$CONFIG_FILE" ]; then
  echo "ERROR: sabnzbd.ini not found at: $CONFIG_FILE"
  echo "Tip: pass --config-file with the correct host path if your config root differs."
  exit 1
fi

backup_path="${CONFIG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
cp "$CONFIG_FILE" "$backup_path"
echo "Backup created: $backup_path"

tmp_file="$(mktemp)"

awk -v host_whitelist="$HOST_WHITELIST" -v local_ranges="$LOCAL_RANGES" '
BEGIN { in_misc = 0; has_misc = 0; set_host = 0; set_ranges = 0 }

/^\[misc\]/ {
  in_misc = 1
  has_misc = 1
  print
  next
}

/^\[/ && !/^\[misc\]/ {
  if (in_misc) {
    if (!set_host) {
      print "host_whitelist = " host_whitelist
      set_host = 1
    }
    if (!set_ranges) {
      print "local_ranges = " local_ranges
      set_ranges = 1
    }
  }
  in_misc = 0
  print
  next
}

in_misc && /^host_whitelist[[:space:]]*=/ {
  print "host_whitelist = " host_whitelist
  set_host = 1
  next
}

in_misc && /^local_ranges[[:space:]]*=/ {
  print "local_ranges = " local_ranges
  set_ranges = 1
  next
}

{ print }

END {
  if (!has_misc) {
    print ""
    print "[misc]"
    print "host_whitelist = " host_whitelist
    print "local_ranges = " local_ranges
  } else if (in_misc) {
    if (!set_host) {
      print "host_whitelist = " host_whitelist
    }
    if (!set_ranges) {
      print "local_ranges = " local_ranges
    }
  }
}
' "$CONFIG_FILE" > "$tmp_file"

if ! grep -q '^host_whitelist[[:space:]]*=' "$tmp_file"; then
  echo "ERROR: failed to set host_whitelist"
  rm -f "$tmp_file"
  exit 1
fi

if ! grep -q '^local_ranges[[:space:]]*=' "$tmp_file"; then
  echo "ERROR: failed to set local_ranges"
  rm -f "$tmp_file"
  exit 1
fi

cp "$tmp_file" "$CONFIG_FILE"
rm -f "$tmp_file"

echo "Applied: host_whitelist = $HOST_WHITELIST"
echo "Applied: local_ranges = $LOCAL_RANGES"

if [ "$RESTART" = true ]; then
  echo "Starting sabnzbd container..."
  docker start sabnzbd
  echo "Container started."
else
  echo "Done. Start sabnzbd when ready with: docker start sabnzbd"
fi
