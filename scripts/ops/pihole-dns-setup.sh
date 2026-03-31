#!/bin/bash
# Add Pi-hole DNS A and CNAME records for all stack services.
# Targets Pi-hole v6 REST API.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

APPLY=false
DOMAIN=""
NAS_IP=""
PIHOLE_URL=""
PIHOLE_PASSWORD=""
NPM_SUBDOMAIN=""

usage() {
  cat <<'EOF'
Add Pi-hole DNS A and CNAME records for all stack services.

Targets the Pi-hole v6 REST API. Default mode is dry-run (no changes made).

Usage:
  bash scripts/ops/pihole-dns-setup.sh \
    --nas-ip 192.168.68.100 \
    --pihole-password 'yourpassword' \
    --apply

Required:
  --nas-ip           NAS IP address (target for the base A record)
  --pihole-password  Pi-hole admin password

Optional:
  --domain           Base domain (default: DOMAIN_NAME from .env)
  --npm-subdomain    NPM host prefix (default: SUBDOMAIN_NPM or npm)
  --pihole-url       Pi-hole API base URL
                     (default: http://PIHOLE_MACVLAN_IP/api from .env)
  --env-file         Path to .env file
  --apply            Execute changes (default: dry-run)
  -h, --help         Show this help

DNS records created:
  A record:    <npm-subdomain>.<domain>   ->  <nas-ip>
  CNAME each:  <app>.<domain>             ->  <npm-subdomain>.<domain>

All app hostnames resolve via the single A record so only one IP needs to
change if your NAS IP ever moves. Traffic is proxied by NPM.

Pi-hole v6 note:
  This script uses the Pi-hole v6 REST API (/api/customdns, /api/customcname).
  It does NOT work with Pi-hole v5 or earlier.
EOF
}

require_nonempty() {
  local var_name="$1"
  local var_value="$2"
  if [ -z "$var_value" ]; then
    echo "ERROR: missing required value: $var_name"
    echo ""
    usage
    exit 1
  fi
}

check_deps() {
  local missing=0
  for cmd in curl jq; do
    if ! command -v "$cmd" &>/dev/null; then
      echo "ERROR: required tool not found: $cmd"
      missing=1
    fi
  done
  if [ "$missing" = "1" ]; then
    echo "       Install missing tools and retry."
    exit 1
  fi
}

pihole_auth() {
  local url="$1"
  local password="$2"

  local response
  response=$(curl -sS --max-time 10 -X POST "${url}/auth" \
    -H "Content-Type: application/json" \
    -d "{\"password\":$(echo -n "$password" | jq -Rs .)}") || {
    echo "ERROR: could not reach Pi-hole at ${url}"
    echo "       Check --pihole-url and that the Pi-hole container is running."
    exit 1
  }

  local sid
  sid=$(echo "$response" | jq -r '.session.sid // empty' 2>/dev/null)

  if [ -z "$sid" ]; then
    echo "ERROR: Pi-hole authentication failed."
    echo "       Response: $response"
    echo "       Check --pihole-password."
    exit 1
  fi

  echo "$sid"
}

get_existing_a_records() {
  local url="$1"
  local sid="$2"

  curl -sS --max-time 10 "${url}/customdns?sid=${sid}" \
    -H "Accept: application/json" \
  | jq -r '(.customdns // .) | if type == "array" then .[] else to_entries[].value[] end | "\(.domain)|\(.ip)"' \
    2>/dev/null || true
}

get_existing_cnames() {
  local url="$1"
  local sid="$2"

  curl -sS --max-time 10 "${url}/customcname?sid=${sid}" \
    -H "Accept: application/json" \
  | jq -r '(.customcname // .) | if type == "array" then .[] else to_entries[].value[] end | "\(.domain)|\(.target)"' \
    2>/dev/null || true
}

add_a_record() {
  local url="$1"
  local sid="$2"
  local domain="$3"
  local ip="$4"

  local response body http_code
  response=$(curl -sS --max-time 10 -w '\n%{http_code}' \
    -X POST "${url}/customdns?sid=${sid}" \
    -H "Content-Type: application/json" \
    -d "{\"domain\":\"${domain}\",\"ip\":\"${ip}\"}")

  http_code=$(echo "$response" | tail -1)
  body=$(echo "$response" | head -n -1)

  local success_count error_msg
  success_count=$(echo "$body" | jq -r '.processed.success | length' 2>/dev/null || echo "0")
  error_msg=$(echo "$body" | jq -r '.processed.errors[0].error // empty' 2>/dev/null || true)

  if [ "${success_count}" -gt 0 ] 2>/dev/null; then
    echo "  [added]   A     $domain  ->  $ip"
  elif echo "$error_msg" | grep -qi "already exists\|duplicate\|conflict"; then
    echo "  [exists]  A     $domain  ->  $ip"
  elif [ "$http_code" = "200" ]; then
    echo "  [ok]      A     $domain  ->  $ip"
  else
    echo "  [error]   A     $domain  ->  $ip"
    echo "            HTTP $http_code"
    echo "            $body"
  fi
}

add_cname_record() {
  local url="$1"
  local sid="$2"
  local domain="$3"
  local target="$4"

  local response body http_code
  response=$(curl -sS --max-time 10 -w '\n%{http_code}' \
    -X POST "${url}/customcname?sid=${sid}" \
    -H "Content-Type: application/json" \
    -d "{\"domain\":\"${domain}\",\"target\":\"${target}\"}")

  http_code=$(echo "$response" | tail -1)
  body=$(echo "$response" | head -n -1)

  local success_count error_msg
  success_count=$(echo "$body" | jq -r '.processed.success | length' 2>/dev/null || echo "0")
  error_msg=$(echo "$body" | jq -r '.processed.errors[0].error // empty' 2>/dev/null || true)

  if [ "${success_count}" -gt 0 ] 2>/dev/null; then
    echo "  [added]   CNAME $domain  ->  $target"
  elif echo "$error_msg" | grep -qi "already exists\|duplicate\|conflict"; then
    echo "  [exists]  CNAME $domain  ->  $target"
  elif [ "$http_code" = "200" ]; then
    echo "  [ok]      CNAME $domain  ->  $target"
  else
    echo "  [error]   CNAME $domain  ->  $target"
    echo "            HTTP $http_code"
    echo "            $body"
  fi
}

# ── Argument parsing ─────────────────────────────────────────────────────────

while [ $# -gt 0 ]; do
  case "$1" in
    --nas-ip)
      NAS_IP="${2:-}"
      shift 2
      ;;
    --pihole-password)
      PIHOLE_PASSWORD="${2:-}"
      shift 2
      ;;
    --pihole-url)
      PIHOLE_URL="${2:-}"
      shift 2
      ;;
    --domain)
      DOMAIN="${2:-}"
      shift 2
      ;;
    --npm-subdomain)
      NPM_SUBDOMAIN="${2:-}"
      shift 2
      ;;
    --env-file)
      ENV_FILE="${2:-}"
      shift 2
      ;;
    --apply)
      APPLY=true
      shift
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

