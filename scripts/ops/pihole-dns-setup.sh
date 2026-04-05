#!/bin/bash
# Add Pi-hole DNS A and CNAME records for all stack services.
# API mode only: writes through Pi-hole v6 config API so records appear in UI.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

APPLY=false
DOMAIN=""
NAS_IP=""
NPM_SUBDOMAIN=""
PIHOLE_URL=""
PIHOLE_PASSWORD=""
PIHOLE_CONTAINER="pihole"

usage() {
  cat <<'EOF'
Add Pi-hole DNS A and CNAME records for all stack services.

Uses Pi-hole v6 API config endpoints so records are visible in the UI.
Default mode is dry-run (no changes made).

Usage:
  bash scripts/ops/pihole-dns-setup.sh \
    --nas-ip 192.168.68.100 \
    --pihole-password 'your-password' \
    --apply

Required:
  --nas-ip           NAS IP address (used for the base A record)
  --pihole-password  Pi-hole admin password

Optional:
  --domain           Base domain (default: DOMAIN_NAME from .env)
  --npm-subdomain    NPM host prefix (default: SUBDOMAIN_NPM or npm)
  --pihole-url       Pi-hole API URL (default: http://PIHOLE_MACVLAN_IP/api)
  --pihole-container Pi-hole container name for legacy cleanup (default: pihole)
  --env-file         Path to .env file
  --apply            Execute changes (default: dry-run)
  -h, --help         Show this help

DNS records created:
  A record:    <npm-subdomain>.<domain>   ->  <nas-ip>
  CNAME each:  <app>.<domain>             ->  <npm-subdomain>.<domain>

All app hostnames resolve via the single A record. If your NAS IP changes,
you only need to update one record.

Requires Pi-hole v6 API.
EOF
}

# ── Helpers ───────────────────────────────────────────────────────────────────

require_nonempty() {
  if [ -z "$2" ]; then
    echo "ERROR: missing required value: $1"
    echo ""
    usage
    exit 1
  fi
}

urlencode() {
  printf '%s' "$1" | jq -sRr @uri
}

pihole_auth_sid() {
  local response
  response=$(curl -sS -X POST "$PIHOLE_URL/auth" \
    -H "Content-Type: application/json" \
    -d "$(jq -nc --arg password "$PIHOLE_PASSWORD" '{password:$password}')")

  printf '%s' "$response" | jq -r '.session.sid // .sid // .session.id // empty'
}

pihole_auth_debug() {
  curl -sS -X POST "$PIHOLE_URL/auth" \
    -H "Content-Type: application/json" \
    -d "$(jq -nc --arg password "$PIHOLE_PASSWORD" '{password:$password}')"
}

api_put_array_item() {
  local element="$1"
  local value="$2"
  local sid="$3"

  local encoded_value response http_code body err_msg
  encoded_value="$(urlencode "$value")"
  response=$(curl -sS -X PUT -w '\n%{http_code}' \
    "$PIHOLE_URL/config/${element}/${encoded_value}?sid=${sid}&restart=false")

  http_code=$(printf '%s' "$response" | tail -n1)
  body=$(printf '%s' "$response" | sed '$d')
  err_msg=$(printf '%s' "$body" | jq -r '.error.message // empty' 2>/dev/null || true)

  if [[ "$http_code" =~ ^2[0-9][0-9]$ ]]; then
    return 0
  fi

  if printf '%s' "$err_msg" | grep -qi "already present"; then
    return 2
  fi

  echo "ERROR: API call failed for $element value '$value' (HTTP $http_code)"
  [ -n "$body" ] && echo "       Response: $body"
  return 1
}

cleanup_legacy_files() {
  if ! command -v docker >/dev/null 2>&1; then
    return 0
  fi

  if ! docker ps --format '{{.Names}}' | grep -Fxq "$PIHOLE_CONTAINER"; then
    return 0
  fi

  for f in /etc/dnsmasq.d/04-pihole-custom-hosts.conf /etc/dnsmasq.d/05-pihole-custom-cname.conf; do
    if docker exec "$PIHOLE_CONTAINER" sh -c "test -f '$f'" >/dev/null 2>&1; then
      if docker exec "$PIHOLE_CONTAINER" sh -c "grep -q 'Managed by pihole-dns-setup.sh' '$f'" >/dev/null 2>&1; then
        docker exec "$PIHOLE_CONTAINER" sh -c "rm -f '$f'"
        echo "  [cleanup] removed legacy file: $f"
      else
        echo "  [warn] legacy file exists but not script-managed, left untouched: $f"
      fi
    fi
  done
}

# ── Argument parsing ──────────────────────────────────────────────────────────

while [ $# -gt 0 ]; do
  case "$1" in
    --nas-ip)        NAS_IP="${2:-}";           shift 2 ;;
    --domain)        DOMAIN="${2:-}";           shift 2 ;;
    --npm-subdomain) NPM_SUBDOMAIN="${2:-}";    shift 2 ;;
    --pihole-url)    PIHOLE_URL="${2:-}";       shift 2 ;;
    --pihole-password) PIHOLE_PASSWORD="${2:-}"; shift 2 ;;
    --pihole-container) PIHOLE_CONTAINER="${2:-}"; shift 2 ;;
    --env-file)      ENV_FILE="${2:-}";         shift 2 ;;
    --apply)         APPLY=true;                shift   ;;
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

