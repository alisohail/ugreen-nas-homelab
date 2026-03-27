#!/bin/bash

set -euo pipefail

declare -A IMAGE_VAR_BY_CONTAINER=(
  [pihole]=PIHOLE_IMAGE_TAG
  [npm]=NPM_IMAGE_TAG
  [tailscale]=TAILSCALE_IMAGE_TAG
  [portainer]=PORTAINER_IMAGE_TAG
  [deunhealth]=DEUNHEALTH_IMAGE_TAG
  [watchtower]=WATCHTOWER_IMAGE_TAG
  [homepage]=HOMEPAGE_IMAGE_TAG
  [gluetun]=GLUETUN_IMAGE_TAG
  [qbittorrent]=QBITTORRENT_IMAGE_TAG
  [sabnzbd]=SABNZBD_IMAGE_TAG
  [prowlarr]=PROWLARR_IMAGE_TAG
  [flaresolverr]=FLARESOLVERR_IMAGE_TAG
  [sonarr]=SONARR_IMAGE_TAG
  [radarr]=RADARR_IMAGE_TAG
  [jellyfin]=JELLYFIN_IMAGE_TAG
  [seerr]=OVERSEERR_IMAGE_TAG
  [bazarr]=BAZARR_IMAGE_TAG
  [recyclarr]=RECYCLARR_IMAGE_TAG
  [immich-postgres]=IMMICH_POSTGRES_IMAGE_TAG
  [immich-redis]=IMMICH_REDIS_IMAGE_TAG
  [homeassistant]=HOMEASSISTANT_IMAGE_TAG
  [dozzle]=DOZZLE_IMAGE_TAG
  [duplicati]=DUPLICATI_IMAGE_TAG
  [uptime-kuma]=UPTIME_KUMA_IMAGE_TAG
)

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available in PATH"
    exit 1
  fi
}

extract_tag() {
  local image_ref="$1"
  local image_no_digest="${image_ref%@*}"
  echo "${image_no_digest##*:}"
}

require_command docker

echo "# Paste the lines below into .env after you validate a known-good deployment"
echo "# This freezes the repo to the image tags currently running on your NAS"
echo ""

{
  for container_name in "${!IMAGE_VAR_BY_CONTAINER[@]}"; do
    if docker inspect "$container_name" >/dev/null 2>&1; then
      image_ref="$(docker inspect --format '{{.Config.Image}}' "$container_name")"
      tag_value="$(extract_tag "$image_ref")"
      echo "${IMAGE_VAR_BY_CONTAINER[$container_name]}=$tag_value"
    fi
  done

  if docker inspect immich-server >/dev/null 2>&1; then
    immich_image="$(docker inspect --format '{{.Config.Image}}' immich-server)"
    immich_tag="$(extract_tag "$immich_image")"
    echo "IMMICH_VERSION=$immich_tag"
  fi
} | sort