# ── Load .env ────────────────────────────────────────────────────────────────

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
fi

# ── Apply .env defaults ───────────────────────────────────────────────────────

[ -z "$DOMAIN" ]        && DOMAIN="${DOMAIN_NAME:-}"
[ -z "$NPM_SUBDOMAIN" ] && NPM_SUBDOMAIN="${SUBDOMAIN_NPM:-npm}"
[ -z "$PIHOLE_URL" ]    && PIHOLE_URL="http://${PIHOLE_MACVLAN_IP:-}/api"

SUBDOMAIN_PIHOLE="${SUBDOMAIN_PIHOLE:-pihole}"
SUBDOMAIN_JELLYFIN="${SUBDOMAIN_JELLYFIN:-jellyfin}"
SUBDOMAIN_SONARR="${SUBDOMAIN_SONARR:-sonarr.download}"
SUBDOMAIN_RADARR="${SUBDOMAIN_RADARR:-radarr.download}"
SUBDOMAIN_PROWLARR="${SUBDOMAIN_PROWLARR:-prowlarr.download}"
SUBDOMAIN_QBITTORRENT="${SUBDOMAIN_QBITTORRENT:-qbittorrent.download}"
SUBDOMAIN_SABNZBD="${SUBDOMAIN_SABNZBD:-sabnzbd.download}"
SUBDOMAIN_OVERSEERR="${SUBDOMAIN_OVERSEERR:-overseerr}"
SUBDOMAIN_BAZARR="${SUBDOMAIN_BAZARR:-bazarr.download}"
SUBDOMAIN_IMMICH="${SUBDOMAIN_IMMICH:-immich}"
SUBDOMAIN_HOMEPAGE="${SUBDOMAIN_HOMEPAGE:-homepage}"
SUBDOMAIN_PORTAINER="${SUBDOMAIN_PORTAINER:-portainer}"
SUBDOMAIN_DUPLICATI="${SUBDOMAIN_DUPLICATI:-duplicati}"
SUBDOMAIN_UPTIME="${SUBDOMAIN_UPTIME:-uptime}"
SUBDOMAIN_HOMEASSISTANT="${SUBDOMAIN_HOMEASSISTANT:-ha}"