[ -z "$DOMAIN" ]        && DOMAIN="${DOMAIN_NAME:-}"
[ -z "$NPM_SUBDOMAIN" ] && NPM_SUBDOMAIN="${SUBDOMAIN_NPM:-npm}"
[ -z "$PIHOLE_URL" ]    && PIHOLE_URL="http://${PIHOLE_MACVLAN_IP:-}/api"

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

if ! command -v curl >/dev/null 2>&1; then
  echo "ERROR: curl not found"
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "ERROR: jq not found"
  exit 1
fi

require_nonempty "--nas-ip"                        "$NAS_IP"
require_nonempty "--domain (or DOMAIN_NAME in .env)" "$DOMAIN"
require_nonempty "--pihole-password"               "$PIHOLE_PASSWORD"
require_nonempty "--pihole-url (or PIHOLE_MACVLAN_IP in .env)" "$PIHOLE_URL"

NPM_FQDN="${NPM_SUBDOMAIN}.${DOMAIN}"

CNAME_SUBDOMAINS=(
  "$SUBDOMAIN_PIHOLE"
  "$SUBDOMAIN_JELLYFIN"
  "$SUBDOMAIN_SONARR"
  "$SUBDOMAIN_RADARR"
  "$SUBDOMAIN_PROWLARR"
  "$SUBDOMAIN_QBITTORRENT"
  "$SUBDOMAIN_QBITRR"
  "$SUBDOMAIN_SABNZBD"
  "$SUBDOMAIN_OVERSEERR"
  "$SUBDOMAIN_BAZARR"
  "$SUBDOMAIN_IMMICH"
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

# ── Dry run ───────────────────────────────────────────────────────────────────

if [ "$APPLY" = false ]; then
  echo "--- DRY RUN (pass --apply to make changes) ---"
  echo ""
  echo "  Would PUT /config/dns/hosts/<value>:"
  echo "    ${NAS_IP} ${NPM_FQDN}"
  echo ""
  echo "  Would PUT /config/dns/cnameRecords/<value>:"
  for sub in "${CNAME_SUBDOMAINS[@]}"; do
    echo "    ${sub}.${DOMAIN},${NPM_FQDN}"
  done
  echo ""
  echo "  Would remove legacy file-mode records if present:"
  echo "    /etc/dnsmasq.d/04-pihole-custom-hosts.conf"
  echo "    /etc/dnsmasq.d/05-pihole-custom-cname.conf"
  echo ""
  echo "  Would POST /action/restartdns"
  echo ""
  echo "Re-run with --apply to make these changes."
  exit 0
fi

# ── Apply via API ─────────────────────────────────────────────────────────────

echo "Authenticating to Pi-hole API..."
SID="$(pihole_auth_sid)"
if [ -z "$SID" ]; then
  AUTH_DEBUG="$(pihole_auth_debug)"
  echo "ERROR: failed to authenticate with Pi-hole API"
  echo "       Check --pihole-password and --pihole-url"
  echo "       API response: $AUTH_DEBUG"
  exit 1
fi
echo "  [ok] Authenticated"
echo ""

echo "Cleaning up old file-mode DNS config (if present)..."
cleanup_legacy_files
echo ""

echo "Adding A record via API..."
A_VALUE="${NAS_IP} ${NPM_FQDN}"
if api_put_array_item "dns/hosts" "$A_VALUE" "$SID"; then
  echo "  [added]  $A_VALUE"
else
  rc=$?
  if [ "$rc" = "2" ]; then
    echo "  [exists] $A_VALUE"
  else
    exit 1
  fi
fi
echo ""

echo "Adding CNAME records via API..."
for sub in "${CNAME_SUBDOMAINS[@]}"; do
  cname_value="${sub}.${DOMAIN},${NPM_FQDN}"
  if api_put_array_item "dns/cnameRecords" "$cname_value" "$SID"; then
    echo "  [added]  $cname_value"
  else
    rc=$?
    if [ "$rc" = "2" ]; then
      echo "  [exists] $cname_value"
    else
      exit 1
    fi
  fi
done
echo ""

echo "Restarting Pi-hole DNS via API..."
RESTART_HTTP_PAYLOAD="$(curl -sS -X POST -w '\n%{http_code}' "$PIHOLE_URL/action/restartdns?sid=$SID")"
RESTART_STATUS="$(printf '%s' "$RESTART_HTTP_PAYLOAD" | tail -n1)"
RESTART_BODY="$(printf '%s' "$RESTART_HTTP_PAYLOAD" | sed '$d')"

if ! [[ "$RESTART_STATUS" =~ ^2[0-9][0-9]$ ]]; then
  echo "ERROR: failed to restart DNS via API (HTTP $RESTART_STATUS)"
  [ -n "$RESTART_BODY" ] && echo "       Response: $RESTART_BODY"
  exit 1
fi

echo "  [ok] DNS restarted"
echo ""
echo "Done. Records are created through Pi-hole API and should appear in Local DNS UI."
