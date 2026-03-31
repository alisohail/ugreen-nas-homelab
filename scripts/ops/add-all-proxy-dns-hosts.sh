#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SINGLE_HELPER="$PROJECT_DIR/scripts/ops/add-proxy-dns-host.sh"
ENV_FILE="$PROJECT_DIR/.env"

APPLY=false
DOMAIN=""
DNS_TARGET=""
NPM_EMAIL=""
NPM_PASSWORD=""
NPM_CERT_ID="0"
NPM_URL="http://127.0.0.1:81/api"
NPM_SUBDOMAIN=""
UPDATE_EXISTING=false

usage() {
  cat <<'EOF'
Create all standard Pi-hole local DNS entries and NPM proxy hosts for this stack.

This helper uses scripts/ops/add-proxy-dns-host.sh for each service.
Default mode is dry-run (no changes).

Usage:
  bash scripts/ops/add-all-proxy-dns-hosts.sh \
    --dns-target 192.168.68.10 \
    --npm-subdomain npm \
    --npm-email admin@example.com \
    --npm-password 'your-password' \
    --npm-cert-id 1 \
    --apply

Required:
  --dns-target       DNS target for Pi-hole local DNS entries (usually NAS_IP)
  --npm-email        NPM admin email
  --npm-password     NPM admin password

Optional:
  --domain           Base domain (example: yourdomain.com)
                     default: DOMAIN_NAME from .env
  --npm-subdomain    Host prefix used as CNAME target for all apps (default: npm)
  --npm-cert-id      NPM certificate id (default: 0)
  --npm-url          NPM API URL (default: http://127.0.0.1:81/api)
  --update-existing  Update existing NPM proxy hosts instead of skipping
  --apply            Execute changes (otherwise dry-run)
  --env-file         Use specific .env file
  -h, --help         Show this help

Notes:
- Includes common web UI services from this stack.
- Creates one A record for <npm-subdomain>.<domain> -> --dns-target.
- Creates CNAME records for app subdomains -> <npm-subdomain>.<domain>.
- Home Assistant forwards to NAS_IP:8123 (host-network service), using --dns-target as NAS_IP.
- App host prefixes can be customized in .env (SUBDOMAIN_* variables).
- Multi-level prefixes are supported, for example sonarr.download.
EOF
}

require_nonempty() {
  local var_name="$1"
  local var_value="$2"
  if [ -z "$var_value" ]; then
    echo "ERROR: missing required value: $var_name"
    usage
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

validate_host_prefix() {
  local var_name="$1"
  local value="$2"
  if ! is_valid_host_prefix "$value"; then
    echo "ERROR: invalid host prefix in $var_name='$value'"
    echo "       Allowed: lowercase letters, numbers, hyphen, and dot separators"
    echo "       Example valid values: sonarr, sonarr-download, sonarr.download"
    exit 1
  fi
}

validate_unique_subdomains() {
  local values=("$@")
  local seen="|"
  local value
  for value in "${values[@]}"; do
    if [[ "$seen" == *"|$value|"* ]]; then
      echo "ERROR: duplicate host prefix detected: '$value'"
      echo "       Each SUBDOMAIN_* value must be unique to avoid DNS/NPM host collisions"
      exit 1
    fi
    seen+="$value|"
  done
}

while [ $# -gt 0 ]; do
  case "$1" in
    --domain)
      DOMAIN="${2:-}"
      shift 2
      ;;
    --dns-target)
      DNS_TARGET="${2:-}"
      shift 2
      ;;
    --npm-email)
      NPM_EMAIL="${2:-}"
      shift 2
      ;;
    --npm-password)
      NPM_PASSWORD="${2:-}"
      shift 2
      ;;
    --npm-subdomain)
      NPM_SUBDOMAIN="${2:-}"
      shift 2
      ;;
    --npm-cert-id)
      NPM_CERT_ID="${2:-}"
      shift 2
      ;;
    --npm-url)
      NPM_URL="${2:-}"
      shift 2
      ;;
    --update-existing)
      UPDATE_EXISTING=true
      shift
      ;;
    --apply)
      APPLY=true
      shift
      ;;
    --env-file)
      ENV_FILE="${2:-}"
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

if [ ! -x "$SINGLE_HELPER" ]; then
  echo "ERROR: helper script not found or not executable: $SINGLE_HELPER"
  exit 1
fi

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
fi

if [ -z "$DOMAIN" ]; then
  DOMAIN="${DOMAIN_NAME:-}"
