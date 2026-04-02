#!/bin/bash

set -euo pipefail

declare -A IMAGE_VAR_BY_CONTAINER=(
  [pihole]=PIHOLE_IMAGE_TAG
  [npm]=NPM_IMAGE_TAG
  [tailscale]=TAILSCALE_IMAGE_TAG
  [portainer]=PORTAINER_IMAGE_TAG
  [deunhealth]=DEUNHEALTH_IMAGE_TAG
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
  [duplicati]=DUPLICATI_IMAGE_TAG
  [uptime-kuma]=UPTIME_KUMA_IMAGE_TAG
  [diun]=DIUN_IMAGE_TAG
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
  if [[ "${image_no_digest##*/}" == *:* ]]; then
    echo "${image_no_digest##*:}"
    return
  fi
  echo "latest"
}

extract_repo() {
  local image_ref="$1"
  local image_no_digest="${image_ref%@*}"
  if [[ "${image_no_digest##*/}" == *:* ]]; then
    echo "${image_no_digest%:*}"
    return
  fi
  echo "$image_no_digest"
}

extract_digest_from_image_id() {
  local image_id="$1"
  local repo_name="$2"
  local repo_digest=""

  while IFS= read -r candidate; do
    [ -z "$candidate" ] && continue
    if [[ "$candidate" == "$repo_name"@* ]]; then
      repo_digest="$candidate"
      break
    fi
    [ -z "$repo_digest" ] && repo_digest="$candidate"
  done < <(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$image_id" 2>/dev/null || true)

  if [[ "$repo_digest" == *@* ]]; then
    echo "${repo_digest#*@}"
  fi
}

extract_lock_value() {
  local image_ref="$1"
  local image_id="$2"
  local tag_value repo_name digest_value

  tag_value="$(extract_tag "$image_ref")"
  repo_name="$(extract_repo "$image_ref")"
  digest_value="$(extract_digest_from_image_id "$image_id" "$repo_name")"

  if [ -n "$digest_value" ]; then
    echo "${tag_value}@${digest_value}"
    return
  fi

  echo "$tag_value"
}

require_command docker

echo "# Paste the lines below into .env after you validate a known-good deployment"
echo "# This freezes the repo to the exact image tag@digest currently running on your NAS"
echo "# If digest is unavailable, script falls back to plain tag"
echo ""

{
  for container_name in "${!IMAGE_VAR_BY_CONTAINER[@]}"; do
    if docker inspect "$container_name" >/dev/null 2>&1; then
      image_ref="$(docker inspect --format '{{.Config.Image}}' "$container_name")"
      image_id="$(docker inspect --format '{{.Image}}' "$container_name")"
      lock_value="$(extract_lock_value "$image_ref" "$image_id")"
      echo "${IMAGE_VAR_BY_CONTAINER[$container_name]}=$lock_value"
    fi
  done

  if docker inspect immich-server >/dev/null 2>&1; then
    immich_image="$(docker inspect --format '{{.Config.Image}}' immich-server)"
    immich_image_id="$(docker inspect --format '{{.Image}}' immich-server)"
    immich_lock_value="$(extract_lock_value "$immich_image" "$immich_image_id")"
    echo "IMMICH_VERSION=$immich_lock_value"
  fi
} | sort