#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

APPLY=false
DOMAIN=""
SUBDOMAIN=""
DNS_TARGET=""
DNS_MODE="a"
DNS_CNAME_TARGET=""
FORWARD_HOST=""
FORWARD_PORT=""
FORWARD_SCHEME="http"
NPM_URL="http://127.0.0.1:81/api"
NPM_EMAIL=""
NPM_PASSWORD=""
NPM_CERT_ID="0"
FORCE_SSL=true
WEBSOCKETS=false
BLOCK_EXPLOITS=false
HTTP2=true
UPDATE_EXISTING=false

usage() {
  cat <<'EOF'
Create one Pi-hole local DNS entry and one NPM proxy host for a service domain.

Default mode is dry-run (prints what would happen).

Usage:
  bash scripts/ops/add-proxy-dns-host.sh \
    --subdomain qbittorrent \
    --dns-mode cname \
    --dns-cname-target npm.domain.com \
    --dns-target 192.168.68.10 \
    --forward-host gluetun \
    --forward-port 8085 \
    --npm-email admin@example.com \
    --npm-password 'your-password' \
    --npm-cert-id 1 \
    --apply

Required:
  --subdomain        Host prefix only (example: qbittorrent or qbittorrent.download)
  --forward-host     NPM upstream host (example: gluetun)
  --forward-port     NPM upstream port (example: 8085)
  --npm-email        NPM admin email
  --npm-password     NPM admin password

Optional:
  --domain           Base domain (example: domain.com)
                     default: DOMAIN_NAME from .env
  --dns-mode         a or cname (default: a)
  --dns-target       Required for --dns-mode a (usually NAS_IP)
  --dns-cname-target Required for --dns-mode cname (example: npm.domain.com)
  --forward-scheme   http or https (default: http)
  --npm-url          NPM API URL (default: http://127.0.0.1:81/api)
  --npm-cert-id      NPM certificate id (0 means no SSL, default: 0)
  --force-ssl        true/false (default: true)
  --websockets       true/false (default: false)
  --block-exploits   true/false (default: false)
  --http2            true/false (default: true)
  --update-existing  Update existing NPM proxy host instead of skipping it
  --apply            Execute changes (otherwise dry-run)
  --env-file         Use a specific .env file
  -h, --help         Show this help

Notes:
- This script updates Pi-hole local DNS using pihole CLI inside container 'pihole'.
- This script creates NPM proxy hosts through NPM API on container 'npm'.
- Existing proxy hosts are skipped unless you pass --update-existing.
EOF
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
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

is_bool() {
  case "$1" in
    true|false) return 0 ;;
    *) return 1 ;;
  esac
}

is_valid_domain() {
  local value="$1"
  [[ "$value" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]
}

is_valid_host_prefix() {
  local value="$1"
  [[ "$value" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$ ]]
}

while [ $# -gt 0 ]; do
  case "$1" in
    --domain)
      DOMAIN="${2:-}"
      shift 2
      ;;
    --subdomain)
      SUBDOMAIN="${2:-}"
      shift 2
      ;;
    --dns-target)
      DNS_TARGET="${2:-}"
      shift 2
      ;;
    --dns-mode)
      DNS_MODE="${2:-}"
      shift 2
      ;;
    --dns-cname-target)
      DNS_CNAME_TARGET="${2:-}"
      shift 2
      ;;
    --forward-host)
      FORWARD_HOST="${2:-}"
      shift 2
      ;;
    --forward-port)
      FORWARD_PORT="${2:-}"
      shift 2
      ;;
    --forward-scheme)
      FORWARD_SCHEME="${2:-}"
      shift 2
      ;;
    --npm-url)
      NPM_URL="${2:-}"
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
    --npm-cert-id)
      NPM_CERT_ID="${2:-}"
      shift 2
      ;;
    --force-ssl)
      FORCE_SSL="${2:-}"
      shift 2
      ;;
    --websockets)
      WEBSOCKETS="${2:-}"
      shift 2
      ;;
    --block-exploits)
      BLOCK_EXPLOITS="${2:-}"
      shift 2
      ;;
    --http2)
      HTTP2="${2:-}"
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