# ── Validate ──────────────────────────────────────────────────────────────────

check_deps
require_nonempty "--nas-ip" "$NAS_IP"
require_nonempty "--pihole-password" "$PIHOLE_PASSWORD"
require_nonempty "--domain (or DOMAIN_NAME in .env)" "$DOMAIN"
require_nonempty "--pihole-url (or PIHOLE_MACVLAN_IP in .env)" "$PIHOLE_URL"

NPM_FQDN="${NPM_SUBDOMAIN}.${DOMAIN}"

# All service subdomains that get a CNAME pointing to the npm A record.
CNAME_SUBDOMAINS=(
  "$SUBDOMAIN_PIHOLE"
  "$SUBDOMAIN_JELLYFIN"
  "$SUBDOMAIN_SONARR"
  "$SUBDOMAIN_RADARR"
  "$SUBDOMAIN_PROWLARR"
  "$SUBDOMAIN_QBITTORRENT"
  "$SUBDOMAIN_SABNZBD"
  "$SUBDOMAIN_OVERSEERR"
  "$SUBDOMAIN_BAZARR"
  "$SUBDOMAIN_IMMICH"
  "$SUBDOMAIN_HOMEPAGE"
  "$SUBDOMAIN_PORTAINER"
  "$SUBDOMAIN_DUPLICATI"
  "$SUBDOMAIN_UPTIME"
  "$SUBDOMAIN_HOMEASSISTANT"
)

# ── Summary ───────────────────────────────────────────────────────────────────

echo "=== Pi-hole DNS Setup ==="
echo "Pi-hole URL  : $PIHOLE_URL"
echo "Domain       : $DOMAIN"
echo "NAS IP       : $NAS_IP"
echo "A record     : $NPM_FQDN  ->  $NAS_IP"
echo "CNAME count  : ${#CNAME_SUBDOMAINS[@]} records -> $NPM_FQDN"
echo "Apply mode   : $APPLY"
echo ""

if [ "$APPLY" = false ]; then
  echo "--- DRY RUN (pass --apply to make changes) ---"
  echo ""
  echo "  [dry-run] Would add A record:"
  echo "            $NPM_FQDN  ->  $NAS_IP"
  echo ""
  echo "  [dry-run] Would add CNAME records (each -> $NPM_FQDN):"
  for sub in "${CNAME_SUBDOMAINS[@]}"; do
    echo "            ${sub}.${DOMAIN}"
  done
  echo ""
  echo "Re-run with --apply to create these records in Pi-hole."
  exit 0
fi

# ── Authenticate ─────────────────────────────────────────────────────────────

echo "Authenticating with Pi-hole..."
SID=$(pihole_auth "$PIHOLE_URL" "$PIHOLE_PASSWORD")
echo "  [ok] Authenticated (session: ${SID:0:8}...)"
echo ""

# ── Add A record ──────────────────────────────────────────────────────────────

echo "Adding A record..."
add_a_record "$PIHOLE_URL" "$SID" "$NPM_FQDN" "$NAS_IP"
echo ""

# ── Add CNAME records ─────────────────────────────────────────────────────────

echo "Adding CNAME records..."
for sub in "${CNAME_SUBDOMAINS[@]}"; do
  add_cname_record "$PIHOLE_URL" "$SID" "${sub}.${DOMAIN}" "$NPM_FQDN"
done
echo ""

echo "Done. Verify in Pi-hole admin -> Local DNS -> DNS Records / CNAME Records."