fi

if [ -z "$NPM_SUBDOMAIN" ]; then
  NPM_SUBDOMAIN="${SUBDOMAIN_NPM:-npm}"
fi

SUBDOMAIN_PIHOLE="${SUBDOMAIN_PIHOLE:-pihole}"
SUBDOMAIN_JELLYFIN="${SUBDOMAIN_JELLYFIN:-jellyfin}"
SUBDOMAIN_SONARR="${SUBDOMAIN_SONARR:-sonarr}"
SUBDOMAIN_RADARR="${SUBDOMAIN_RADARR:-radarr}"
SUBDOMAIN_PROWLARR="${SUBDOMAIN_PROWLARR:-prowlarr}"
SUBDOMAIN_QBITTORRENT="${SUBDOMAIN_QBITTORRENT:-qbittorrent}"
SUBDOMAIN_SABNZBD="${SUBDOMAIN_SABNZBD:-sabnzbd}"
SUBDOMAIN_OVERSEERR="${SUBDOMAIN_OVERSEERR:-overseerr}"
SUBDOMAIN_BAZARR="${SUBDOMAIN_BAZARR:-bazarr}"
SUBDOMAIN_IMMICH="${SUBDOMAIN_IMMICH:-immich}"
SUBDOMAIN_HOMEPAGE="${SUBDOMAIN_HOMEPAGE:-homepage}"
SUBDOMAIN_PORTAINER="${SUBDOMAIN_PORTAINER:-portainer}"
SUBDOMAIN_DUPLICATI="${SUBDOMAIN_DUPLICATI:-duplicati}"
SUBDOMAIN_UPTIME="${SUBDOMAIN_UPTIME:-uptime}"
SUBDOMAIN_HOMEASSISTANT="${SUBDOMAIN_HOMEASSISTANT:-ha}"

require_nonempty "--domain" "$DOMAIN"
require_nonempty "--dns-target" "$DNS_TARGET"
require_nonempty "--npm-subdomain" "$NPM_SUBDOMAIN"
require_nonempty "--npm-email" "$NPM_EMAIL"
require_nonempty "--npm-password" "$NPM_PASSWORD"

if ! is_valid_domain "$DOMAIN"; then
  echo "ERROR: invalid domain '$DOMAIN'"
  echo "       Use a base domain like example.com (no protocol, no path)"
  exit 1
fi

validate_host_prefix "NPM_SUBDOMAIN" "$NPM_SUBDOMAIN"
validate_host_prefix "SUBDOMAIN_PIHOLE" "$SUBDOMAIN_PIHOLE"
validate_host_prefix "SUBDOMAIN_JELLYFIN" "$SUBDOMAIN_JELLYFIN"
validate_host_prefix "SUBDOMAIN_SONARR" "$SUBDOMAIN_SONARR"
validate_host_prefix "SUBDOMAIN_RADARR" "$SUBDOMAIN_RADARR"
validate_host_prefix "SUBDOMAIN_PROWLARR" "$SUBDOMAIN_PROWLARR"
validate_host_prefix "SUBDOMAIN_QBITTORRENT" "$SUBDOMAIN_QBITTORRENT"
validate_host_prefix "SUBDOMAIN_SABNZBD" "$SUBDOMAIN_SABNZBD"
validate_host_prefix "SUBDOMAIN_OVERSEERR" "$SUBDOMAIN_OVERSEERR"
validate_host_prefix "SUBDOMAIN_BAZARR" "$SUBDOMAIN_BAZARR"
validate_host_prefix "SUBDOMAIN_IMMICH" "$SUBDOMAIN_IMMICH"
validate_host_prefix "SUBDOMAIN_HOMEPAGE" "$SUBDOMAIN_HOMEPAGE"
validate_host_prefix "SUBDOMAIN_PORTAINER" "$SUBDOMAIN_PORTAINER"
validate_host_prefix "SUBDOMAIN_DUPLICATI" "$SUBDOMAIN_DUPLICATI"
validate_host_prefix "SUBDOMAIN_UPTIME" "$SUBDOMAIN_UPTIME"
validate_host_prefix "SUBDOMAIN_HOMEASSISTANT" "$SUBDOMAIN_HOMEASSISTANT"