require_command docker
require_command curl
require_command jq

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
fi

if [ -z "$DOMAIN" ]; then
  DOMAIN="${DOMAIN_NAME:-}"
fi

require_nonempty "--domain" "$DOMAIN"
require_nonempty "--subdomain" "$SUBDOMAIN"
require_nonempty "--forward-host" "$FORWARD_HOST"
require_nonempty "--forward-port" "$FORWARD_PORT"
require_nonempty "--npm-email" "$NPM_EMAIL"
require_nonempty "--npm-password" "$NPM_PASSWORD"

if ! is_valid_domain "$DOMAIN"; then
  echo "ERROR: invalid domain '$DOMAIN'"
  echo "       Use a base domain like example.com (no protocol, no path)"
  exit 1
fi

if ! is_valid_host_prefix "$SUBDOMAIN"; then
  echo "ERROR: invalid host prefix '$SUBDOMAIN'"
  echo "       Allowed: lowercase letters, numbers, hyphen, and dot separators"
  echo "       Example valid values: sonarr, sonarr-download, sonarr.download"
  exit 1
fi

case "$DNS_MODE" in
  a)
    require_nonempty "--dns-target" "$DNS_TARGET"
    ;;
  cname)
    require_nonempty "--dns-cname-target" "$DNS_CNAME_TARGET"
    if ! is_valid_domain "$DNS_CNAME_TARGET"; then
      echo "ERROR: invalid CNAME target '$DNS_CNAME_TARGET'"
      echo "       Use a hostname like npm.example.com"
      exit 1
    fi
    ;;
  *)
    echo "ERROR: --dns-mode must be a or cname"
    exit 1
    ;;
esac

if ! is_bool "$FORCE_SSL" || ! is_bool "$WEBSOCKETS" || ! is_bool "$BLOCK_EXPLOITS" || ! is_bool "$HTTP2"; then
  echo "ERROR: --force-ssl, --websockets, --block-exploits, and --http2 must be true or false"
  exit 1
fi

case "$FORWARD_SCHEME" in
  http|https) ;;
  *)
    echo "ERROR: --forward-scheme must be http or https"
    exit 1
    ;;
esac

if ! [[ "$FORWARD_PORT" =~ ^[0-9]+$ ]]; then
  echo "ERROR: --forward-port must be numeric"
  exit 1
fi

if ! [[ "$NPM_CERT_ID" =~ ^[0-9]+$ ]]; then
  echo "ERROR: --npm-cert-id must be numeric"
  exit 1
fi

FULL_HOST="${SUBDOMAIN}.${DOMAIN}"

if ! docker ps --format '{{.Names}}' | grep -Fxq pihole; then
  echo "ERROR: pihole container is not running"
  exit 1
fi

if ! docker ps --format '{{.Names}}' | grep -Fxq npm; then
  echo "ERROR: npm container is not running"
  exit 1
fi

PIHOLE_ADMIN_HELP="$(docker exec pihole sh -c 'pihole -a -h 2>&1 || true')"
DNS_BACKEND="file"
if printf '%s' "$PIHOLE_ADMIN_HELP" | grep -Eq 'addcustomdns|addcustomcname'; then
  DNS_BACKEND="legacy-cli"
fi

echo "=== Proxy + DNS Host Setup ==="
echo "Domain           : $FULL_HOST"
if [ "$DNS_MODE" = "a" ]; then
  echo "Pi-hole DNS (A)  : $FULL_HOST -> $DNS_TARGET"
else
  echo "Pi-hole DNS (CNAME): $FULL_HOST -> $DNS_CNAME_TARGET"
