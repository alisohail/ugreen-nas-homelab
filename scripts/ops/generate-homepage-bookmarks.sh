#!/bin/bash
# Generate Homepage YAML config files from .env values.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
DEFAULT_ENV_FILE="$PROJECT_DIR/.env"
FALLBACK_ENV_FILE="$PROJECT_DIR/.env.example"

ENV_FILE=""
OUTPUT_DIR="$PROJECT_DIR/homepage"
LEGACY_OUTPUT_FILE=""
APPLY=false
SCHEME="https"

DOMAIN=""
ROUTER_IP=""
NAS_IP=""

usage() {
  cat <<'EOF'
Generate Homepage config YAML files from environment values.

Default mode is dry-run (prints generated content only).
Use --apply to write files.

Usage:
  bash scripts/ops/generate-homepage-bookmarks.sh --apply

Optional:
  --env-file <path>    Path to env file (default: .env, fallback: .env.example)
  --output-dir <path>  Output directory for all generated YAML files
                       (default: homepage)
  --output <path>      Legacy mode: write bookmarks only to this path
  --domain <domain>    Override DOMAIN_NAME from env file
  --router-ip <ip>     Override MACVLAN_GATEWAY from env file
  --nas-ip <ip>        Override HOST_MACVLAN_IP from env file
  --scheme <http|https> URL scheme for app links (default: https)
  --apply              Write files to disk (default: dry-run)
  -h, --help           Show this help

Examples:
  # Preview all generated files
  bash scripts/ops/generate-homepage-bookmarks.sh

  # Write all homepage YAML files to ./homepage
  bash scripts/ops/generate-homepage-bookmarks.sh --apply

  # Write all homepage YAML files to the mounted Homepage config path
  bash scripts/ops/generate-homepage-bookmarks.sh \
    --output-dir /volume2/docker/config/homepage \
    --apply

  # Legacy mode: generate only bookmarks.yaml to a specific path
  bash scripts/ops/generate-homepage-bookmarks.sh \
    --output /volume2/docker/config/homepage/bookmarks.yaml \
    --apply
EOF
}

require_nonempty() {
  if [ -z "$2" ]; then
    echo "ERROR: missing required value: $1"
    exit 1
  fi
}

fqdn() {
  local sub="$1"
  printf '%s.%s' "$sub" "$DOMAIN"
}

print_or_write() {
  local name="$1"
  local content="$2"

  if [ "$APPLY" = false ]; then
    echo "----- $name -----"
    printf '%s\n' "$content"
    echo ""
    return
  fi

  mkdir -p "$OUTPUT_DIR"
  printf '%s\n' "$content" > "$OUTPUT_DIR/$name"
  echo "Wrote: $OUTPUT_DIR/$name"
}

write_legacy_bookmarks() {
  local content="$1"

  if [ "$APPLY" = false ]; then
    echo "----- bookmarks.yaml (legacy --output mode) -----"
    printf '%s\n' "$content"
    echo ""
    return
  fi

  mkdir -p "$(dirname "$LEGACY_OUTPUT_FILE")"
  printf '%s\n' "$content" > "$LEGACY_OUTPUT_FILE"
  echo "Wrote: $LEGACY_OUTPUT_FILE"
}

load_env_file() {
  if [ -n "$ENV_FILE" ]; then
    if [ ! -f "$ENV_FILE" ]; then
      echo "ERROR: env file not found: $ENV_FILE"
      exit 1
    fi
  else
    if [ -f "$DEFAULT_ENV_FILE" ]; then
      ENV_FILE="$DEFAULT_ENV_FILE"
    elif [ -f "$FALLBACK_ENV_FILE" ]; then
      ENV_FILE="$FALLBACK_ENV_FILE"
    else
      echo "ERROR: no env file found (.env or .env.example)"
      exit 1
    fi
  fi

  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
}

