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

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

echo "=== Normalizing bind-mount permissions ==="
bash "$SCRIPT_DIR/ops/fix-config-permissions.sh" --quiet

ALL_FILES=(
  -f "$COMPOSE_DIR/base.yml"
  -f "$COMPOSE_DIR/core.yml"
  -f "$COMPOSE_DIR/media.yml"
  -f "$COMPOSE_DIR/photo.yml"
  -f "$COMPOSE_DIR/utility.yml"
)

BASE_CMD=(docker compose --project-name "${COMPOSE_PROJECT_NAME:-homelab}" --env-file "$ENV_FILE" --env-file "$SECRETS_FILE")

wait_for_service_ready() {
  local service_name="$1"
  local timeout_seconds="$2"
  local elapsed=0
  local sleep_step=3
  local status health

  echo "=== Waiting for ${service_name} readiness (timeout: ${timeout_seconds}s) ==="

  while [ "$elapsed" -lt "$timeout_seconds" ]; do
    status="$(docker inspect --format '{{.State.Status}}' "$service_name" 2>/dev/null || true)"
    health="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$service_name" 2>/dev/null || true)"

    if [ "$status" = "running" ] && { [ "$health" = "healthy" ] || [ "$health" = "none" ]; }; then
      echo "${service_name} ready: status=$status health=$health"
      return 0
    fi

    if [ "$status" = "exited" ] || [ "$status" = "dead" ]; then
      echo "ERROR: ${service_name} failed early (status=$status health=${health:-unknown})"
      docker logs --tail 100 "$service_name" 2>/dev/null || true
      return 1
    fi

    echo "Waiting... ${service_name} status=${status:-missing} health=${health:-unknown} (${elapsed}s/${timeout_seconds}s)"
    sleep "$sleep_step"
    elapsed=$((elapsed + sleep_step))
  done

  echo "ERROR: timed out waiting for ${service_name} readiness after ${timeout_seconds}s"
  docker logs --tail 100 "$service_name" 2>/dev/null || true
  return 1
}

compose_up_with_retries() {
  local max_attempts="${COMPOSE_UP_RETRIES:-3}"
  local attempt=1

  while [ "$attempt" -le "$max_attempts" ]; do
    if "${BASE_CMD[@]}" "$@"; then
      return 0
    fi

    if [ "$attempt" -ge "$max_attempts" ]; then
      break
    fi

    echo "Compose up attempt ${attempt}/${max_attempts} failed. Retrying in 5 seconds..."
    sleep 5
    attempt=$((attempt + 1))
  done

  echo "ERROR: compose up failed after ${max_attempts} attempts"
  return 1
}

validate_image_references() {
  local -a compose_files=("$@")
  local images image inspect_err

  images="$(${BASE_CMD[@]} "${compose_files[@]}" config --images)"

  while IFS= read -r image; do
    [ -z "$image" ] && continue

    if ! inspect_err="$(docker image inspect "$image" 2>&1 >/dev/null)"; then
      if echo "$inspect_err" | grep -qi "invalid reference format"; then
        echo "ERROR: invalid image reference in compose configuration: $image"
        echo "       Fix the related image tag in .env before restarting."
        return 1
      fi
    fi
  done <<< "$images"

  return 0
}

is_full_stack_restart() {
  [ ${#STACKS[@]} -eq 3 ] || return 1

  local has_media=false
  local has_photo=false
  local has_utility=false
  local stack

  for stack in "${STACKS[@]}"; do
    case "$stack" in
      media) has_media=true ;;
      photo) has_photo=true ;;
      utility) has_utility=true ;;
    esac
  done

  [ "$has_media" = true ] && [ "$has_photo" = true ] && [ "$has_utility" = true ]
}

container_is_running() {
  local service_name="$1"
  local container_id

  container_id="$("${BASE_CMD[@]}" "${ALL_FILES[@]}" ps -q "$service_name" 2>/dev/null || true)"
  if [ -z "$container_id" ]; then
    return 1
  fi

  [ "$(docker inspect --format '{{.State.Running}}' "$container_id" 2>/dev/null || true)" = "true" ]
}

if [ $# -gt 0 ]; then
  CONTAINERS=("$@")
  echo "=== Restarting containers: ${CONTAINERS[*]} ==="

  running_containers=()
  stopped_or_missing_containers=()
  for c in "${CONTAINERS[@]}"; do
    if container_is_running "$c"; then
      running_containers+=("$c")
    else
      stopped_or_missing_containers+=("$c")
    fi
  done

  if [ ${#running_containers[@]} -gt 0 ]; then
    "${BASE_CMD[@]}" "${ALL_FILES[@]}" restart "${running_containers[@]}"
  fi

  if [ ${#stopped_or_missing_containers[@]} -gt 0 ]; then
    echo "=== Starting stopped/missing containers instead of restart: ${stopped_or_missing_containers[*]} ==="
    compose_up_with_retries "${ALL_FILES[@]}" up -d "${stopped_or_missing_containers[@]}"
  fi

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
echo "=== Preflight: validating image references ==="
validate_image_references "${FILES[@]}"

echo ""
echo "=== Restarting: core ${STACKS[*]} ==="
echo "  Stopping..."
"${BASE_CMD[@]}" "${FILES[@]}" stop

echo "  Starting..."

if [[ " ${STACKS[*]} " == *" media "* ]]; then
  compose_up_with_retries "${FILES[@]}" up -d pihole
  wait_for_service_ready pihole "${PIHOLE_WAIT_TIMEOUT:-180}"
  compose_up_with_retries "${FILES[@]}" up -d gluetun
  wait_for_service_ready gluetun "${GLUETUN_WAIT_TIMEOUT:-180}"
fi

  if is_full_stack_restart; then
    compose_up_with_retries "${FILES[@]}" up -d --remove-orphans
  else
    # Do not remove orphans on partial stack restarts, or services from other
    # stack files (photo/utility) can be torn down unintentionally.
    compose_up_with_retries "${FILES[@]}" up -d
  fi

echo ""
echo "=== Running containers ==="
"${BASE_CMD[@]}" "${FILES[@]}" ps