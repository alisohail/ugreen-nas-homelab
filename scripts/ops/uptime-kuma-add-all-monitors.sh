#!/bin/bash
# Create Uptime Kuma monitors for all homelab services.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
DEFAULT_ENV_FILE="$PROJECT_DIR/.env"
FALLBACK_ENV_FILE="$PROJECT_DIR/.env.example"

ENV_FILE=""
APPLY=false
SCHEME="https"
DOMAIN=""
KUMA_URL="http://127.0.0.1:3001"
KUMA_USERNAME=""
KUMA_PASSWORD=""
INTERVAL=60
RETRY_INTERVAL=60
MAX_RETRIES=2
IGNORE_TLS=false
INSECURE=false
UPDATE_EXISTING=false
GROUP_TAGS=true

usage() {
  cat <<'EOF'
Create Uptime Kuma monitors for all stack services.

Default mode is dry-run (prints what would be created).
Pass --apply to create monitors.

Usage:
  bash scripts/ops/uptime-kuma-add-all-monitors.sh \
    --kuma-username admin \
    --kuma-password 'your-password' \
    --apply

Required:
  --kuma-username <name>   Uptime Kuma username
  --kuma-password <pass>   Uptime Kuma password

Optional:
  --kuma-url <url>         Uptime Kuma URL (default: http://127.0.0.1:3001)
  --env-file <path>        Path to env file (default: .env, fallback: .env.example)
  --domain <domain>        Override DOMAIN_NAME from env file
  --scheme <http|https>    URL scheme for monitored endpoints (default: https)
  --interval <seconds>     Monitor interval (default: 60)
  --retry-interval <sec>   Retry interval (default: 60)
  --max-retries <count>    Max retries before DOWN (default: 2)
  --update-existing        Update existing monitors with new URL/settings
  --no-group-tags          Do not create/apply group tags
  --ignore-tls             Set monitor ignoreTls=true
  --insecure               Disable TLS verification for Uptime Kuma API connection
  --apply                  Create monitors (default: dry-run)
  -h, --help               Show this help

Notes:
- Requires Python 3. Package (uptime-kuma-api) is auto-installed on first run with --apply.
- Existing monitors with the same name are skipped unless --update-existing is set.
EOF
}

require_nonempty() {
  if [ -z "$2" ]; then
    echo "ERROR: missing required value: $1"
    echo ""
    usage
    exit 1
  fi
}

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: required command '$1' is not available"
    exit 1
  fi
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

fqdn() {
  local sub="$1"
  printf '%s.%s' "$sub" "$DOMAIN"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --kuma-url)       KUMA_URL="${2:-}"; shift 2 ;;
    --kuma-username)  KUMA_USERNAME="${2:-}"; shift 2 ;;
    --kuma-password)  KUMA_PASSWORD="${2:-}"; shift 2 ;;
    --env-file)       ENV_FILE="${2:-}"; shift 2 ;;
    --domain)         DOMAIN="${2:-}"; shift 2 ;;
    --scheme)         SCHEME="${2:-}"; shift 2 ;;
    --interval)       INTERVAL="${2:-}"; shift 2 ;;
    --retry-interval) RETRY_INTERVAL="${2:-}"; shift 2 ;;
    --max-retries)    MAX_RETRIES="${2:-}"; shift 2 ;;
    --update-existing) UPDATE_EXISTING=true; shift ;;
    --no-group-tags)  GROUP_TAGS=false; shift ;;
    --ignore-tls)     IGNORE_TLS=true; shift ;;
    --insecure)       INSECURE=true; shift ;;
    --apply)          APPLY=true; shift ;;
    -h|--help)        usage; exit 0 ;;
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
SUBDOMAIN_NPM="${SUBDOMAIN_NPM:-npm}"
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
SUBDOMAIN_PORTAINER="${SUBDOMAIN_PORTAINER:-portainer}"
SUBDOMAIN_DUPLICATI="${SUBDOMAIN_DUPLICATI:-duplicati}"
SUBDOMAIN_UPTIME="${SUBDOMAIN_UPTIME:-uptime}"
SUBDOMAIN_HOMEASSISTANT="${SUBDOMAIN_HOMEASSISTANT:-ha}"

require_nonempty "DOMAIN_NAME (or --domain)" "$DOMAIN"
require_nonempty "--kuma-username" "$KUMA_USERNAME"
require_nonempty "--kuma-password" "$KUMA_PASSWORD"
require_command python3

if [ "$SCHEME" != "http" ] && [ "$SCHEME" != "https" ]; then
  echo "ERROR: --scheme must be 'http' or 'https'"
  exit 1
fi

