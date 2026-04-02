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

validate_runtime_path() {
  local label="$1"
  local path="$2"
  if [ -z "$path" ] || [ "$path" = "/" ]; then
    echo "ERROR: unsafe path resolved for $label: '$path'"
    exit 1
  fi
}

ensure_owned_dir() {
  local path="$1"

  if [ ! -d "$path" ]; then
    mkdir -p "$path"
    chown "${PUID}:${PGID}" "$path" 2>/dev/null || true
  fi
}

normalize_pihole_permissions() {
  local pihole_base="$1"

  if [ ! -d "$pihole_base" ]; then
    return 0
  fi

  chown -R "${PUID}:${PGID}" "$pihole_base" 2>/dev/null || true

  if command -v find >/dev/null 2>&1; then
    find "$pihole_base" -type d -exec chmod 755 {} + 2>/dev/null || true
  fi
}

normalize_immich_redis_permissions() {
  local redis_base="$1"

  if [ ! -d "$redis_base" ]; then
    return 0
  fi

  chmod 755 "$redis_base" 2>/dev/null || true
  chown -R "${PUID}:${PGID}" "$redis_base" 2>/dev/null || true

  if command -v find >/dev/null 2>&1; then
    find "$redis_base" -type d -exec chmod 755 {} + 2>/dev/null || true
    find "$redis_base" -type f -exec chmod 644 {} + 2>/dev/null || true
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
  # shellcheck source=/dev/null
  source "$SECRETS_FILE"
  set +a

  for var in PROXY_SUBNET INTERNAL_SUBNET VPN_SUBNET LAN_SUBNET MACVLAN_SUBNET MACVLAN_IP_RANGE SSD_VOLUME_ROOT HHD_VOLUME_ROOT CONFIG_ROOT MEDIA_ROOT BACKUP_ROOT PHOTOS_ROOT; do
    require_env_var "$var"
  done

  for var in PIHOLE_PASSWORD TS_AUTHKEY IMMICH_DB_PASSWORD DUPLICATI_SETTINGS_ENCRYPTION_KEY; do
    require_env_var "$var"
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

wait_for_gluetun_ready() {
  local timeout_seconds="${GLUETUN_WAIT_TIMEOUT:-180}"
  local elapsed=0
  local sleep_step=3
  local status health

  echo "=== Waiting for gluetun readiness (timeout: ${timeout_seconds}s) ==="

  while [ "$elapsed" -lt "$timeout_seconds" ]; do
    status="$(docker inspect --format '{{.State.Status}}' gluetun 2>/dev/null || true)"
    health="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' gluetun 2>/dev/null || true)"

    if [ "$status" = "running" ] && { [ "$health" = "healthy" ] || [ "$health" = "none" ]; }; then
      echo "Gluetun ready: status=$status health=$health"
      return 0
    fi

    if [ "$status" = "exited" ] || [ "$status" = "dead" ]; then
      echo "ERROR: gluetun failed early (status=$status health=${health:-unknown})"
      docker logs --tail 100 gluetun 2>/dev/null || true
      return 1
    fi

    echo "Waiting... gluetun status=${status:-missing} health=${health:-unknown} (${elapsed}s/${timeout_seconds}s)"
    sleep "$sleep_step"
    elapsed=$((elapsed + sleep_step))
  done

  echo "ERROR: timed out waiting for gluetun readiness after ${timeout_seconds}s"
  docker logs --tail 100 gluetun 2>/dev/null || true
  return 1
}

wait_for_pihole_ready() {
  local timeout_seconds="${PIHOLE_WAIT_TIMEOUT:-180}"
  local elapsed=0
  local sleep_step=3
  local status health

  echo "=== Waiting for pihole readiness (timeout: ${timeout_seconds}s) ==="

  while [ "$elapsed" -lt "$timeout_seconds" ]; do
    status="$(docker inspect --format '{{.State.Status}}' pihole 2>/dev/null || true)"
    health="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' pihole 2>/dev/null || true)"

    if [ "$status" = "running" ] && { [ "$health" = "healthy" ] || [ "$health" = "none" ]; }; then
      echo "Pihole ready: status=$status health=$health"
      return 0
    fi

    if [ "$status" = "exited" ] || [ "$status" = "dead" ]; then
      echo "ERROR: pihole failed early (status=$status health=${health:-unknown})"
      docker logs --tail 100 pihole 2>/dev/null || true
      return 1
    fi

    echo "Waiting... pihole status=${status:-missing} health=${health:-unknown} (${elapsed}s/${timeout_seconds}s)"
    sleep "$sleep_step"
    elapsed=$((elapsed + sleep_step))
  done

  echo "ERROR: timed out waiting for pihole readiness after ${timeout_seconds}s"
  docker logs --tail 100 pihole 2>/dev/null || true
  return 1
}

compose_up_with_retries() {
  local max_attempts="${COMPOSE_UP_RETRIES:-3}"
  local attempt=1

  while [ "$attempt" -le "$max_attempts" ]; do
    if docker compose --project-name "${COMPOSE_PROJECT_NAME:-homelab}" --env-file "$ENV_FILE" --env-file "$SECRETS_FILE" "$@"; then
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

echo "==============================="
echo "   Docker Stack Installer"
echo "==============================="
echo ""
echo "  1) ARR Stack    (core + media)"
echo "     Includes: Pi-hole, NPM, Tailscale, Gluetun, Sonarr,"
echo "               Radarr, Prowlarr, qBittorrent, SABnzbd,"
echo "               Bazarr, Jellyfin, Overseerr, Recyclarr"
echo ""
echo "  2) Photos       (core + photo)"
echo "     Includes: Pi-hole, NPM, Tailscale, Immich"
echo ""
echo "  3) Utility      (core + utility)"
echo "     Includes: Pi-hole, NPM, Tailscale, Home Assistant,"
echo "               Duplicati, Uptime Kuma"
echo ""
echo "  4) All          (core + media + photo + utility)"
echo "     Installs everything"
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

PUID=${PUID:-1000}
PGID=${PGID:-1000}

CONFIG_BASE="${SSD_VOLUME_ROOT}${CONFIG_ROOT}"
MEDIA_BASE="${HHD_VOLUME_ROOT}${MEDIA_ROOT}"
BACKUP_BASE="${HHD_VOLUME_ROOT}${BACKUP_ROOT}"
PHOTOS_BASE="${HHD_VOLUME_ROOT}${PHOTOS_ROOT}"

echo ""
echo "=== Creating directory structure ==="

validate_runtime_path "CONFIG_BASE" "$CONFIG_BASE"
validate_runtime_path "MEDIA_BASE" "$MEDIA_BASE"
validate_runtime_path "BACKUP_BASE" "$BACKUP_BASE"
validate_runtime_path "PHOTOS_BASE" "$PHOTOS_BASE"

ensure_owned_dir "${CONFIG_BASE}/npm/data"
ensure_owned_dir "${CONFIG_BASE}/npm/letsencrypt"
ensure_owned_dir "${CONFIG_BASE}/portainer"
ensure_owned_dir "${CONFIG_BASE}/tailscale/state"
ensure_owned_dir "${CONFIG_BASE}/tailscale/run"
ensure_owned_dir "${CONFIG_BASE}/duplicati"
ensure_owned_dir "${CONFIG_BASE}/homeassistant"
ensure_owned_dir "${CONFIG_BASE}/uptime-kuma"
ensure_owned_dir "${CONFIG_BASE}/pihole/etc-pihole"
ensure_owned_dir "${CONFIG_BASE}/pihole/etc-dnsmasq.d"
normalize_pihole_permissions "${CONFIG_BASE}/pihole"
ensure_owned_dir "${BACKUP_BASE}"

if [[ " ${STACKS[*]} " == *" media "* ]]; then
  ensure_owned_dir "${MEDIA_BASE}/torrents/tv"
  ensure_owned_dir "${MEDIA_BASE}/torrents/movies"
  ensure_owned_dir "${MEDIA_BASE}/usenet/complete"
  ensure_owned_dir "${MEDIA_BASE}/usenet/incomplete"
  ensure_owned_dir "${MEDIA_BASE}/media/movies"
  ensure_owned_dir "${MEDIA_BASE}/media/tv"
  ensure_owned_dir "${CONFIG_BASE}/media/gluetun"
  ensure_owned_dir "${CONFIG_BASE}/media/qbittorrent"
  ensure_owned_dir "${CONFIG_BASE}/media/sabnzbd"
  ensure_owned_dir "${CONFIG_BASE}/media/sonarr"
  ensure_owned_dir "${CONFIG_BASE}/media/radarr"
  ensure_owned_dir "${CONFIG_BASE}/media/prowlarr"
  ensure_owned_dir "${CONFIG_BASE}/media/bazarr"
  ensure_owned_dir "${CONFIG_BASE}/media/seerr"
  ensure_owned_dir "${CONFIG_BASE}/media/recyclarr"
  ensure_owned_dir "${CONFIG_BASE}/media/jellyfin/config"
  ensure_owned_dir "${CONFIG_BASE}/media/jellyfin/cache"
fi

if [[ " ${STACKS[*]} " == *" photo "* ]]; then
  ensure_owned_dir "${PHOTOS_BASE}"
  ensure_owned_dir "${CONFIG_BASE}/media/immich/upload"
  ensure_owned_dir "${CONFIG_BASE}/media/immich/postgres"
  ensure_owned_dir "${CONFIG_BASE}/media/immich/redis"
  normalize_immich_redis_permissions "${CONFIG_BASE}/media/immich/redis"
  ensure_owned_dir "${CONFIG_BASE}/media/immich/cache"
fi

echo "  Done."

FILES=(-f "$COMPOSE_DIR/base.yml" -f "$COMPOSE_DIR/core.yml")
for s in "${STACKS[@]}"; do
  case "$s" in
    media)   FILES+=(-f "$COMPOSE_DIR/media.yml") ;;
    photo)   FILES+=(-f "$COMPOSE_DIR/photo.yml") ;;
    utility) FILES+=(-f "$COMPOSE_DIR/utility.yml") ;;
  esac
done

echo ""
echo "=== Starting: core ${STACKS[*]} ==="
echo "  Compose dir  : $COMPOSE_DIR"
echo "  Env file     : $ENV_FILE"
echo "  Secrets file : $SECRETS_FILE"
echo ""

if [[ " ${STACKS[*]} " == *" media "* ]]; then
  echo "=== Media stack selected: starting pihole then gluetun ==="
  compose_up_with_retries "${FILES[@]}" up -d pihole
  wait_for_pihole_ready
  compose_up_with_retries "${FILES[@]}" up -d gluetun
  wait_for_gluetun_ready
fi

compose_up_with_retries "${FILES[@]}" up -d --remove-orphans

echo ""
echo "=== Running containers ==="
docker compose --project-name "${COMPOSE_PROJECT_NAME:-homelab}" --env-file "$ENV_FILE" --env-file "$SECRETS_FILE" "${FILES[@]}" ps