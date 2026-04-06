#!/bin/bash
# Create or update NPM proxy hosts for all stack services.
# Authenticates once and reuses the token across all hosts.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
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
Create or update NPM proxy hosts for all stack services.

Default mode is dry-run (no changes made). Pass --apply to execute.

Usage:
  bash scripts/ops/add-all-proxy-dns-hosts.sh \
    --dns-target 192.168.68.10 \
    --npm-email admin@example.com \
    --npm-password 'your-password' \
    --npm-cert-id 1 \
    --apply

Required:
  --dns-target       NAS IP address (used for the Home Assistant proxy host)
  --npm-email        NPM admin email
  --npm-password     NPM admin password

Optional:
  --domain           Base domain (default: DOMAIN_NAME from .env)
  --npm-subdomain    NPM host prefix in your domain (default: SUBDOMAIN_NPM or npm)
  --npm-cert-id      NPM certificate id (default: 0 = no SSL)
  --npm-url          NPM API URL (default: http://127.0.0.1:81/api)
  --update-existing  Update existing proxy hosts instead of skipping them
  --apply            Execute changes (default: dry-run)
  --env-file         Path to .env file
  -h, --help         Show this help

Notes:
- Authenticates to NPM once and reuses the session for all hosts.
- Fetches existing proxy hosts once and checks against them in memory.
- Pi-hole DNS records are not modified; use scripts/ops/pihole-dns-setup.sh for that.
- Home Assistant is forwarded to NAS_IP:8123 (host-network service).
- App host prefixes are read from SUBDOMAIN_* in .env.
- Multi-level prefixes are supported (e.g. SUBDOMAIN_SONARR=sonarr.download).
EOF
}

# ── Helpers ───────────────────────────────────────────────────────────────────

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: required command '$1' is not available"
    exit 1
  fi
}

require_nonempty() {
  if [ -z "$2" ]; then
    echo "ERROR: missing required value: $1"
    echo ""
    usage
    exit 1
  fi
}

