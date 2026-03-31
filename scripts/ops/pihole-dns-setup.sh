#!/bin/bash
# Add Pi-hole DNS A and CNAME records for all stack services.
# Writes directly to Pi-hole's config files via docker exec — no API/password needed.
#
# Files written inside the pihole container:
#   /etc/pihole/custom.list                     — A records
#   /etc/dnsmasq.d/05-pihole-custom-cname.conf  — CNAME records
#
# After writing, reloads Pi-hole DNS with: pihole restartdns reload

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

APPLY=false
DOMAIN=""
NAS_IP=""
NPM_SUBDOMAIN=""
PIHOLE_CONTAINER="pihole"

usage() {
  cat <<'EOF'
Add Pi-hole DNS A and CNAME records for all stack services.

Writes directly to Pi-hole config files via docker exec.
No password or API needed. Default mode is dry-run (no changes made).

Usage:
  bash scripts/ops/pihole-dns-setup.sh \
    --nas-ip 192.168.68.100 \
    --apply

Required:
  --nas-ip           NAS IP address (used for the base A record)

Optional:
  --domain           Base domain (default: DOMAIN_NAME from .env)
  --npm-subdomain    NPM host prefix (default: SUBDOMAIN_NPM or npm)
  --container        Pi-hole container name (default: pihole)
  --env-file         Path to .env file
  --apply            Execute changes (default: dry-run)
  -h, --help         Show this help

DNS records created:
  A record:    <npm-subdomain>.<domain>   ->  <nas-ip>
  CNAME each:  <app>.<domain>             ->  <npm-subdomain>.<domain>

All app hostnames resolve via the single A record. If your NAS IP changes,
you only need to update one record.

Works with Pi-hole v5 and v6 (writes files directly, no API version concerns).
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

pihole_exec() {
  docker exec "$PIHOLE_CONTAINER" "$@"
}

# ── Argument parsing ──────────────────────────────────────────────────────────

while [ $# -gt 0 ]; do
  case "$1" in
    --nas-ip)        NAS_IP="${2:-}";           shift 2 ;;
    --domain)        DOMAIN="${2:-}";           shift 2 ;;
    --npm-subdomain) NPM_SUBDOMAIN="${2:-}";    shift 2 ;;
    --container)     PIHOLE_CONTAINER="${2:-}"; shift 2 ;;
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

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker not found"
  exit 1
fi

require_nonempty "--nas-ip"                        "$NAS_IP"
require_nonempty "--domain (or DOMAIN_NAME in .env)" "$DOMAIN"

if ! docker ps --format '{{.Names}}' | grep -Fxq "$PIHOLE_CONTAINER"; then
  echo "ERROR: container '$PIHOLE_CONTAINER' is not running"
  echo "       Use --container NAME if your Pi-hole container has a different name."
  exit 1
fi

NPM_FQDN="${NPM_SUBDOMAIN}.${DOMAIN}"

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
echo "Container    : $PIHOLE_CONTAINER"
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
  echo "  Would write to /etc/pihole/custom.list:"
  echo "    $NAS_IP $NPM_FQDN"
  echo ""
  echo "  Would write to /etc/dnsmasq.d/05-pihole-custom-cname.conf:"
  for sub in "${CNAME_SUBDOMAINS[@]}"; do
    echo "    cname=${sub}.${DOMAIN},${NPM_FQDN}"
  done
  echo ""
  echo "  Would run: pihole restartdns reload"
  echo ""
  echo "Re-run with --apply to make these changes."
  exit 0
fi

# ── Build file contents ───────────────────────────────────────────────────────

# A record line for custom.list
A_LINE="${NAS_IP} ${NPM_FQDN}"

# CNAME block for dnsmasq
CNAME_BLOCK=""
for sub in "${CNAME_SUBDOMAINS[@]}"; do
  CNAME_BLOCK+="cname=${sub}.${DOMAIN},${NPM_FQDN}"$'\n'
done

# ── Write A record ────────────────────────────────────────────────────────────

echo "Writing A record to /etc/pihole/custom.list..."

# Remove any existing line for this hostname, then append fresh
pihole_exec sh -c "
  grep -v ' ${NPM_FQDN}\$' /etc/pihole/custom.list > /tmp/custom.list.tmp 2>/dev/null || true
  echo '${A_LINE}' >> /tmp/custom.list.tmp
  mv /tmp/custom.list.tmp /etc/pihole/custom.list
"
echo "  [ok] $A_LINE"
echo ""

# ── Write CNAME records ───────────────────────────────────────────────────────

echo "Writing CNAME records to /etc/dnsmasq.d/05-pihole-custom-cname.conf..."

# Write the whole file — owned entirely by this stack
pihole_exec sh -c "cat > /etc/dnsmasq.d/05-pihole-custom-cname.conf" <<EOF
# Managed by pihole-dns-setup.sh — do not edit manually.
# CNAME records for homelab stack -> $NPM_FQDN
${CNAME_BLOCK}
EOF

for sub in "${CNAME_SUBDOMAINS[@]}"; do
  echo "  [ok] cname=${sub}.${DOMAIN} -> ${NPM_FQDN}"
done
echo ""

# ── Reload DNS ────────────────────────────────────────────────────────────────

echo "Reloading Pi-hole DNS..."
pihole_exec pihole restartdns reload
echo "  [ok] DNS reloaded"
echo ""

echo "Done. Verify in Pi-hole admin -> Local DNS -> DNS Records / CNAME Records."