while [ $# -gt 0 ]; do
  case "$1" in
    --env-file)  ENV_FILE="${2:-}"; shift 2 ;;
    --output-dir) OUTPUT_DIR="${2:-}"; shift 2 ;;
    --output)    LEGACY_OUTPUT_FILE="${2:-}"; shift 2 ;;
    --domain)    DOMAIN="${2:-}"; shift 2 ;;
    --router-ip) ROUTER_IP="${2:-}"; shift 2 ;;
    --nas-ip)    NAS_IP="${2:-}"; shift 2 ;;
    --scheme)    SCHEME="${2:-}"; shift 2 ;;
    --apply)     APPLY=true; shift ;;
    -h|--help)   usage; exit 0 ;;
    *)
      echo "ERROR: unknown argument '$1'"
      echo ""
      usage
      exit 1
      ;;
  esac
done

load_env_file

[ -z "$DOMAIN" ] && DOMAIN="${DOMAIN_NAME:-}"
[ -z "$ROUTER_IP" ] && ROUTER_IP="${MACVLAN_GATEWAY:-}"
[ -z "$NAS_IP" ] && NAS_IP="${HOST_MACVLAN_IP:-}"

SUBDOMAIN_NPM="${SUBDOMAIN_NPM:-npm}"
SUBDOMAIN_PIHOLE="${SUBDOMAIN_PIHOLE:-pihole}"
SUBDOMAIN_HOMEPAGE="${SUBDOMAIN_HOMEPAGE:-homepage}"
SUBDOMAIN_JELLYFIN="${SUBDOMAIN_JELLYFIN:-jellyfin}"
SUBDOMAIN_SONARR="${SUBDOMAIN_SONARR:-sonarr.download}"
SUBDOMAIN_RADARR="${SUBDOMAIN_RADARR:-radarr.download}"
SUBDOMAIN_PROWLARR="${SUBDOMAIN_PROWLARR:-prowlarr.download}"
SUBDOMAIN_QBITTORRENT="${SUBDOMAIN_QBITTORRENT:-qbittorrent.download}"
SUBDOMAIN_SABNZBD="${SUBDOMAIN_SABNZBD:-sabnzbd.download}"
SUBDOMAIN_OVERSEERR="${SUBDOMAIN_OVERSEERR:-overseerr}"
SUBDOMAIN_BAZARR="${SUBDOMAIN_BAZARR:-bazarr.download}"
SUBDOMAIN_IMMICH="${SUBDOMAIN_IMMICH:-immich}"
SUBDOMAIN_PORTAINER="${SUBDOMAIN_PORTAINER:-portainer}"
SUBDOMAIN_DUPLICATI="${SUBDOMAIN_DUPLICATI:-duplicati}"
SUBDOMAIN_UPTIME="${SUBDOMAIN_UPTIME:-uptime}"
SUBDOMAIN_HOMEASSISTANT="${SUBDOMAIN_HOMEASSISTANT:-ha}"
HOMEPAGE_BACKGROUND_URL="${HOMEPAGE_BACKGROUND_URL:-https://images.unsplash.com/photo-1469474968028-56623f02e42e?auto=format&fit=crop&w=2560&q=80}"
HOMEPAGE_THEME="${HOMEPAGE_THEME:-dark}"
HOMEPAGE_COLOR="${HOMEPAGE_COLOR:-slate}"
HOMEPAGE_HEADER_STYLE="${HOMEPAGE_HEADER_STYLE:-boxedWidgets}"
HOMEPAGE_ICON_STYLE="${HOMEPAGE_ICON_STYLE:-theme}"
HOMEPAGE_TARGET="${HOMEPAGE_TARGET:-_blank}"
HOMEPAGE_CARD_BLUR="${HOMEPAGE_CARD_BLUR:-xl}"
HOMEPAGE_BACKGROUND_OPACITY="${HOMEPAGE_BACKGROUND_OPACITY:-35}"
HOMEPAGE_DISABLE_INDEXING="${HOMEPAGE_DISABLE_INDEXING:-true}"
HOMEPAGE_LANGUAGE="${HOMEPAGE_LANGUAGE:-en}"
HOMEPAGE_INSTANCE_NAME="${HOMEPAGE_INSTANCE_NAME:-homelab}"

require_nonempty "DOMAIN_NAME (or --domain)" "$DOMAIN"
require_nonempty "MACVLAN_GATEWAY (or --router-ip)" "$ROUTER_IP"
require_nonempty "HOST_MACVLAN_IP (or --nas-ip)" "$NAS_IP"

