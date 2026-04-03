#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
SECRETS_FILE="$PROJECT_DIR/.secrets.env"
MACVLAN_UNINSTALL_SCRIPT="$PROJECT_DIR/scripts/docker-macvlan-uninstall.sh"
MACVLAN_STATUS_LOG="$PROJECT_DIR/macvlan-status.log"
AUTO_CONFIRM=0

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available in PATH"
    exit 1
  fi
}

require_root() {
  if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    echo "ERROR: this script must be run as root (use sudo or sudo -i)"
    exit 1
  fi
}

validate_runtime_path() {
  local label="$1"
  local path="$2"

  if [ -z "$path" ] || [ "$path" = "/" ] || [ "$path" = "." ]; then
    echo "ERROR: unsafe path resolved for $label: '$path'"
    exit 1
  fi
}

remove_path_contents() {
  local path="$1"

  if [ ! -d "$path" ]; then
    echo "Skipping missing directory: $path"
    return
  fi

  find "$path" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
  echo "Cleared: $path"
}

remove_project_containers() {
  local project_name="$1"
  local containers

  containers="$(docker ps -aq --filter "label=com.docker.compose.project=$project_name")"
  if [ -z "$containers" ]; then
    echo "No compose containers found for project '$project_name'."
    return
  fi

  echo "Removing compose containers for project '$project_name'..."
  docker rm -f $containers >/dev/null
}

remove_project_networks() {
  local project_name="$1"
  local network_names=()
  local discovered
  local network_name

  discovered="$(docker network ls --filter "label=com.docker.compose.project=$project_name" --format '{{.Name}}')"
  while IFS= read -r network_name; do
    [ -n "$network_name" ] && network_names+=("$network_name")
  done <<< "$discovered"

  for network_name in "${project_name}_proxy" "${project_name}_internal" "${project_name}_vpn" "${project_name}_macvlan"; do
    if docker network inspect "$network_name" >/dev/null 2>&1; then
      network_names+=("$network_name")
    fi
  done

  if [ "${#network_names[@]}" -eq 0 ]; then
    echo "No compose networks found for project '$project_name'."
    return
  fi

  while IFS= read -r network_name; do
    [ -z "$network_name" ] && continue
    echo "Removing network: $network_name"
    docker network rm "$network_name" >/dev/null 2>&1 || echo "Skipping busy or missing network: $network_name"
  done < <(printf '%s\n' "${network_names[@]}" | sort -u)
}

remove_project_volumes() {
  local project_name="$1"
  local volumes

  volumes="$(docker volume ls -q --filter "label=com.docker.compose.project=$project_name")"
  if [ -z "$volumes" ]; then
    echo "No compose-managed Docker volumes found for project '$project_name'."
    return
  fi

  echo "Removing compose-managed Docker volumes for project '$project_name'..."
  docker volume rm $volumes >/dev/null 2>&1 || echo "Some Docker volumes could not be removed automatically."
}

confirm_destructive_reset() {
  local project_name="$1"
  local config_base="$2"
  local media_base="$3"
  local photos_base="$4"
  local backup_base="$5"
  local answer

  if [ "$AUTO_CONFIRM" -eq 1 ]; then
    return
  fi

  cat <<EOF

WARNING: this will reset the homelab for a fresh install.

It will remove:
- all Docker containers for compose project '$project_name'
- compose networks for that project
- macvlan host bridge/service created by this repo
- all app config data under: $config_base
- $MACVLAN_STATUS_LOG (if present)

It will keep:
- media files under: $media_base
- photo library under: $photos_base
- backups under: $backup_base
- repo files, .env, and .secrets.env
- Gluetun WireGuard config (wg0.conf) — contains your VPN private key

Type RESET to continue:
EOF
  read -r answer

  if [ "$answer" != "RESET" ]; then
    echo "Aborted. Nothing was removed."
    exit 1
  fi
}

print_usage() {
  cat <<EOF
Usage: sudo bash scripts/ops/fresh-install-reset.sh [--yes]

Destructive reset helper for a fresh reinstall.
It removes containers, compose networks, macvlan host setup, and app configs.
It keeps media, photos, backups, and repo files.

Options:
  --yes     Skip the interactive RESET confirmation prompt
  -h        Show this help text
  --help    Show this help text
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --yes)
      AUTO_CONFIRM=1
      ;;
    -h|--help)
      print_usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown option '$1'"
      print_usage
      exit 1
      ;;
  esac
  shift
