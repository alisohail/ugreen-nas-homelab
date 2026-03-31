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
NPM_SUBDOMAIN="npm"
UPDATE_EXISTING=false

usage() {
  cat <<'EOF'
Create all standard Pi-hole local DNS entries and NPM proxy hosts for this stack.

This helper uses scripts/ops/add-proxy-dns-host.sh for each service.
Default mode is dry-run (no changes).

Usage:
  bash scripts/ops/add-all-proxy-dns-hosts.sh \
    --domain yourdomain.com \
    --dns-target 192.168.68.10 \
    --npm-subdomain npm \
    --npm-email admin@example.com \
    --npm-password 'your-password' \
    --npm-cert-id 1 \
    --apply

Required:
  --domain           Base domain (example: yourdomain.com)
  --dns-target       DNS target for Pi-hole local DNS entries (usually NAS_IP)
  --npm-email        NPM admin email
  --npm-password     NPM admin password

Optional:
  --npm-subdomain    Subdomain used as CNAME target for all apps (default: npm)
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

require_nonempty "--domain" "$DOMAIN"
require_nonempty "--dns-target" "$DNS_TARGET"
require_nonempty "--npm-subdomain" "$NPM_SUBDOMAIN"
require_nonempty "--npm-email" "$NPM_EMAIL"
require_nonempty "--npm-password" "$NPM_PASSWORD"

if ! [[ "$NPM_CERT_ID" =~ ^[0-9]+$ ]]; then
  echo "ERROR: --npm-cert-id must be numeric"
  exit 1
fi

NPM_FQDN="${NPM_SUBDOMAIN}.${DOMAIN}"

SERVICE_MAP=(
  "${NPM_SUBDOMAIN}|npm|81"
  "pihole|pihole|80"
  "jellyfin|jellyfin|8096"
  "sonarr|gluetun|8989"
  "radarr|gluetun|7878"
  "prowlarr|gluetun|9696"
  "qbittorrent|gluetun|8085"
  "sabnzbd|gluetun|8080"
  "overseerr|seerr|5055"
  "bazarr|bazarr|6767"
  "immich|immich-server|2283"
  "homepage|homepage|3000"
  "portainer|portainer|9000"
  "duplicati|duplicati|8200"
  "uptime|uptime-kuma|3001"
  "ha|NAS_IP|8123"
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

  if [ "$subdomain" = "ha" ]; then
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