is_valid_domain() {
  [[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]
}

is_valid_host_prefix() {
  [[ "$1" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$ ]]
}

validate_host_prefix() {
  local var_name="$1" value="$2"
  if ! is_valid_host_prefix "$value"; then
    echo "ERROR: invalid host prefix in $var_name='$value'"
    echo "       Allowed: lowercase letters, numbers, hyphen, dot"
    echo "       Valid examples: sonarr  sonarr-hd  sonarr.download"
    exit 1
  fi
}

validate_unique_subdomains() {
  local seen="|"
  for value in "$@"; do
    if [[ "$seen" == *"|$value|"* ]]; then
      echo "ERROR: duplicate host prefix detected: '$value'"
      echo "       Each SUBDOMAIN_* value must be unique to avoid DNS/NPM host collisions"
      exit 1
    fi
    seen+="$value|"
  done
}

# ── NPM functions ─────────────────────────────────────────────────────────────

npm_auth() {
  local response http_code body token

  response=$(curl -sS -X POST "$NPM_URL/tokens" \
    -H 'Content-Type: application/json' \
    -d "$(jq -nc --arg identity "$NPM_EMAIL" --arg secret "$NPM_PASSWORD" \
          '{identity:$identity,secret:$secret}')" \
    -w '\n%{http_code}')

  http_code=$(printf '%s' "$response" | tail -n1)
  body=$(printf '%s' "$response" | sed '$d')

  if ! [[ "$http_code" =~ ^2[0-9][0-9]$ ]]; then
    echo "ERROR: NPM authentication failed (HTTP $http_code)."
    [ -n "$body" ] && echo "       Response: $body"
    echo "       Check --npm-email / --npm-password / --npm-url"
    exit 1
  fi

  token=$(printf '%s' "$body" | jq -r '.token // empty')
  if [ -z "$token" ]; then
    echo "ERROR: NPM returned no token. Check credentials."
    exit 1
  fi

  printf '%s' "$token"
}

# npm_upsert_host subdomain forward_host forward_port websockets
# Uses globals: NPM_URL NPM_TOKEN NPM_CERT_ID DOMAIN UPDATE_EXISTING ALL_HOSTS_JSON
npm_upsert_host() {
  local subdomain="$1"
  local forward_host="$2"
  local forward_port="$3"
  local websockets="$4"
  local full_host="${subdomain}.${DOMAIN}"

  local force_ssl="true"
  [ "$NPM_CERT_ID" = "0" ] && force_ssl="false"

  local existing_id
  existing_id=$(printf '%s' "$ALL_HOSTS_JSON" \
    | jq -r --arg host "$full_host" \
        '.[] | select((.domain_names // []) | index($host)) | .id' \
    | head -n1)

  if [ -n "$existing_id" ] && [ "$existing_id" != "null" ]; then
    if [ "$UPDATE_EXISTING" = true ]; then
      local payload
      payload=$(jq -nc \
        --arg     domain  "$full_host" \
        --arg     fhost   "$forward_host" \
        --argjson fport   "$forward_port" \
        --argjson cert    "$NPM_CERT_ID" \
        --argjson fssl    "$force_ssl" \
        --argjson ws      "$websockets" \
        '{
          domain_names: [$domain],
          forward_scheme: "http",
          forward_host: $fhost,
          forward_port: $fport,
          access_list_id: 0,
          certificate_id: $cert,
          ssl_forced: $fssl,
          caching_enabled: false,
          block_exploits: false,
          allow_websocket_upgrade: $ws,
          http2_support: true,
          hsts_enabled: false,
          hsts_subdomains: false
        }')

      local resp http_code body
      resp=$(curl -sS -X PUT "$NPM_URL/nginx/proxy-hosts/$existing_id" \
        -H "Authorization: Bearer $NPM_TOKEN" \
        -H 'Content-Type: application/json' \
        -d "$payload" \
        -w '\n%{http_code}')
      http_code=$(printf '%s' "$resp" | tail -n1)
      body=$(printf '%s' "$resp" | sed '$d')

      if ! [[ "$http_code" =~ ^2[0-9][0-9]$ ]]; then
        echo "  [error]   $full_host (HTTP $http_code)"
        [ -n "$body" ] && echo "            $body"
      else
        echo "  [updated] $full_host (id=$existing_id)"
      fi
    else
      echo "  [exists]  $full_host (id=$existing_id) — skipped (add --update-existing to overwrite)"
    fi
    return
  fi

  # Create new host
  local payload
  payload=$(jq -nc \
    --arg     domain  "$full_host" \
    --arg     fhost   "$forward_host" \
    --argjson fport   "$forward_port" \
    --argjson cert    "$NPM_CERT_ID" \
    --argjson fssl    "$force_ssl" \
    --argjson ws      "$websockets" \
    '{
      domain_names: [$domain],
      forward_scheme: "http",
      forward_host: $fhost,
      forward_port: $fport,
      access_list_id: 0,
      certificate_id: $cert,
      ssl_forced: $fssl,
      caching_enabled: false,
      block_exploits: false,
      allow_websocket_upgrade: $ws,
      http2_support: true,
      hsts_enabled: false,
      hsts_subdomains: false
    }')

  local resp http_code body
  resp=$(curl -sS -X POST "$NPM_URL/nginx/proxy-hosts" \
    -H "Authorization: Bearer $NPM_TOKEN" \
    -H 'Content-Type: application/json' \
    -d "$payload" \
    -w '\n%{http_code}')
  http_code=$(printf '%s' "$resp" | tail -n1)
  body=$(printf '%s' "$resp" | sed '$d')

  if ! [[ "$http_code" =~ ^2[0-9][0-9]$ ]]; then
    echo "  [error]   $full_host (HTTP $http_code)"
    [ -n "$body" ] && echo "            $body"
  else
    local new_id
    new_id=$(printf '%s' "$body" | jq -r '.id // "?"')
    echo "  [created] $full_host -> $forward_host:$forward_port (id=$new_id)"
  fi
}

# ── Argument parsing ──────────────────────────────────────────────────────────

while [ $# -gt 0 ]; do
  case "$1" in
    --domain)        DOMAIN="${2:-}";       shift 2 ;;
    --dns-target)    DNS_TARGET="${2:-}";   shift 2 ;;
    --npm-email)     NPM_EMAIL="${2:-}";    shift 2 ;;
    --npm-password)  NPM_PASSWORD="${2:-}"; shift 2 ;;
    --npm-subdomain) NPM_SUBDOMAIN="${2:-}";shift 2 ;;
    --npm-cert-id)   NPM_CERT_ID="${2:-}";  shift 2 ;;
    --npm-url)       NPM_URL="${2:-}";      shift 2 ;;
    --env-file)      ENV_FILE="${2:-}";     shift 2 ;;
    --update-existing) UPDATE_EXISTING=true; shift ;;
    --apply)           APPLY=true;          shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "ERROR: unknown argument '$1'"
      usage
      exit 1
      ;;
  esac
done

# ── Load .env ─────────────────────────────────────────────────────────────────

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
fi

# ── Apply .env defaults ───────────────────────────────────────────────────────

[ -z "$DOMAIN" ]       && DOMAIN="${DOMAIN_NAME:-}"
[ -z "$NPM_SUBDOMAIN" ] && NPM_SUBDOMAIN="${SUBDOMAIN_NPM:-npm}"