# Check if pip is available
if ! python3 -m pip --version >/dev/null 2>&1; then
  echo "ERROR: pip is not installed"
  echo ""
  echo "Install pip using one of these methods:"
  echo ""
  echo "1. Using package manager (Debian/Ubuntu/UGOS):"
  echo "   sudo apt-get update"
  echo "   sudo apt-get install python3-pip"
  echo ""
  echo "2. Using Python's ensurepip module:"
  echo "   python3 -m ensurepip --default-pip"
  echo ""
  echo "3. If using Alpine Linux:"
  echo "   apk add py3-pip"
  echo ""
  exit 1
fi

# Check and auto-install Python dependency
if ! python3 - <<'PY' >/dev/null 2>&1
import importlib.util
import sys
sys.exit(0 if importlib.util.find_spec('uptime_kuma_api') else 1)
PY
then
  echo "INFO: Python package 'uptime-kuma-api' not found."
  if [ "$APPLY" = true ]; then
    echo "Installing uptime-kuma-api..."
    echo ""
    
    # Try installation with detailed output
    PIP_OUTPUT=$(python3 -m pip install uptime-kuma-api 2>&1) || {
      PIP_EXIT_CODE=$?
      echo "ERROR: failed to install uptime-kuma-api (exit code: $PIP_EXIT_CODE)"
      echo ""
      echo "=== pip output ==="
      echo "$PIP_OUTPUT"
      echo "===================="
      echo ""
      echo "Troubleshooting options:"
      echo ""
      echo "1. Try installing with --user flag (for user-only install):"
      echo "   python3 -m pip install --user uptime-kuma-api"
      echo ""
      echo "2. Try with pip3 explicitly:"
      echo "   pip3 install uptime-kuma-api"
      echo ""
      echo "3. Check your Python/pip installation:"
      echo "   python3 --version"
      echo "   python3 -m pip --version"
      echo ""
      echo "4. For system-wide install (may require sudo):"
      echo "   sudo python3 -m pip install uptime-kuma-api"
      echo ""
      exit 1
    }
    echo "✓ uptime-kuma-api installed successfully"
  else
    echo "To skip this check during dry-run, install manually:"
    echo "  python3 -m pip install uptime-kuma-api"
    echo ""
    echo "Or re-run with --apply to auto-install."
    exit 1
  fi
fi

MONITORS_JSON=$(cat <<EOF
[
  {"name":"Nginx Proxy Manager","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_NPM")","group":"Core"},
  {"name":"Pi-hole","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_PIHOLE")/admin","group":"Core"},
  {"name":"Portainer","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_PORTAINER")","group":"Core"},
  {"name":"Jellyfin","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_JELLYFIN")","group":"Media"},
  {"name":"Sonarr","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_SONARR")","group":"Downloads"},
  {"name":"Radarr","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_RADARR")","group":"Downloads"},
  {"name":"Prowlarr","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_PROWLARR")","group":"Downloads"},
  {"name":"qBittorrent","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_QBITTORRENT")","group":"Downloads"},
  {"name":"SABnzbd","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_SABNZBD")","group":"Downloads"},
  {"name":"Overseerr","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_OVERSEERR")","group":"Media"},
  {"name":"Bazarr","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_BAZARR")","group":"Downloads"},
  {"name":"Immich","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_IMMICH")","group":"Media"},
  {"name":"Duplicati","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_DUPLICATI")","group":"Utility"},
  {"name":"Home Assistant","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_HOMEASSISTANT")","group":"Utility"},
  {"name":"Uptime Kuma","url":"${SCHEME}://$(fqdn "$SUBDOMAIN_UPTIME")","group":"Utility"}
]
EOF
)

echo "=== Uptime Kuma monitor setup ==="
echo "Env file       : $ENV_FILE"
echo "Uptime Kuma URL: $KUMA_URL"
echo "Domain         : $DOMAIN"
echo "Scheme         : $SCHEME"
echo "Monitor count  : 16"
echo "Update existing: $UPDATE_EXISTING"
echo "Group tags     : $GROUP_TAGS"
echo "Apply mode     : $APPLY"
echo ""

if [ "$APPLY" = false ]; then
  echo "--- DRY RUN (pass --apply to create monitors) ---"
  python3 - <<PY
import json
for item in json.loads('''$MONITORS_JSON'''):
    print(f"- {item['name']} [{item['group']}]: {item['url']}")
PY
  exit 0
fi

export UK_KUMA_URL="$KUMA_URL"
export UK_KUMA_USERNAME="$KUMA_USERNAME"
export UK_KUMA_PASSWORD="$KUMA_PASSWORD"
export UK_MONITORS_JSON="$MONITORS_JSON"
export UK_INTERVAL="$INTERVAL"
export UK_RETRY_INTERVAL="$RETRY_INTERVAL"
export UK_MAX_RETRIES="$MAX_RETRIES"
export UK_IGNORE_TLS="$IGNORE_TLS"
export UK_SSL_VERIFY="$([ "$INSECURE" = true ] && echo false || echo true)"
export UK_UPDATE_EXISTING="$UPDATE_EXISTING"
export UK_GROUP_TAGS="$GROUP_TAGS"