done

require_root
require_command docker
require_command find
require_command rm

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found at $ENV_FILE"
  echo "       Create .env first so this script knows which config path to wipe."
  exit 1
fi

set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
if [ -f "$SECRETS_FILE" ]; then
  # shellcheck source=/dev/null
  source "$SECRETS_FILE"
fi
set +a

PROJECT_NAME="${COMPOSE_PROJECT_NAME:-homelab}"
SSD_ROOT="${SSD_VOLUME_ROOT:-/volume1}"
HHD_ROOT="${HHD_VOLUME_ROOT:-/volume2}"
CONFIG_SUFFIX="${CONFIG_ROOT:-/docker/config}"
MEDIA_SUFFIX="${MEDIA_ROOT:-/docker-media/data}"
PHOTOS_SUFFIX="${PHOTOS_ROOT:-/photos}"
BACKUP_SUFFIX="${BACKUP_ROOT:-/nas-backup}"

CONFIG_BASE="${SSD_ROOT}${CONFIG_SUFFIX}"
MEDIA_BASE="${HHD_ROOT}${MEDIA_SUFFIX}"
PHOTOS_BASE="${HHD_ROOT}${PHOTOS_SUFFIX}"
BACKUP_BASE="${HHD_ROOT}${BACKUP_SUFFIX}"

validate_runtime_path "CONFIG_BASE" "$CONFIG_BASE"
validate_runtime_path "MEDIA_BASE" "$MEDIA_BASE"
validate_runtime_path "PHOTOS_BASE" "$PHOTOS_BASE"
validate_runtime_path "BACKUP_BASE" "$BACKUP_BASE"

echo "=== Fresh Install Reset ==="
echo "Project name : $PROJECT_NAME"
echo "Config path  : $CONFIG_BASE"
echo "Keep media   : $MEDIA_BASE"
echo "Keep photos  : $PHOTOS_BASE"
echo "Keep backups : $BACKUP_BASE"

confirm_destructive_reset "$PROJECT_NAME" "$CONFIG_BASE" "$MEDIA_BASE" "$PHOTOS_BASE" "$BACKUP_BASE"

remove_project_containers "$PROJECT_NAME"
remove_project_networks "$PROJECT_NAME"
remove_project_volumes "$PROJECT_NAME"

if [ -x "$MACVLAN_UNINSTALL_SCRIPT" ]; then
  echo "Removing macvlan host bridge/service..."
  bash "$MACVLAN_UNINSTALL_SCRIPT"
else
  echo "Skipping macvlan uninstall helper: $MACVLAN_UNINSTALL_SCRIPT not found or not executable."
fi

WG0_CONF_PATH="${CONFIG_BASE}/media/gluetun/wg0.conf"
WG0_CONF_BACKUP=""
if [ -f "$WG0_CONF_PATH" ]; then
  WG0_CONF_BACKUP="$(mktemp)"
  cp "$WG0_CONF_PATH" "$WG0_CONF_BACKUP"
  echo "Backed up wg0.conf temporarily (will restore after wipe)..."
fi

remove_path_contents "$CONFIG_BASE"

if [ -n "$WG0_CONF_BACKUP" ] && [ -f "$WG0_CONF_BACKUP" ]; then
  mkdir -p "${CONFIG_BASE}/media/gluetun"
  mv "$WG0_CONF_BACKUP" "$WG0_CONF_PATH"
  chown root:root "$WG0_CONF_PATH"
  chmod 600 "$WG0_CONF_PATH"
  echo "Restored: $WG0_CONF_PATH"
fi

if [ -f "$MACVLAN_STATUS_LOG" ]; then
  rm -f "$MACVLAN_STATUS_LOG"
  echo "Removed: $MACVLAN_STATUS_LOG"
fi

echo ""
echo "Fresh-install reset complete."
echo "Preserved data:"
echo "- $MEDIA_BASE"
echo "- $PHOTOS_BASE"
echo "- $BACKUP_BASE"
if [ -n "$WG0_CONF_BACKUP" ]; then
  echo "- $WG0_CONF_PATH (VPN WireGuard config)"
fi
echo ""
echo "Next step: run the setup flow again starting from docs/SETUP.md."