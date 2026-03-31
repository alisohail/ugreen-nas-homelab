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

is_valid_domain() {
  local value="$1"
  [[ "$value" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]
}

is_valid_host_prefix() {
  local value="$1"
  [[ "$value" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$ ]]
}

is_valid_hostname_with_optional_port() {
  local value="$1"
  [[ "$value" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+(\:[0-9]+)?$ ]]
}

validate_host_prefix_var() {
  local var_name="$1"
  local value="$2"
  if ! is_valid_host_prefix "$value"; then
    echo "ERROR: invalid host prefix in $var_name='$value'"
    echo "       Allowed: lowercase letters, numbers, hyphen, and dot separators"
    echo "       Example valid values: sonarr, sonarr-download, sonarr.download"
    exit 1
  fi
}

validate_unique_values() {
  local label="$1"
  shift
  local values=("$@")
  local seen="|"
  local value
  for value in "${values[@]}"; do
    if [[ "$seen" == *"|$value|"* ]]; then
      echo "ERROR: duplicate $label detected: '$value'"
      exit 1
    fi
    seen+="$value|"
  done
}

validate_csv_hostnames() {
  local var_name="$1"
  local raw_value="$2"
  local entry trimmed
  IFS=',' read -r -a entries <<< "$raw_value"
  for entry in "${entries[@]}"; do
    trimmed="${entry#${entry%%[![:space:]]*}}"
    trimmed="${trimmed%${trimmed##*[![:space:]]}}"
    if [ -z "$trimmed" ]; then
      echo "ERROR: $var_name contains an empty hostname entry"
      exit 1
    fi
    if ! is_valid_hostname_with_optional_port "$trimmed"; then
      echo "ERROR: invalid hostname entry '$trimmed' in $var_name"
      echo "       Expected values like homepage.example.com or homepage.example.com:3000"
      exit 1
    fi
  done
}

validate_file() {
  local path="$1"
  if [ ! -e "$path" ]; then
    echo "ERROR: required path not found: $path"
    exit 1
  fi
}

run_config_check() {
  local label="$1"
  shift

  echo "=== Validating: $label ==="
  docker compose --project-name "${COMPOSE_PROJECT_NAME:-homelab}" --env-file "$ENV_FILE" --env-file "$SECRETS_FILE" "$@" config >/dev/null
  echo "OK: $label"
  echo ""
}

run_preflight_checks() {
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  # shellcheck source=/dev/null
  source "$SECRETS_FILE"
  set +a

  for var in PIHOLE_PASSWORD TS_AUTHKEY VPN_USER VPN_PWD IMMICH_DB_PASSWORD DUPLICATI_SETTINGS_ENCRYPTION_KEY; do
    require_env_var "$var"
  done

  require_env_var DOMAIN_NAME

  if ! is_valid_domain "$DOMAIN_NAME"; then
    echo "ERROR: invalid DOMAIN_NAME='$DOMAIN_NAME'"
    echo "       Use a base domain like example.com (no protocol, no path)"
    exit 1
  fi

  local npm_subdomain="${SUBDOMAIN_NPM:-npm}"
  local pihole_subdomain="${SUBDOMAIN_PIHOLE:-pihole}"
  local jellyfin_subdomain="${SUBDOMAIN_JELLYFIN:-jellyfin}"
  local sonarr_subdomain="${SUBDOMAIN_SONARR:-sonarr}"
  local radarr_subdomain="${SUBDOMAIN_RADARR:-radarr}"
  local prowlarr_subdomain="${SUBDOMAIN_PROWLARR:-prowlarr}"
  local qbittorrent_subdomain="${SUBDOMAIN_QBITTORRENT:-qbittorrent}"
  local sabnzbd_subdomain="${SUBDOMAIN_SABNZBD:-sabnzbd}"
  local overseerr_subdomain="${SUBDOMAIN_OVERSEERR:-overseerr}"
  local bazarr_subdomain="${SUBDOMAIN_BAZARR:-bazarr}"
  local immich_subdomain="${SUBDOMAIN_IMMICH:-immich}"
  local homepage_subdomain="${SUBDOMAIN_HOMEPAGE:-homepage}"
  local portainer_subdomain="${SUBDOMAIN_PORTAINER:-portainer}"
  local duplicati_subdomain="${SUBDOMAIN_DUPLICATI:-duplicati}"
  local uptime_subdomain="${SUBDOMAIN_UPTIME:-uptime}"
  local homeassistant_subdomain="${SUBDOMAIN_HOMEASSISTANT:-ha}"

  validate_host_prefix_var SUBDOMAIN_NPM "$npm_subdomain"
  validate_host_prefix_var SUBDOMAIN_PIHOLE "$pihole_subdomain"
  validate_host_prefix_var SUBDOMAIN_JELLYFIN "$jellyfin_subdomain"
  validate_host_prefix_var SUBDOMAIN_SONARR "$sonarr_subdomain"
  validate_host_prefix_var SUBDOMAIN_RADARR "$radarr_subdomain"
  validate_host_prefix_var SUBDOMAIN_PROWLARR "$prowlarr_subdomain"
  validate_host_prefix_var SUBDOMAIN_QBITTORRENT "$qbittorrent_subdomain"
  validate_host_prefix_var SUBDOMAIN_SABNZBD "$sabnzbd_subdomain"
  validate_host_prefix_var SUBDOMAIN_OVERSEERR "$overseerr_subdomain"
  validate_host_prefix_var SUBDOMAIN_BAZARR "$bazarr_subdomain"
  validate_host_prefix_var SUBDOMAIN_IMMICH "$immich_subdomain"
  validate_host_prefix_var SUBDOMAIN_HOMEPAGE "$homepage_subdomain"
  validate_host_prefix_var SUBDOMAIN_PORTAINER "$portainer_subdomain"
  validate_host_prefix_var SUBDOMAIN_DUPLICATI "$duplicati_subdomain"
  validate_host_prefix_var SUBDOMAIN_UPTIME "$uptime_subdomain"
  validate_host_prefix_var SUBDOMAIN_HOMEASSISTANT "$homeassistant_subdomain"

  validate_unique_values "host prefix" \
    "$npm_subdomain" \
    "$pihole_subdomain" \
    "$jellyfin_subdomain" \
    "$sonarr_subdomain" \
    "$radarr_subdomain" \
    "$prowlarr_subdomain" \
    "$qbittorrent_subdomain" \
    "$sabnzbd_subdomain" \
    "$overseerr_subdomain" \
    "$bazarr_subdomain" \
    "$immich_subdomain" \
    "$homepage_subdomain" \
    "$portainer_subdomain" \
    "$duplicati_subdomain" \
    "$uptime_subdomain" \
    "$homeassistant_subdomain"

  validate_csv_hostnames HOMEPAGE_ALLOWED_HOSTS "${HOMEPAGE_ALLOWED_HOSTS:-${homepage_subdomain}.${DOMAIN_NAME}}"
  validate_csv_hostnames SABNZBD_HOST_WHITELIST "${SABNZBD_HOST_WHITELIST:-${sabnzbd_subdomain}.${DOMAIN_NAME}}"
}

require_command docker
require_command chmod

validate_file "$ENV_FILE"
validate_file "$SECRETS_FILE"
validate_file "$COMPOSE_DIR/base.yml"
validate_file "$COMPOSE_DIR/core.yml"
validate_file "$COMPOSE_DIR/media.yml"
validate_file "$COMPOSE_DIR/photo.yml"
validate_file "$COMPOSE_DIR/helper/hwaccel.ml.yml"
validate_file "$COMPOSE_DIR/utility.yml"

chmod 600 "$SECRETS_FILE"

run_preflight_checks

run_config_check "core only" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml"

run_config_check "arr stack" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml" \
  -f "$COMPOSE_DIR/media.yml"

run_config_check "photo stack" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml" \
  -f "$COMPOSE_DIR/photo.yml"

run_config_check "utility stack" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml" \
  -f "$COMPOSE_DIR/utility.yml"

run_config_check "all stacks" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml" \
  -f "$COMPOSE_DIR/media.yml" \
  -f "$COMPOSE_DIR/photo.yml" \
  -f "$COMPOSE_DIR/utility.yml"

echo "Compose validation completed successfully."