if [ "$SCHEME" != "http" ] && [ "$SCHEME" != "https" ]; then
  echo "ERROR: --scheme must be 'http' or 'https'"
  exit 1
fi

BOOKMARKS_CONTENT=$(cat <<EOF
---
- Core URLs:
    - Homepage:
        - abbr: HP
          href: ${SCHEME}://$(fqdn "$SUBDOMAIN_HOMEPAGE")
    - NPM Admin:
        - abbr: NPM
          href: ${SCHEME}://$(fqdn "$SUBDOMAIN_NPM")
    - Pi-hole Admin:
        - abbr: DNS
          href: ${SCHEME}://$(fqdn "$SUBDOMAIN_PIHOLE")/admin

- Network:
    - Router:
        - abbr: RTR
          href: http://${ROUTER_IP}
    - NAS:
        - abbr: NAS
          href: http://${NAS_IP}
EOF
)

  SERVICES_CONTENT=$(cat <<EOF
  ---
  - Core:
    - Homepage:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_HOMEPAGE")
      icon: homepage.png
      description: Main dashboard
      server: docker
      container: homepage
    - Nginx Proxy Manager:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_NPM")
      icon: nginx-proxy-manager.png
      description: Reverse proxy and TLS
      server: docker
      container: npm
    - Pi-hole:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_PIHOLE")/admin
      icon: pi-hole.png
      description: LAN DNS and ad blocking
      server: docker
      container: pihole
    - Portainer:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_PORTAINER")
      icon: portainer.png
      description: Docker management
      server: docker
      container: portainer
    - Tailscale:
      href: https://login.tailscale.com/admin/machines
      icon: tailscale.png
      description: Remote VPN mesh
      server: docker
      container: tailscale

  - Downloads and Arr:
    - Sonarr:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_SONARR")
      icon: sonarr.png
      description: TV automation
      server: docker
      container: sonarr
    - Radarr:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_RADARR")
      icon: radarr.png
      description: Movie automation
      server: docker
      container: radarr
    - Prowlarr:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_PROWLARR")
      icon: prowlarr.png
      description: Indexer manager
      server: docker
      container: prowlarr
    - qBittorrent:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_QBITTORRENT")
      icon: qbittorrent.png
      description: Torrent client
      server: docker
      container: qbittorrent
    - SABnzbd:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_SABNZBD")
      icon: sabnzbd.png
      description: Usenet downloader
      server: docker
      container: sabnzbd
    - Bazarr:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_BAZARR")
      icon: bazarr.png
      description: Subtitle manager
      server: docker
      container: bazarr

  - Media and Photos:
    - Jellyfin:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_JELLYFIN")
      icon: jellyfin.png
      description: Media server
      server: docker
      container: jellyfin
    - Overseerr:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_OVERSEERR")
      icon: overseerr.png
      description: Media requests
      server: docker
      container: seerr
    - Immich:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_IMMICH")
      icon: immich.png
      description: Photo library
      server: docker
      container: immich-server

  - Utility:
    - Home Assistant:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_HOMEASSISTANT")
      icon: home-assistant.png
      description: Home automation
      server: docker
      container: homeassistant
    - Duplicati:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_DUPLICATI")
      icon: duplicati.png
      description: Backups
      server: docker
      container: duplicati
    - Uptime Kuma:
      href: ${SCHEME}://$(fqdn "$SUBDOMAIN_UPTIME")
      icon: uptime-kuma.png
      description: Monitoring and alerts
      server: docker
      container: uptime-kuma
    - Watchtower:
      href: https://containrrr.dev/watchtower/
      icon: watchtower.png
      description: Image update automation
      server: docker
      container: watchtower
  EOF
  )

  WIDGETS_CONTENT=$(cat <<'EOF'
  ---
  - resources:
    cpu: true
    memory: true
    disk: /

  - search:
    provider: duckduckgo
    target: _blank

  - datetime:
    text_size: xl
    format:
      dateStyle: short
      timeStyle: short
  EOF
  )

  SETTINGS_CONTENT=$(cat <<'EOF'
  ---
  title: UGREEN NAS Homelab
  description: Monitoring, media, and automation in one place
  startUrl: /
  language: __HOMEPAGE_LANGUAGE__
  instanceName: __HOMEPAGE_INSTANCE_NAME__
  theme: __HOMEPAGE_THEME__
  color: __HOMEPAGE_COLOR__
  headerStyle: __HOMEPAGE_HEADER_STYLE__
  iconStyle: __HOMEPAGE_ICON_STYLE__
  target: __HOMEPAGE_TARGET__
  fullWidth: true
  maxGroupColumns: 6
  maxBookmarkGroupColumns: 6
  bookmarksStyle: cards
  cardBlur: __HOMEPAGE_CARD_BLUR__
  background:
    image: __HOMEPAGE_BG_URL__
    opacity: __HOMEPAGE_BG_OPACITY__
  statusStyle: dot
  showStats: true
  disableIndexing: __HOMEPAGE_DISABLE_INDEXING__
  hideVersion: true
  hideErrors: true
  quicklaunch:
    searchDescriptions: true
    hideInternetSearch: false
    showSearchSuggestions: true
    hideVisitURL: false
    mobileButtonPosition: bottom-right
  layout:
    Core:
      style: row
      columns: 4
      icon: mdi-shield-home
    Downloads and Arr:
      style: row
      columns: 3
      icon: mdi-download-network
    Media and Photos:
      style: row
      columns: 3
      icon: mdi-multimedia
    Utility:
      style: row
      columns: 3
      icon: mdi-tools
  useEqualHeights: true
  EOF
  )

  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_BG_URL__/$HOMEPAGE_BACKGROUND_URL}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_THEME__/$HOMEPAGE_THEME}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_COLOR__/$HOMEPAGE_COLOR}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_HEADER_STYLE__/$HOMEPAGE_HEADER_STYLE}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_ICON_STYLE__/$HOMEPAGE_ICON_STYLE}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_TARGET__/$HOMEPAGE_TARGET}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_CARD_BLUR__/$HOMEPAGE_CARD_BLUR}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_BG_OPACITY__/$HOMEPAGE_BACKGROUND_OPACITY}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_DISABLE_INDEXING__/$HOMEPAGE_DISABLE_INDEXING}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_LANGUAGE__/$HOMEPAGE_LANGUAGE}"
  SETTINGS_CONTENT="${SETTINGS_CONTENT//__HOMEPAGE_INSTANCE_NAME__/$HOMEPAGE_INSTANCE_NAME}"

  DOCKER_CONTENT=$(cat <<'EOF'
  ---
  # Docker integration for Homepage container status.

  docker:
    host: unix:///var/run/docker.sock
  EOF
  )

  echo "=== Homepage config generator ==="