python3 - <<'PY'
import json
import os
import sys

from uptime_kuma_api import UptimeKumaApi, MonitorType

kuma_url = os.environ['UK_KUMA_URL']
username = os.environ['UK_KUMA_USERNAME']
password = os.environ['UK_KUMA_PASSWORD']
monitors = json.loads(os.environ['UK_MONITORS_JSON'])
interval = int(os.environ['UK_INTERVAL'])
retry_interval = int(os.environ['UK_RETRY_INTERVAL'])
max_retries = int(os.environ['UK_MAX_RETRIES'])
ignore_tls = os.environ['UK_IGNORE_TLS'].lower() == 'true'
ssl_verify = os.environ['UK_SSL_VERIFY'].lower() == 'true'
update_existing = os.environ['UK_UPDATE_EXISTING'].lower() == 'true'
group_tags = os.environ['UK_GROUP_TAGS'].lower() == 'true'

created = 0
skipped = 0
updated = 0
tagged = 0
failed = 0

TAG_COLORS = {
  'core': '#0ea5e9',
  'downloads': '#f59e0b',
  'media': '#22c55e',
  'utility': '#a855f7',
  'general': '#64748b',
}


def ensure_tag(api, cache, name):
    key = name.strip().lower()
    if key in cache:
        return cache[key]

    color = TAG_COLORS.get(key, TAG_COLORS['general'])
    new_tag = api.add_tag(name=name, color=color)
    tag_id = new_tag.get('id')
    cache[key] = tag_id
    print(f"[tag]     created tag {name} ({color})")
    return tag_id


def attach_tag(api, monitor_id, tag_id, name):
    try:
        api.add_monitor_tag(tag_id=tag_id, monitor_id=monitor_id)
        print(f"[tag]     {name}")
        return 1
    except Exception as exc:
        # Uptime Kuma returns an error if the tag is already attached.
        if 'already' in str(exc).lower() or 'duplicate' in str(exc).lower():
            return 0
        raise

try:
    with UptimeKumaApi(kuma_url, ssl_verify=ssl_verify) as api:
        api.login(username, password)
        existing = api.get_monitors()
        existing_by_name = {
            m.get('name', '').strip().lower(): m
            for m in existing
            if m.get('name')
        }

        tag_cache = {}
        if group_tags:
            for tag in api.get_tags():
                tag_name = tag.get('name', '').strip()
                if not tag_name:
                    continue
                tag_cache[tag_name.lower()] = tag.get('id')

        for item in monitors:
            name = item['name']
            url = item['url']
            group = item.get('group', 'General')
            key = name.strip().lower()
            monitor_id = None

            existing_monitor = existing_by_name.get(key)

            if existing_monitor is not None:
                monitor_id = existing_monitor.get('id')
                if update_existing:
                    try:
                        api.edit_monitor(
                            monitor_id,
                            type=MonitorType.HTTP,
                            name=name,
                            url=url,
                            interval=interval,
                            retryInterval=retry_interval,
                            maxretries=max_retries,
                            ignoreTls=ignore_tls,
                        )
                        updated += 1
                        print(f"[updated] {name} -> {url}")
                    except Exception as exc:
                        failed += 1
                        print(f"[error]   {name}: {exc}")
                        continue
                else:
                    skipped += 1
                    print(f"[exists]  {name}")
            else:
                try:
                    created_resp = api.add_monitor(
                        type=MonitorType.HTTP,
                        name=name,
                        url=url,
                        interval=interval,
                        retryInterval=retry_interval,
                        maxretries=max_retries,
                        ignoreTls=ignore_tls,
                    )
                    monitor_id = created_resp.get('monitorID') or created_resp.get('monitorId')
                    created += 1
                    print(f"[created] {name} -> {url}")
                except Exception as exc:
                    failed += 1
                    print(f"[error]   {name}: {exc}")
                    continue

            if group_tags and monitor_id is not None:
                try:
                    tag_id = ensure_tag(api, tag_cache, group)
                    tagged += attach_tag(api, monitor_id, tag_id, f"{name} <- {group}")
                except Exception as exc:
                    failed += 1
                    print(f"[error]   {name} tag attach failed: {exc}")

    print("")
    print(f"Created: {created}")
    print(f"Updated: {updated}")
    print(f"Skipped: {skipped}")
    print(f"Tagged : {tagged}")
    print(f"Failed : {failed}")

except Exception as exc:
    print(f"ERROR: failed to communicate with Uptime Kuma: {exc}")
    sys.exit(1)

if failed > 0:
    sys.exit(2)
PY
