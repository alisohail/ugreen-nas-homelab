#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

APPLY=false
HOSTNAME_OVERRIDE=""

usage() {
  cat <<'EOF'
Build or apply the recommended Tailscale subnet-router command for this stack.

Usage:
  bash scripts/ops/tailscale-setup.sh [--apply] [--hostname NAME] [--env-file PATH]

Options:
  --apply            Run tailscale up inside the tailscale container
  --hostname NAME    Set a specific Tailscale hostname (default: host shortname)
  --env-file PATH    Use a specific .env file (default: PROJECT_DIR/.env)
  -h, --help         Show this help

What this script does:
- Reads LAN_SUBNET and MACVLAN_SUBNET from .env
- Builds --advertise-routes automatically (deduplicated)
- Uses flags matching this project defaults:
    --accept-dns=false --accept-routes=false
- Prints next steps for Tailscale admin route approval and Split DNS setup
EOF
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
}

get_env_value() {
  local key="$1"
  awk -v k="$key" '
    $0 ~ "^" k "=" {
      print substr($0, index($0, "=") + 1)
      exit
    }
  ' "$ENV_FILE"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --apply)
      APPLY=true
      shift
      ;;
    --hostname)
      if [ $# -lt 2 ]; then
        echo "ERROR: --hostname requires a value"
        exit 1
      fi
      HOSTNAME_OVERRIDE="$2"
      shift 2
      ;;
    --env-file)
      if [ $# -lt 2 ]; then
        echo "ERROR: --env-file requires a path"
        exit 1
      fi
      ENV_FILE="$2"
      shift 2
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

require_command docker
require_command awk
require_command grep
require_command hostname

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: env file not found at $ENV_FILE"
  exit 1
fi

if ! docker ps --format '{{.Names}}' | grep -Fxq tailscale; then
  echo "ERROR: tailscale container is not running"
  echo "       Start core stack first, then re-run this script."
  exit 1
fi

lan_subnet="$(get_env_value LAN_SUBNET)"
macvlan_subnet="$(get_env_value MACVLAN_SUBNET)"
pihole_ip="$(get_env_value PIHOLE_MACVLAN_IP)"

if [ -z "$lan_subnet" ] || [ -z "$macvlan_subnet" ]; then
  echo "ERROR: LAN_SUBNET and/or MACVLAN_SUBNET are missing in $ENV_FILE"
  exit 1
fi

if [ -z "$pihole_ip" ]; then
  echo "WARN: PIHOLE_MACVLAN_IP is empty in $ENV_FILE"
fi

if [ -n "$HOSTNAME_OVERRIDE" ]; then
  ts_hostname="$HOSTNAME_OVERRIDE"
else
  ts_hostname="$(hostname -s 2>/dev/null || true)"
  [ -z "$ts_hostname" ] && ts_hostname="mynas"
fi

if [ "$lan_subnet" = "$macvlan_subnet" ]; then
  advertise_routes="$lan_subnet"
else
  advertise_routes="$lan_subnet,$macvlan_subnet"
fi

TS_UP_CMD=(
  docker exec tailscale tailscale up
  "--accept-dns=false"
  "--accept-routes=false"
  "--advertise-routes=$advertise_routes"
  "--hostname=$ts_hostname"
)

echo "=== Tailscale Route Setup ==="
echo "Env file            : $ENV_FILE"
echo "LAN_SUBNET          : $lan_subnet"
echo "MACVLAN_SUBNET      : $macvlan_subnet"
echo "PIHOLE_MACVLAN_IP   : ${pihole_ip:-unset}"
echo "Advertised routes   : $advertise_routes"
echo "Hostname            : $ts_hostname"
echo ""
echo "Generated command:"
printf '  %q ' "${TS_UP_CMD[@]}"
echo ""

if [ "$APPLY" = true ]; then
  echo ""
  echo "Applying tailscale up..."
  "${TS_UP_CMD[@]}"
  echo ""
  echo "Current status:"
  docker exec tailscale tailscale status
else
  echo ""
  echo "Dry run only. Re-run with --apply to execute the command."
fi

echo ""
echo "Next steps in Tailscale admin:"
echo "1) Approve advertised route(s) for this NAS node."
if [ -n "$pihole_ip" ]; then
  echo "2) DNS: keep your normal/global DNS unchanged at first."
  echo "3) DNS: add Split DNS for your domain suffix (for example domain.com) and point only that suffix to $pihole_ip."
else
  echo "2) DNS: keep your normal/global DNS unchanged at first."
  echo "3) DNS: add Split DNS for your domain suffix (for example domain.com) and point only that suffix to your Pi-hole IP."
fi