SUBDOMAIN_PIHOLE="${SUBDOMAIN_PIHOLE:-pihole}"
SUBDOMAIN_JELLYFIN="${SUBDOMAIN_JELLYFIN:-jellyfin}"
SUBDOMAIN_SONARR="${SUBDOMAIN_SONARR:-sonarr.download}"
SUBDOMAIN_RADARR="${SUBDOMAIN_RADARR:-radarr.download}"
SUBDOMAIN_PROWLARR="${SUBDOMAIN_PROWLARR:-prowlarr.download}"
SUBDOMAIN_QBITTORRENT="${SUBDOMAIN_QBITTORRENT:-qbittorrent.download}"
SUBDOMAIN_QBITRR="${SUBDOMAIN_QBITRR:-qbitrr.download}"
SUBDOMAIN_SABNZBD="${SUBDOMAIN_SABNZBD:-sabnzbd.download}"
SUBDOMAIN_OVERSEERR="${SUBDOMAIN_OVERSEERR:-overseerr}"
SUBDOMAIN_BAZARR="${SUBDOMAIN_BAZARR:-bazarr.download}"
SUBDOMAIN_IMMICH="${SUBDOMAIN_IMMICH:-immich}"
SUBDOMAIN_PORTAINER="${SUBDOMAIN_PORTAINER:-portainer}"
SUBDOMAIN_DUPLICATI="${SUBDOMAIN_DUPLICATI:-duplicati}"
SUBDOMAIN_UPTIME="${SUBDOMAIN_UPTIME:-uptime}"
SUBDOMAIN_HOMEASSISTANT="${SUBDOMAIN_HOMEASSISTANT:-ha}"

# ── Validate ──────────────────────────────────────────────────────────────────

require_command curl
require_command jq
require_command docker

require_nonempty "--dns-target"    "$DNS_TARGET"
require_nonempty "--npm-email"     "$NPM_EMAIL"
require_nonempty "--npm-password"  "$NPM_PASSWORD"
require_nonempty "--domain (or DOMAIN_NAME in .env)" "$DOMAIN"

if ! is_valid_domain "$DOMAIN"; then
  echo "ERROR: invalid domain '$DOMAIN' — use a base domain like example.com"
  exit 1
fi

validate_host_prefix "NPM_SUBDOMAIN"          "$NPM_SUBDOMAIN"
validate_host_prefix "SUBDOMAIN_PIHOLE"        "$SUBDOMAIN_PIHOLE"
validate_host_prefix "SUBDOMAIN_JELLYFIN"      "$SUBDOMAIN_JELLYFIN"
validate_host_prefix "SUBDOMAIN_SONARR"        "$SUBDOMAIN_SONARR"
validate_host_prefix "SUBDOMAIN_RADARR"        "$SUBDOMAIN_RADARR"
validate_host_prefix "SUBDOMAIN_PROWLARR"      "$SUBDOMAIN_PROWLARR"
validate_host_prefix "SUBDOMAIN_QBITTORRENT"   "$SUBDOMAIN_QBITTORRENT"
validate_host_prefix "SUBDOMAIN_QBITRR"        "$SUBDOMAIN_QBITRR"
validate_host_prefix "SUBDOMAIN_SABNZBD"       "$SUBDOMAIN_SABNZBD"
validate_host_prefix "SUBDOMAIN_OVERSEERR"     "$SUBDOMAIN_OVERSEERR"
validate_host_prefix "SUBDOMAIN_BAZARR"        "$SUBDOMAIN_BAZARR"
validate_host_prefix "SUBDOMAIN_IMMICH"        "$SUBDOMAIN_IMMICH"
validate_host_prefix "SUBDOMAIN_PORTAINER"     "$SUBDOMAIN_PORTAINER"
validate_host_prefix "SUBDOMAIN_DUPLICATI"     "$SUBDOMAIN_DUPLICATI"
validate_host_prefix "SUBDOMAIN_UPTIME"        "$SUBDOMAIN_UPTIME"
validate_host_prefix "SUBDOMAIN_HOMEASSISTANT" "$SUBDOMAIN_HOMEASSISTANT"

validate_unique_subdomains \
  "$NPM_SUBDOMAIN" \
  "$SUBDOMAIN_PIHOLE" \
  "$SUBDOMAIN_JELLYFIN" \
  "$SUBDOMAIN_SONARR" \
  "$SUBDOMAIN_RADARR" \
  "$SUBDOMAIN_PROWLARR" \
  "$SUBDOMAIN_QBITTORRENT" \
  "$SUBDOMAIN_QBITRR" \
  "$SUBDOMAIN_SABNZBD" \
  "$SUBDOMAIN_OVERSEERR" \
  "$SUBDOMAIN_BAZARR" \
  "$SUBDOMAIN_IMMICH" \
  "$SUBDOMAIN_PORTAINER" \
  "$SUBDOMAIN_DUPLICATI" \
  "$SUBDOMAIN_UPTIME" \
  "$SUBDOMAIN_HOMEASSISTANT"

