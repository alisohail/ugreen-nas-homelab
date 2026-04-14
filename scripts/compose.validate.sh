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
    return 1
  fi

  local na nb nc nd
  na=$((10#$a)); nb=$((10#$b)); nc=$((10#$c)); nd=$((10#$d))
  if [ "$na" -gt 255 ] || [ "$nb" -gt 255 ] || [ "$nc" -gt 255 ] || [ "$nd" -gt 255 ]; then
    return 1
  fi

  return 0
}

ip_to_int() {
  local ip="$1"
  local a b c d
  IFS=. read -r a b c d <<< "$ip"
  echo $(( (10#$a << 24) + (10#$b << 16) + (10#$c << 8) + 10#$d ))
}

validate_cidr() {
  local cidr="$1"
  local ip prefix

  IFS=/ read -r ip prefix <<< "$cidr"
  if [ -z "$ip" ] || [ -z "$prefix" ] || [[ ! "$prefix" =~ ^[0-9]+$ ]]; then
    return 1
  fi
  if [ "$prefix" -lt 0 ] || [ "$prefix" -gt 32 ]; then
    return 1
  fi

  validate_ipv4 "$ip"
}

cidr_bounds() {
  local cidr="$1"
  local ip prefix mask network broadcast host_int

  IFS=/ read -r ip prefix <<< "$cidr"
  host_int="$(ip_to_int "$ip")"
  if [ "$prefix" -eq 0 ]; then
    mask=0
  else
    mask=$(( (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF ))
  fi

  network=$(( host_int & mask ))
  broadcast=$(( network | (0xFFFFFFFF ^ mask) ))
  echo "$network $broadcast"
}

cidr_contains_ip() {
  local cidr="$1"
  local ip="$2"
  local start end ip_int

  read -r start end <<< "$(cidr_bounds "$cidr")"
  ip_int="$(ip_to_int "$ip")"

  [ "$ip_int" -ge "$start" ] && [ "$ip_int" -le "$end" ]
}

assert_ip_in_cidr() {
  local label="$1"
  local ip="$2"
  local cidr="$3"

  if ! cidr_contains_ip "$cidr" "$ip"; then
    echo "ERROR: $label ($ip) is not inside $cidr"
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
      echo "       Expected values like jellyfin.example.com or jellyfin.example.com:8096"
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

  for var in PIHOLE_PASSWORD TS_AUTHKEY IMMICH_DB_PASSWORD DUPLICATI_SETTINGS_ENCRYPTION_KEY; do
    require_env_var "$var"
  done

  require_env_var DOMAIN_NAME

  for var in PROXY_SUBNET INTERNAL_SUBNET VPN_SUBNET LAN_SUBNET MACVLAN_SUBNET MACVLAN_IP_RANGE HOST_MACVLAN_IP PIHOLE_MACVLAN_IP MACVLAN_GATEWAY; do
    require_env_var "$var"
  done

  if ! is_valid_domain "$DOMAIN_NAME"; then
    echo "ERROR: invalid DOMAIN_NAME='$DOMAIN_NAME'"
    echo "       Use a base domain like example.com (no protocol, no path)"
    exit 1
  fi

  for cidr_var in PROXY_SUBNET INTERNAL_SUBNET VPN_SUBNET LAN_SUBNET MACVLAN_SUBNET MACVLAN_IP_RANGE; do
    if ! validate_cidr "${!cidr_var}"; then
      echo "ERROR: invalid CIDR in $cidr_var='${!cidr_var}'"
      exit 1
    fi
  done

  for ip_var in HOST_MACVLAN_IP PIHOLE_MACVLAN_IP MACVLAN_GATEWAY; do
    if ! validate_ipv4 "${!ip_var}"; then
      echo "ERROR: invalid IPv4 in $ip_var='${!ip_var}'"
      exit 1
    fi
  done

  if [ "$LAN_SUBNET" != "$MACVLAN_SUBNET" ]; then
    echo "ERROR: LAN_SUBNET ($LAN_SUBNET) must match MACVLAN_SUBNET ($MACVLAN_SUBNET)"
    exit 1
  fi

  read -r macvlan_start macvlan_end <<< "$(cidr_bounds "$MACVLAN_SUBNET")"
  read -r range_start range_end <<< "$(cidr_bounds "$MACVLAN_IP_RANGE")"
  if [ "$range_start" -lt "$macvlan_start" ] || [ "$range_end" -gt "$macvlan_end" ]; then
    echo "ERROR: MACVLAN_IP_RANGE ($MACVLAN_IP_RANGE) must be contained within MACVLAN_SUBNET ($MACVLAN_SUBNET)"
    exit 1
  fi

  assert_ip_in_cidr "HOST_MACVLAN_IP" "$HOST_MACVLAN_IP" "$MACVLAN_SUBNET"
  assert_ip_in_cidr "PIHOLE_MACVLAN_IP" "$PIHOLE_MACVLAN_IP" "$MACVLAN_IP_RANGE"
  assert_ip_in_cidr "MACVLAN_GATEWAY" "$MACVLAN_GATEWAY" "$MACVLAN_SUBNET"

  if [ "$HOST_MACVLAN_IP" = "$PIHOLE_MACVLAN_IP" ]; then
    echo "ERROR: HOST_MACVLAN_IP and PIHOLE_MACVLAN_IP must be different"
    exit 1
  fi

  # Validate that all configured static proxy IPs are unique.
  # PIHOLE_PROXY_IP and NPM_VIRTUAL_IP both get ipv4_address assignments on the
  # proxy network. If they collide with each other OR with a dynamically assigned
  # container address from a previous run, Docker will refuse to start the service.
  local all_proxy_ip_vars=(
    PORTAINER_PROXY_IP
    GLUETUN_PROXY_IP
    JELLYFIN_PROXY_IP
    SEERR_PROXY_IP
    BAZARR_PROXY_IP
    RECYCLARR_PROXY_IP
    IMMICH_SERVER_PROXY_IP
    DUPLICATI_PROXY_IP
    PIHOLE_PROXY_IP
    NPM_VIRTUAL_IP
    UPTIME_KUMA_PROXY_IP
  )
  local all_internal_ip_vars=(
    IMMICH_POSTGRES_INTERNAL_IP
    IMMICH_REDIS_INTERNAL_IP
    IMMICH_SERVER_INTERNAL_IP
    IMMICH_ML_INTERNAL_IP
  )

  for proxy_ip_var in "${all_proxy_ip_vars[@]}"; do
    local val="${!proxy_ip_var:-}"
    [ -z "$val" ] && continue
    if ! validate_ipv4 "$val"; then
      echo "ERROR: invalid IPv4 in $proxy_ip_var='$val'"
      exit 1
    fi
    assert_ip_in_cidr "$proxy_ip_var" "$val" "$PROXY_SUBNET"
  done

  for internal_ip_var in "${all_internal_ip_vars[@]}"; do
    local val="${!internal_ip_var:-}"
    [ -z "$val" ] && continue
    if ! validate_ipv4 "$val"; then
      echo "ERROR: invalid IPv4 in $internal_ip_var='$val'"
      exit 1
    fi
    assert_ip_in_cidr "$internal_ip_var" "$val" "$INTERNAL_SUBNET"
  done

  # Collect set values and check for duplicates within each network.
  local proxy_vals=() internal_vals=()
  for v in "${all_proxy_ip_vars[@]}"; do
    local val="${!v:-}"
    [ -n "$val" ] && proxy_vals+=("$val")
  done
  for v in "${all_internal_ip_vars[@]}"; do
    local val="${!v:-}"
    [ -n "$val" ] && internal_vals+=("$val")
  done
  validate_unique_values "proxy static IP" "${proxy_vals[@]}"
  [ ${#internal_vals[@]} -gt 0 ] && validate_unique_values "internal static IP" "${internal_vals[@]}"

  local vpn_service_provider="${VPN_SERVICE_PROVIDER:-custom}"
  local vpn_type="${VPN_TYPE:-wireguard}"
  if [ "$vpn_service_provider" = "custom" ] && [ "$vpn_type" = "wireguard" ]; then
    local gluetun_wg0_conf="${SSD_VOLUME_ROOT}${CONFIG_ROOT}/media/gluetun/wg0.conf"

    if [ ! -e "$gluetun_wg0_conf" ]; then
      echo "ERROR: custom WireGuard requires wg0.conf at $gluetun_wg0_conf"
      echo "       Docker may create this as a directory if the source file is missing."
      echo "       Create it as a file before running compose."
      exit 1
    fi

    if [ -d "$gluetun_wg0_conf" ]; then
      echo "ERROR: $gluetun_wg0_conf is a directory, but it must be a file"
      echo "       Fix: rmdir $gluetun_wg0_conf"
      echo "            then create the file and paste your WireGuard config"
      exit 1
    fi

    if [ ! -f "$gluetun_wg0_conf" ]; then
      echo "ERROR: $gluetun_wg0_conf exists but is not a regular file"
      exit 1
    fi

    for required_key in PrivateKey Address PublicKey Endpoint; do
      if ! grep -Eq "^[[:space:]]*$required_key[[:space:]]*=" "$gluetun_wg0_conf"; then
        echo "ERROR: wg0.conf is missing required WireGuard key: $required_key"
        exit 1
      fi
    done
  fi

  local npm_subdomain="${SUBDOMAIN_NPM:-npm}"
  local pihole_subdomain="${SUBDOMAIN_PIHOLE:-pihole}"
  local jellyfin_subdomain="${SUBDOMAIN_JELLYFIN:-jellyfin}"
  local sonarr_subdomain="${SUBDOMAIN_SONARR:-sonarr}"
  local radarr_subdomain="${SUBDOMAIN_RADARR:-radarr}"
  local prowlarr_subdomain="${SUBDOMAIN_PROWLARR:-prowlarr}"
  local qbittorrent_subdomain="${SUBDOMAIN_QBITTORRENT:-qbittorrent}"
  local qbitrr_subdomain="${SUBDOMAIN_QBITRR:-qbitrr}"
  local sabnzbd_subdomain="${SUBDOMAIN_SABNZBD:-sabnzbd}"
  local overseerr_subdomain="${SUBDOMAIN_OVERSEERR:-overseerr}"
  local bazarr_subdomain="${SUBDOMAIN_BAZARR:-bazarr}"
  local immich_subdomain="${SUBDOMAIN_IMMICH:-immich}"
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
  validate_host_prefix_var SUBDOMAIN_QBITRR "$qbitrr_subdomain"
  validate_host_prefix_var SUBDOMAIN_SABNZBD "$sabnzbd_subdomain"
  validate_host_prefix_var SUBDOMAIN_OVERSEERR "$overseerr_subdomain"
  validate_host_prefix_var SUBDOMAIN_BAZARR "$bazarr_subdomain"
  validate_host_prefix_var SUBDOMAIN_IMMICH "$immich_subdomain"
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
    "$qbitrr_subdomain" \
    "$sabnzbd_subdomain" \
    "$overseerr_subdomain" \
    "$bazarr_subdomain" \
    "$immich_subdomain" \
    "$portainer_subdomain" \
    "$duplicati_subdomain" \
    "$uptime_subdomain" \
    "$homeassistant_subdomain"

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
