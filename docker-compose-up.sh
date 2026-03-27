#!/bin/bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
SECRETS_FILE="$SCRIPT_DIR/.secrets.env"
COMPOSE_DIR="$SCRIPT_DIR/compose"

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available in PATH"
    exit 1
  fi
}

ip_to_int() {
  local ip="$1"
  local a b c d
  IFS=. read -r a b c d <<< "$ip"
  echo $(( (a << 24) + (b << 16) + (c << 8) + d ))
}

cidr_bounds() {
  local cidr="$1"
  local ip prefix mask network broadcast host_int
  IFS=/ read -r ip prefix <<< "$cidr"
  if [ -z "$ip" ] || [ -z "$prefix" ] || [ "$prefix" -lt 0 ] || [ "$prefix" -gt 32 ]; then
    echo "ERROR: invalid CIDR '$cidr' in $ENV_FILE"
    exit 1
  fi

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
  require_command grep
  require_command ip

  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a

  for var in PROXY_SUBNET INTERNAL_SUBNET VPN_SUBNET LAN_SUBNET MACVLAN_SUBNET MACVLAN_IP_RANGE; do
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

# Validate required files
if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found at $ENV_FILE"
  exit 1
fi

if [ ! -f "$SECRETS_FILE" ]; then
  echo "ERROR: .secrets.env not found at $SECRETS_FILE"
  echo "       Copy .secrets.env.example to .secrets.env and fill in your credentials."
  exit 1
fi

# Tighten permissions on the secrets file every run (idempotent)
chmod 600 "$SECRETS_FILE"

if [ ! -d "$COMPOSE_DIR" ]; then
  echo "ERROR: compose/ directory not found at $COMPOSE_DIR"
  exit 1
fi

run_preflight_checks

# Menu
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
echo "               Dozzle, Duplicati, Uptime Kuma"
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

# Derive paths (matching compose file volume mounts)
CONFIG_BASE="${SSD_VOLUME_ROOT}${CONFIG_ROOT}"   # /volume2/docker/config
MEDIA_BASE="${HHD_VOLUME_ROOT}${MEDIA_ROOT}"     # /volume1/docker-media/data
BACKUP_BASE="${HHD_VOLUME_ROOT}${BACKUP_ROOT}"   # /volume1/app-backups
PHOTOS_BASE="${HHD_VOLUME_ROOT}${PHOTOS_ROOT}"   # /volume1/photos

# --- Create directory structure (always run — mkdir -p is idempotent) ---
echo ""
echo "=== Creating directory structure ==="

# Core dirs (always created regardless of stack choice)
mkdir -p "${CONFIG_BASE}"/{npm/data,npm/letsencrypt,portainer,tailscale/{state,run},homepage,duplicati,homeassistant,uptime-kuma,dozzle}
mkdir -p "${CONFIG_BASE}"/pihole/{etc-pihole,etc-dnsmasq.d}
mkdir -p "${BACKUP_BASE}"

# Media dirs — only when media stack is selected
if [[ " ${STACKS[*]} " == *" media "* ]]; then
  mkdir -p "${MEDIA_BASE}"/downloads/{completed,incomplete}
  mkdir -p "${MEDIA_BASE}"/media/{movies,tv}
  mkdir -p "${CONFIG_BASE}"/media/{gluetun,qbittorrent,sabnzbd,sonarr,radarr,prowlarr,bazarr,seerr,recyclarr,flaresolverr}
  mkdir -p "${CONFIG_BASE}"/media/jellyfin/{config,cache}
fi

# Photo dirs — only when photo stack is selected
if [[ " ${STACKS[*]} " == *" photo "* ]]; then
  mkdir -p "${PHOTOS_BASE}"
  mkdir -p "${CONFIG_BASE}"/media/immich/{upload,postgres,redis,cache}
fi

# Set ownership so containers can read/write
chown -R "${PUID}:${PGID}" "${MEDIA_BASE}" 2>/dev/null || true
chown -R "${PUID}:${PGID}" "${PHOTOS_BASE}" 2>/dev/null || true
chown -R "${PUID}:${PGID}" "${CONFIG_BASE}" 2>/dev/null || true
chown -R "${PUID}:${PGID}" "${BACKUP_BASE}" 2>/dev/null || true

echo "  Done."

# Build compose file list: base + core are always included; add each stack file
# To add a new stack: create compose/<name>.yml and add a case entry below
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

docker compose --project-name nas --env-file "$ENV_FILE" --env-file "$SECRETS_FILE" "${FILES[@]}" up -d --remove-orphans

echo ""
echo "=== Running containers ==="
docker compose --project-name nas --env-file "$ENV_FILE" --env-file "$SECRETS_FILE" "${FILES[@]}" ps