if ! [[ "$NPM_CERT_ID" =~ ^[0-9]+$ ]]; then
  echo "ERROR: --npm-cert-id must be a number"
  exit 1
fi

# ── Service map: subdomain|forward_host|forward_port ─────────────────────────

NPM_FQDN="${NPM_SUBDOMAIN}.${DOMAIN}"

SERVICE_MAP=(
  "${NPM_SUBDOMAIN}|npm|81"
  "${SUBDOMAIN_PIHOLE}|pihole|80"
  "${SUBDOMAIN_JELLYFIN}|jellyfin|8096"
  "${SUBDOMAIN_SONARR}|gluetun|8989"
  "${SUBDOMAIN_RADARR}|gluetun|7878"
  "${SUBDOMAIN_PROWLARR}|gluetun|9696"
  "${SUBDOMAIN_QBITTORRENT}|gluetun|8085"
  "${SUBDOMAIN_QBITRR}|gluetun|6969"
  "${SUBDOMAIN_SABNZBD}|gluetun|8080"
  "${SUBDOMAIN_OVERSEERR}|seerr|5055"
  "${SUBDOMAIN_BAZARR}|bazarr|6767"
  "${SUBDOMAIN_IMMICH}|immich-server|2283"
  "${SUBDOMAIN_PORTAINER}|portainer|9000"
  "${SUBDOMAIN_DUPLICATI}|duplicati|8200"
  "${SUBDOMAIN_UPTIME}|uptime-kuma|3001"
  "${SUBDOMAIN_HOMEASSISTANT}|NAS_IP|8123"
)

# ── Summary ───────────────────────────────────────────────────────────────────

echo "=== NPM Proxy Host Setup ==="
echo "Domain          : $DOMAIN"
echo "NAS IP          : $DNS_TARGET"
echo "NPM cert id     : $NPM_CERT_ID"
echo "NPM URL         : $NPM_URL"
echo "NPM hostname    : $NPM_FQDN"
echo "Apply mode      : $APPLY"
echo "Update existing : $UPDATE_EXISTING"
echo "Services        : ${#SERVICE_MAP[@]}"
echo ""

# ── Dry run ───────────────────────────────────────────────────────────────────

if [ "$APPLY" = false ]; then
  echo "--- DRY RUN (pass --apply to make changes) ---"
  echo ""
  for mapping in "${SERVICE_MAP[@]}"; do
    IFS='|' read -r subdomain forward_host forward_port <<< "$mapping"
    [ "$forward_host" = "NAS_IP" ] && forward_host="$DNS_TARGET"
    echo "  ${subdomain}.${DOMAIN}  ->  $forward_host:$forward_port"
  done
  echo ""
  echo "Re-run with --apply to create/update these proxy hosts in NPM."
  exit 0
fi

# ── Check NPM container ───────────────────────────────────────────────────────

if ! docker ps --format '{{.Names}}' | grep -Fxq npm; then
  echo "ERROR: npm container is not running"
  exit 1
fi

# ── Authenticate (once) ───────────────────────────────────────────────────────

echo "Authenticating to NPM..."
NPM_TOKEN=$(npm_auth)
echo "  [ok] Authenticated"
echo ""

# ── Fetch existing hosts (once) ───────────────────────────────────────────────

echo "Fetching existing proxy hosts..."
ALL_HOSTS_JSON=$(curl -fsS "$NPM_URL/nginx/proxy-hosts" \
  -H "Authorization: Bearer $NPM_TOKEN")
echo "  [ok] $(printf '%s' "$ALL_HOSTS_JSON" | jq 'length') hosts found"
echo ""

# ── Process each service ──────────────────────────────────────────────────────

echo "Processing services..."
for mapping in "${SERVICE_MAP[@]}"; do
  IFS='|' read -r subdomain forward_host forward_port <<< "$mapping"
  [ "$forward_host" = "NAS_IP" ] && forward_host="$DNS_TARGET"

  ws="false"
  [ "$subdomain" = "$SUBDOMAIN_HOMEASSISTANT" ] && ws="true"
  [ "$subdomain" = "$SUBDOMAIN_DUPLICATI" ] && ws="true"
  [ "$subdomain" = "$SUBDOMAIN_JELLYFIN" ] && ws="true"
  [ "$subdomain" = "$SUBDOMAIN_IMMICH" ] && ws="true"

  npm_upsert_host "$subdomain" "$forward_host" "$forward_port" "$ws"
done

echo ""
echo "Done."