fi
echo "Pi-hole DNS backend: $DNS_BACKEND"
echo "NPM forward      : $FORWARD_SCHEME://$FORWARD_HOST:$FORWARD_PORT"
echo "NPM cert id      : $NPM_CERT_ID"
echo "NPM force ssl    : $FORCE_SSL"
echo "NPM websockets   : $WEBSOCKETS"
echo "NPM block exploit: $BLOCK_EXPLOITS"
echo "NPM http2        : $HTTP2"
echo "NPM update existing: $UPDATE_EXISTING"

if [ "$APPLY" != true ]; then
  echo ""
  echo "Dry run only. Re-run with --apply to make changes."
  exit 0
fi

echo ""
echo "[1/3] Updating Pi-hole local DNS..."
if [ "$DNS_BACKEND" = "legacy-cli" ]; then
  docker exec pihole pihole -a removecustomdns "$FULL_HOST" >/dev/null 2>&1 || true
  docker exec pihole pihole -a removecustomcname "$FULL_HOST" >/dev/null 2>&1 || true

  if [ "$DNS_MODE" = "a" ]; then
    docker exec pihole pihole -a addcustomdns "$FULL_HOST" "$DNS_TARGET" >/dev/null
    echo "Pi-hole DNS updated: $FULL_HOST -> $DNS_TARGET (A)"
  else
    docker exec pihole pihole -a addcustomcname "$FULL_HOST" "$DNS_CNAME_TARGET" >/dev/null
    echo "Pi-hole DNS updated: $FULL_HOST -> $DNS_CNAME_TARGET (CNAME)"
  fi
else
  # Pi-hole v6-compatible fallback: manage custom DNS files directly.
  FULL_HOST_SED="${FULL_HOST//./\\.}"
  if [ "$DNS_MODE" = "a" ]; then
    docker exec pihole sh -c "touch /etc/pihole/custom.list /etc/dnsmasq.d/05-pihole-custom-cname.conf"
    docker exec pihole sh -c "sed -i '/[[:space:]]$FULL_HOST_SED\$/d' /etc/pihole/custom.list"
    docker exec pihole sh -c "sed -i '/^cname=$FULL_HOST_SED,/d' /etc/dnsmasq.d/05-pihole-custom-cname.conf"
    docker exec pihole sh -c "printf '%s %s\\n' '$DNS_TARGET' '$FULL_HOST' >> /etc/pihole/custom.list"
    echo "Pi-hole DNS updated via file backend: $FULL_HOST -> $DNS_TARGET (A)"
  else
    docker exec pihole sh -c "touch /etc/pihole/custom.list /etc/dnsmasq.d/05-pihole-custom-cname.conf"
    docker exec pihole sh -c "sed -i '/[[:space:]]$FULL_HOST_SED\$/d' /etc/pihole/custom.list"
    docker exec pihole sh -c "sed -i '/^cname=$FULL_HOST_SED,/d' /etc/dnsmasq.d/05-pihole-custom-cname.conf"
    docker exec pihole sh -c "printf 'cname=%s,%s\\n' '$FULL_HOST' '$DNS_CNAME_TARGET' >> /etc/dnsmasq.d/05-pihole-custom-cname.conf"
    echo "Pi-hole DNS updated via file backend: $FULL_HOST -> $DNS_CNAME_TARGET (CNAME)"
  fi
fi

docker exec pihole sh -c 'pihole restartdns reload >/dev/null 2>&1 || pihole reloaddns >/dev/null 2>&1 || true'

echo "[2/3] Authenticating to NPM API..."
TOKEN_RESPONSE="$(curl -fsS -X POST "$NPM_URL/tokens" \
  -H 'Content-Type: application/json' \
  -d "$(jq -nc --arg identity "$NPM_EMAIL" --arg secret "$NPM_PASSWORD" '{identity:$identity,secret:$secret}')")"

NPM_TOKEN="$(printf '%s' "$TOKEN_RESPONSE" | jq -r '.token // empty')"
if [ -z "$NPM_TOKEN" ]; then
  echo "ERROR: failed to get NPM API token. Check --npm-email / --npm-password / --npm-url"
  exit 1