echo "Env file   : $ENV_FILE"
  if [ -n "$LEGACY_OUTPUT_FILE" ]; then
    echo "Legacy mode: bookmarks only"
    echo "Output file: $LEGACY_OUTPUT_FILE"
  else
    echo "Output dir : $OUTPUT_DIR"
  fi
echo "Domain     : $DOMAIN"
echo "Router IP  : $ROUTER_IP"
echo "NAS IP     : $NAS_IP"
echo "Apply mode : $APPLY"
echo ""

  if [ -n "$LEGACY_OUTPUT_FILE" ]; then
    if [ "$APPLY" = false ]; then
    echo "--- DRY RUN (legacy --output mode) ---"
    echo ""
    fi
    write_legacy_bookmarks "$BOOKMARKS_CONTENT"
    exit 0
fi

  if [ "$APPLY" = false ]; then
    echo "--- DRY RUN (pass --apply to write files) ---"
    echo ""
  fi

  print_or_write "bookmarks.yaml" "$BOOKMARKS_CONTENT"
  print_or_write "services.yaml" "$SERVICES_CONTENT"
  print_or_write "widgets.yaml" "$WIDGETS_CONTENT"
  print_or_write "settings.yaml" "$SETTINGS_CONTENT"
  print_or_write "docker.yaml" "$DOCKER_CONTENT"