validate_unique_subdomains \
  "$NPM_SUBDOMAIN" \
  "$SUBDOMAIN_PIHOLE" \
  "$SUBDOMAIN_JELLYFIN" \
  "$SUBDOMAIN_SONARR" \
  "$SUBDOMAIN_RADARR" \
  "$SUBDOMAIN_PROWLARR" \
  "$SUBDOMAIN_QBITTORRENT" \
  "$SUBDOMAIN_SABNZBD" \
  "$SUBDOMAIN_OVERSEERR" \
  "$SUBDOMAIN_BAZARR" \
  "$SUBDOMAIN_IMMICH" \
  "$SUBDOMAIN_HOMEPAGE" \
  "$SUBDOMAIN_PORTAINER" \
  "$SUBDOMAIN_DUPLICATI" \
  "$SUBDOMAIN_UPTIME" \
  "$SUBDOMAIN_HOMEASSISTANT"

if ! [[ "$NPM_CERT_ID" =~ ^[0-9]+$ ]]; then
  echo "ERROR: --npm-cert-id must be numeric"
  exit 1
fi

NPM_FQDN="${NPM_SUBDOMAIN}.${DOMAIN}"

SERVICE_MAP=(
  "${NPM_SUBDOMAIN}|npm|81"
  "${SUBDOMAIN_PIHOLE}|pihole|80"
  "${SUBDOMAIN_JELLYFIN}|jellyfin|8096"
  "${SUBDOMAIN_SONARR}|gluetun|8989"
  "${SUBDOMAIN_RADARR}|gluetun|7878"
  "${SUBDOMAIN_PROWLARR}|gluetun|9696"
  "${SUBDOMAIN_QBITTORRENT}|gluetun|8085"
  "${SUBDOMAIN_SABNZBD}|gluetun|8080"
  "${SUBDOMAIN_OVERSEERR}|seerr|5055"
  "${SUBDOMAIN_BAZARR}|bazarr|6767"
  "${SUBDOMAIN_IMMICH}|immich-server|2283"
  "${SUBDOMAIN_HOMEPAGE}|homepage|3000"
  "${SUBDOMAIN_PORTAINER}|portainer|9000"
  "${SUBDOMAIN_DUPLICATI}|duplicati|8200"
  "${SUBDOMAIN_UPTIME}|uptime-kuma|3001"
  "${SUBDOMAIN_HOMEASSISTANT}|NAS_IP|8123"
)

echo "=== Bulk Proxy + DNS Setup ==="
echo "Domain      : $DOMAIN"
echo "DNS target  : $DNS_TARGET"
echo "NPM cert id : $NPM_CERT_ID"
echo "NPM URL     : $NPM_URL"
echo "Apply mode  : $APPLY"
echo "Update existing hosts: $UPDATE_EXISTING"
echo "NPM DNS A   : $NPM_FQDN -> $DNS_TARGET"
echo "App DNS CNAME target: $NPM_FQDN"
echo "Included    : ${#SERVICE_MAP[@]} services"

for mapping in "${SERVICE_MAP[@]}"; do
  IFS='|' read -r subdomain forward_host forward_port <<< "$mapping"

  if [ "$forward_host" = "NAS_IP" ]; then
    forward_host="$DNS_TARGET"
  fi

  echo ""
  echo "--- ${subdomain}.${DOMAIN} -> ${forward_host}:${forward_port} ---"

  CMD=(
    bash "$SINGLE_HELPER"
    --domain "$DOMAIN"
    --subdomain "$subdomain"
    --forward-host "$forward_host"
    --forward-port "$forward_port"
    --npm-email "$NPM_EMAIL"
    --npm-password "$NPM_PASSWORD"
    --npm-cert-id "$NPM_CERT_ID"
    --npm-url "$NPM_URL"
    --forward-scheme http
  )

  if [ "$subdomain" = "$NPM_SUBDOMAIN" ]; then
    CMD+=(
      --dns-mode a
      --dns-target "$DNS_TARGET"
    )
  else
    CMD+=(
      --dns-mode cname
      --dns-cname-target "$NPM_FQDN"
    )
  fi

  if [ "$subdomain" = "$SUBDOMAIN_HOMEASSISTANT" ]; then
    CMD+=(--websockets true)
  else
    CMD+=(--websockets false)
  fi

  if [ "$APPLY" = true ]; then
    CMD+=(--apply)
  fi

  if [ "$UPDATE_EXISTING" = true ]; then
    CMD+=(--update-existing)
  fi

  "${CMD[@]}"
done

echo ""
if [ "$APPLY" = true ]; then
  echo "Bulk setup complete."
else
  echo "Dry run complete. Re-run with --apply to make changes."
fi