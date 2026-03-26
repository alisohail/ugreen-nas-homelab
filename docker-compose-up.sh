#!/bin/bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
COMPOSE_FILE="$SCRIPT_DIR/ugreen-nas-compose-v2.yml"

# Validate files exist
if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found at $ENV_FILE"
  exit 1
fi

if [ ! -f "$COMPOSE_FILE" ]; then
  echo "ERROR: Compose file not found at $COMPOSE_FILE"
  exit 1
fi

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
  1) PROFILES=(core media) ;;
  2) PROFILES=(core photo) ;;
  3) PROFILES=(core utility) ;;
  4) PROFILES=(core media photo utility) ;;
  *)
    echo "ERROR: Invalid choice '$CHOICE'. Please enter 1, 2, 3, or 4."
    exit 1
    ;;
esac

# Pull required vars from .env
source <(grep -E '^(PUID|PGID|HHD_VOLUME_ROOT|SSD_VOLUME_ROOT|CONFIG_ROOT|MEDIA_ROOT|BACKUP_ROOT|PHOTOS_ROOT)=' "$ENV_FILE")
PUID=${PUID:-1000}
PGID=${PGID:-1000}

# Derive paths (matching compose file volume mounts)
CONFIG_BASE="${SSD_VOLUME_ROOT}${CONFIG_ROOT}"   # /volume2/docker/config
MEDIA_BASE="${HHD_VOLUME_ROOT}${MEDIA_ROOT}"     # /volume1/docker-media/data
BACKUP_BASE="${HHD_VOLUME_ROOT}${BACKUP_ROOT}"   # /volume1/app-backups
PHOTOS_BASE="${HHD_VOLUME_ROOT}${PHOTOS_ROOT}"   # /volume1/photos

# --- Create directory structure (skipped if already present) ---
echo ""
echo "=== Creating directory structure ==="

if [ -d "${CONFIG_BASE}" ]; then
  echo "  Directories already exist — skipping."
else
  # Core dirs
  mkdir -p "${CONFIG_BASE}"/{npm/data,npm/letsencrypt,portainer,tailscale/{state,run},homepage,duplicati,homeassistant,uptime-kuma,dozzle}
  mkdir -p "${CONFIG_BASE}"/pihole/{etc-pihole,etc-dnsmasq.d}
  mkdir -p "${BACKUP_BASE}"

  # Media dirs
  if [[ " ${PROFILES[*]} " == *" media "* ]]; then
    mkdir -p "${MEDIA_BASE}"/downloads/{completed,incomplete}
    mkdir -p "${MEDIA_BASE}"/media/{movies,tv}
    mkdir -p "${CONFIG_BASE}"/media/{gluetun,qbittorrent,sabnzbd,sonarr,radarr,prowlarr,bazarr,seerr,recyclarr,flaresolverr}
    mkdir -p "${CONFIG_BASE}"/media/jellyfin/{config,cache}
  fi

  # Photo dirs
  if [[ " ${PROFILES[*]} " == *" photo "* ]]; then
    mkdir -p "${PHOTOS_BASE}"
    mkdir -p "${CONFIG_BASE}"/media/immich/{upload,postgres,redis,cache}
  fi

  # Set ownership so containers can read/write
  chown -R "${PUID}:${PGID}" "${MEDIA_BASE}" 2>/dev/null || true
  chown -R "${PUID}:${PGID}" "${PHOTOS_BASE}" 2>/dev/null || true
  chown -R "${PUID}:${PGID}" "${CONFIG_BASE}" 2>/dev/null || true
  chown -R "${PUID}:${PGID}" "${BACKUP_BASE}" 2>/dev/null || true

  echo "  Done."
fi

# Build --profile flags
PROFILE_FLAGS=()
for p in "${PROFILES[@]}"; do
  PROFILE_FLAGS+=(--profile "$p")
done

echo ""
echo "=== Starting: ${PROFILES[*]} ==="
echo "  Compose file : $COMPOSE_FILE"
echo "  Env file     : $ENV_FILE"
echo ""

docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "${PROFILE_FLAGS[@]}" up -d --remove-orphans

echo ""
echo "=== Running containers ==="
docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "${PROFILE_FLAGS[@]}" ps