fi

echo "[3/3] Creating NPM proxy host if missing..."
HOSTS_RESPONSE="$(curl -fsS "$NPM_URL/nginx/proxy-hosts" -H "Authorization: Bearer $NPM_TOKEN")"
EXISTING_ID="$(printf '%s' "$HOSTS_RESPONSE" | jq -r --arg host "$FULL_HOST" '.[] | select((.domain_names // []) | index($host)) | .id' | head -n1)"

if [ -n "$EXISTING_ID" ] && [ "$EXISTING_ID" != "null" ]; then
  if [ "$UPDATE_EXISTING" = true ]; then
    UPDATE_PAYLOAD="$(jq -nc \
      --argjson id "$EXISTING_ID" \
      --arg domain "$FULL_HOST" \
      --arg scheme "$FORWARD_SCHEME" \
      --arg fhost "$FORWARD_HOST" \
      --argjson fport "$FORWARD_PORT" \
      --argjson cert "$NPM_CERT_ID" \
      --argjson force_ssl "$FORCE_SSL" \
      --argjson websockets "$WEBSOCKETS" \
      --argjson block_exploits "$BLOCK_EXPLOITS" \
      --argjson http2 "$HTTP2" \
      '{
          id: $id,
          domain_names: [$domain],
          forward_scheme: $scheme,
          forward_host: $fhost,
          forward_port: $fport,
          access_list_id: 0,
          certificate_id: $cert,
          ssl_forced: $force_ssl,
          caching_enabled: false,
          block_exploits: $block_exploits,
          allow_websocket_upgrade: $websockets,
          http2_support: $http2,
          hsts_enabled: false,
          hsts_subdomains: false,
          advanced_config: ""
       }')"

    curl -fsS -X PUT "$NPM_URL/nginx/proxy-hosts/$EXISTING_ID" \
      -H "Authorization: Bearer $NPM_TOKEN" \
      -H 'Content-Type: application/json' \
      -d "$UPDATE_PAYLOAD" >/dev/null

    echo "NPM proxy host updated: $FULL_HOST (id=$EXISTING_ID)"
    echo "Done."
    exit 0
  else
    echo "Proxy host already exists for $FULL_HOST (id=$EXISTING_ID). Leaving it unchanged."
    echo "Tip: re-run with --update-existing to force upstream/SSL/websocket settings."
    echo "Done."
    exit 0
  fi
fi

CREATE_PAYLOAD="$(jq -nc \
  --arg domain "$FULL_HOST" \
  --arg scheme "$FORWARD_SCHEME" \
  --arg fhost "$FORWARD_HOST" \
  --argjson fport "$FORWARD_PORT" \
  --argjson cert "$NPM_CERT_ID" \
  --argjson force_ssl "$FORCE_SSL" \
  --argjson websockets "$WEBSOCKETS" \
  --argjson block_exploits "$BLOCK_EXPLOITS" \
  --argjson http2 "$HTTP2" \
  '{
      domain_names: [$domain],
      forward_scheme: $scheme,
      forward_host: $fhost,
      forward_port: $fport,
      access_list_id: 0,
      certificate_id: $cert,
      ssl_forced: $force_ssl,
      caching_enabled: false,
      block_exploits: $block_exploits,
      allow_websocket_upgrade: $websockets,
      http2_support: $http2,
      hsts_enabled: false,
      hsts_subdomains: false
   }')"

curl -fsS -X POST "$NPM_URL/nginx/proxy-hosts" \
  -H "Authorization: Bearer $NPM_TOKEN" \
  -H 'Content-Type: application/json' \
  -d "$CREATE_PAYLOAD" >/dev/null

echo "NPM proxy host created: $FULL_HOST -> $FORWARD_SCHEME://$FORWARD_HOST:$FORWARD_PORT"
echo "Done."