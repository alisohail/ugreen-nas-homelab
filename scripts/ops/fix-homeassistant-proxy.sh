#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
CONFIG_FILE=""
PROXY_LIST="172.20.0.11"
RESTART=false

usage() {
  cat <<'EOF'
Configure Home Assistant trusted proxy settings for NPM reverse proxy usage.

Usage:
  bash scripts/ops/fix-homeassistant-proxy.sh [options]

Options:
  --config-file PATH   Home Assistant configuration.yaml path
                       default: /volume2/docker/config/homeassistant/configuration.yaml
  --proxies LIST       Comma-separated proxy IPs/subnets
                       default: 172.20.0.11
                       example: --proxies "172.20.0.11,172.20.0.0/24"
  --restart            Restart homeassistant container after writing config
  -h, --help           Show this help

What it does:
- Ensures the top-level http: block contains:
  - use_x_forwarded_for: true
  - trusted_proxies: [your values]
- Preserves other existing http settings when possible
- Creates a timestamped backup before editing
EOF
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
}

trim() {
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
    --proxies)
      PROXY_LIST="${2:-}"
      shift 2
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
require_command mktemp

if [ -z "$CONFIG_FILE" ]; then
  if [ -f "$ENV_FILE" ]; then
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
  fi
  CONFIG_FILE="${SSD_VOLUME_ROOT:-/volume2}${CONFIG_ROOT:-/docker/config}/homeassistant/configuration.yaml"
fi

if [ -z "$CONFIG_FILE" ]; then
  echo "ERROR: empty config file path"
  exit 1
fi

if [ ! -f "$CONFIG_FILE" ]; then
  echo "ERROR: configuration file not found: $CONFIG_FILE"
  exit 1
fi

IFS=',' read -r -a RAW_PROXIES <<< "$PROXY_LIST"
PROXIES=()
for raw in "${RAW_PROXIES[@]}"; do
  cleaned="$(trim "$raw")"
  [ -n "$cleaned" ] && PROXIES+=("$cleaned")
done

if [ "${#PROXIES[@]}" -eq 0 ]; then
  echo "ERROR: no valid proxies provided"
  exit 1
fi

PROXY_VALUES=""
for proxy in "${PROXIES[@]}"; do
  if [ -z "$PROXY_VALUES" ]; then
    PROXY_VALUES="$proxy"
  else
    PROXY_VALUES="$PROXY_VALUES,$proxy"
  fi
done

backup_path="${CONFIG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
cp "$CONFIG_FILE" "$backup_path"

tmp_file="$(mktemp)"

awk -v proxy_values="$PROXY_VALUES" '
BEGIN {
  in_http = 0
  saw_http = 0
  inserted = 0
  skipping_trusted = 0
  n = split(proxy_values, proxies, ",")
}

function print_trusted_block(  i) {
  print "  use_x_forwarded_for: true"
  print "  trusted_proxies:"
  for (i = 1; i <= n; i++) {
    if (proxies[i] != "") {
      print "    - " proxies[i]
    }
  }
}

function is_top_level_key(line) {
  return (line ~ /^[^[:space:]#][^:]*:[[:space:]]*($|#.*$)/)
}

{
  if (!in_http) {
    if ($0 ~ /^http:[[:space:]]*$/) {
      saw_http = 1
      in_http = 1
      inserted = 0
      skipping_trusted = 0
      print "http:"
      next
    }

    if ($0 ~ /^http:[[:space:]]*!include[[:space:]]+/) {
      saw_http = 1
      in_http = 1
      inserted = 0
      skipping_trusted = 0
      print "http:"
      next
    }

    print $0
    next
  }

  if (is_top_level_key($0) && $0 !~ /^http:[[:space:]]*$/) {
    if (!inserted) {
      print_trusted_block()
      inserted = 1
    }
    in_http = 0
    skipping_trusted = 0
    print $0
    next
  }

  if ($0 ~ /^  use_x_forwarded_for:[[:space:]]*/) {
    next
  }

  if ($0 ~ /^  trusted_proxies:[[:space:]]*$/) {
    skipping_trusted = 1
    next
  }

  if (skipping_trusted == 1) {
    if ($0 ~ /^    -[[:space:]]+/ || $0 ~ /^    / || $0 ~ /^  #[^\n]*$/ || $0 ~ /^[[:space:]]*$/) {
      next
    }
    skipping_trusted = 0
  }

  print $0
}

END {
  if (in_http && !inserted) {
    print_trusted_block()
    inserted = 1
    in_http = 0
  }

  if (!saw_http) {
    print ""
    print "http:"
    print_trusted_block()
  }
}
' "$CONFIG_FILE" > "$tmp_file"

mv "$tmp_file" "$CONFIG_FILE"

echo "Updated Home Assistant proxy settings in: $CONFIG_FILE"
echo "Backup created at: $backup_path"
echo "Trusted proxies set to: $PROXY_VALUES"

if [ "$RESTART" = true ]; then
  if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' | grep -Fxq homeassistant; then
    echo "Restarting homeassistant container..."
    docker restart homeassistant >/dev/null
    echo "homeassistant restarted."
  else
    echo "WARN: homeassistant container not found running; skipped restart."
  fi
fi