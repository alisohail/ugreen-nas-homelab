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

validate_ipv4() {
  local ip="$1"
  local a b c d
  IFS=. read -r a b c d <<< "$ip"
  if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
     [ -z "$a" ] || [ -z "$b" ] || [ -z "$c" ] || [ -z "$d" ]; then
    echo "ERROR: invalid IPv4 address '$ip' in $ENV_FILE"
    exit 1
  fi
  # Normalize to base-10 to avoid bash treating octets like 08/09 as invalid octal
  local na nb nc nd
  na=$((10#$a)); nb=$((10#$b)); nc=$((10#$c)); nd=$((10#$d))
  if [ "$na" -gt 255 ] || [ "$nb" -gt 255 ] || [ "$nc" -gt 255 ] || [ "$nd" -gt 255 ]; then
    echo "ERROR: invalid IPv4 address '$ip' in $ENV_FILE"
    exit 1
  fi
}

ip_to_int() {
  local ip="$1"
  local a b c d
  IFS=. read -r a b c d <<< "$ip"
  echo $(( (10#$a << 24) + (10#$b << 16) + (10#$c << 8) + 10#$d ))
}

cidr_bounds() {
  local cidr="$1"
  local ip prefix mask network broadcast host_int
  IFS=/ read -r ip prefix <<< "$cidr"
  if [ -z "$ip" ] || [ -z "$prefix" ]; then
    echo "ERROR: invalid CIDR '$cidr' in $ENV_FILE (missing IP or prefix)"
    exit 1
  fi
  if [[ ! "$prefix" =~ ^[0-9]+$ ]]; then
    echo "ERROR: invalid CIDR '$cidr' in $ENV_FILE (prefix must be numeric)"
    exit 1
  fi
  if [ "$prefix" -lt 0 ] || [ "$prefix" -gt 32 ]; then
    echo "ERROR: invalid CIDR '$cidr' in $ENV_FILE (prefix must be between 0 and 32)"
    exit 1
  fi
  validate_ipv4 "$ip"

  host_int=$(ip_to_int "$ip")
  if [ "$prefix" -eq 0 ]; then
    mask=0
  else
    mask=$(( (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF ))
  fi
  network=$(( host_int & mask ))
  broadcast=$(( network | (0xFFFFFFFF ^ mask) ))
  echo "$network $broadcast"
}

assert_no_overlap() {
  local left_name="$1"
  local left_cidr="$2"
  local right_name="$3"
  local right_cidr="$4"
  local left_start left_end right_start right_end

  read -r left_start left_end <<< "$(cidr_bounds "$left_cidr")"
  read -r right_start right_end <<< "$(cidr_bounds "$right_cidr")"

  if [ "$left_start" -le "$right_end" ] && [ "$right_start" -le "$left_end" ]; then
    echo "ERROR: subnet overlap detected: $left_name ($left_cidr) overlaps $right_name ($right_cidr)"
    exit 1
  fi
}

run_preflight_checks() {
  require_command docker
  require_command chmod

  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a

  for var in PROXY_SUBNET INTERNAL_SUBNET VPN_SUBNET LAN_SUBNET MACVLAN_SUBNET; do
    if [ -z "${!var}" ]; then
      echo "ERROR: required variable $var is not set in $ENV_FILE"
      exit 1
    fi
  done

  if [ "$LAN_SUBNET" != "$MACVLAN_SUBNET" ]; then
    echo "ERROR: LAN_SUBNET ($LAN_SUBNET) must match MACVLAN_SUBNET ($MACVLAN_SUBNET)"
    exit 1
  fi

  assert_no_overlap "PROXY_SUBNET" "$PROXY_SUBNET" "INTERNAL_SUBNET" "$INTERNAL_SUBNET"
  assert_no_overlap "PROXY_SUBNET" "$PROXY_SUBNET" "VPN_SUBNET" "$VPN_SUBNET"
  assert_no_overlap "INTERNAL_SUBNET" "$INTERNAL_SUBNET" "VPN_SUBNET" "$VPN_SUBNET"
  assert_no_overlap "PROXY_SUBNET" "$PROXY_SUBNET" "LAN_SUBNET" "$LAN_SUBNET"
  assert_no_overlap "INTERNAL_SUBNET" "$INTERNAL_SUBNET" "LAN_SUBNET" "$LAN_SUBNET"
  assert_no_overlap "VPN_SUBNET" "$VPN_SUBNET" "LAN_SUBNET" "$LAN_SUBNET"
}

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found at $ENV_FILE"
  exit 1
fi

if [ ! -f "$SECRETS_FILE" ]; then
  echo "ERROR: .secrets.env not found at $SECRETS_FILE"
  echo "       Copy .secrets.env.example to .secrets.env and fill in your credentials."
  exit 1
fi

chmod 600 "$SECRETS_FILE"

if [ ! -d "$COMPOSE_DIR" ]; then
  echo "ERROR: compose/ directory not found at $COMPOSE_DIR"
  exit 1
fi

run_preflight_checks

ALL_FILES=(
  -f "$COMPOSE_DIR/base.yml"
  -f "$COMPOSE_DIR/core.yml"
  -f "$COMPOSE_DIR/media.yml"
  -f "$COMPOSE_DIR/photo.yml"
  -f "$COMPOSE_DIR/utility.yml"
)

BASE_CMD=(docker compose --project-name "${COMPOSE_PROJECT_NAME:-homelab}" --env-file "$ENV_FILE" --env-file "$SECRETS_FILE")

if [ $# -gt 0 ]; then
  CONTAINERS=("$@")
  echo "=== Restarting containers: ${CONTAINERS[*]} ==="
  "${BASE_CMD[@]}" "${ALL_FILES[@]}" restart "${CONTAINERS[@]}"
  echo ""
  echo "=== Status ==="
  for c in "${CONTAINERS[@]}"; do
    CONTAINER_ID="$("${BASE_CMD[@]}" "${ALL_FILES[@]}" ps -q "$c" 2>/dev/null || true)"
    if [ -n "$CONTAINER_ID" ]; then
      docker inspect --format '{{.Name}}  status={{.State.Status}}  health={{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$CONTAINER_ID" 2>/dev/null || echo "$c: not found"
    else
      echo "$c: not found"
    fi
  done
  exit 0
fi

echo "================================="
echo "   Docker Stack Restart"
echo "================================="
echo ""
echo "  1) ARR Stack    (core + media)"
echo "  2) Photos       (core + photo)"
echo "  3) Utility      (core + utility)"
echo "  4) All          (core + media + photo + utility)"
echo ""
echo "  Or pass container names directly:"
echo "    bash $0 pihole npm"
echo ""
read -rp "Enter choice [1-4]: " CHOICE

case "$CHOICE" in
  1) STACKS=(media) ;;
  2) STACKS=(photo) ;;
  3) STACKS=(utility) ;;
  4) STACKS=(media photo utility) ;;
  *)
    echo "ERROR: Invalid choice '$CHOICE'. Please enter 1, 2, 3, or 4."
    exit 1
    ;;
esac

FILES=(-f "$COMPOSE_DIR/base.yml" -f "$COMPOSE_DIR/core.yml")
for s in "${STACKS[@]}"; do
  case "$s" in
    media)   FILES+=(-f "$COMPOSE_DIR/media.yml") ;;
    photo)   FILES+=(-f "$COMPOSE_DIR/photo.yml") ;;
    utility) FILES+=(-f "$COMPOSE_DIR/utility.yml") ;;
  esac
done

echo ""
echo "=== Restarting: core ${STACKS[*]} ==="
echo "  Stopping..."
"${BASE_CMD[@]}" "${FILES[@]}" stop

echo "  Starting..."
"${BASE_CMD[@]}" "${FILES[@]}" up -d --remove-orphans

echo ""
echo "=== Running containers ==="
"${BASE_CMD[@]}" "${FILES[@]}" ps