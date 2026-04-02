#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
SECRETS_FILE="$PROJECT_DIR/.secrets.env"
COMPOSE_DIR="$PROJECT_DIR/compose"

usage() {
  cat <<'EOF'
Safely remove and recreate one or more containers in this compose project.

Usage:
  bash scripts/ops/safe-recreate-container.sh [--no-pause-automation] <container-name> [container-name...]

What it does:
- removes the named container(s)
- recreates them with the full compose file set
- pauses deunhealth during recreate (unless disabled)
- uses COMPOSE_PROJECT_NAME from .env, falling back to homelab
EOF
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
}

get_env_value() {
  local key="$1"
  awk -v k="$key" '
    $0 ~ "^" k "=" {
      print substr($0, index($0, "=") + 1)
      exit
    }
  ' "$ENV_FILE"
}

normalize_pihole_permissions() {
  local ssd_root config_root pihole_base puid pgid
  local pihole_dir dnsmasq_dir

  if ! is_target_container "pihole"; then
    return 0
  fi

  ssd_root="$(get_env_value SSD_VOLUME_ROOT)"
  config_root="$(get_env_value CONFIG_ROOT)"
  puid="$(get_env_value PUID)"
  pgid="$(get_env_value PGID)"

  [ -z "$ssd_root" ] && ssd_root="/volume2"
  [ -z "$config_root" ] && config_root="/docker/config"
  [ -z "$puid" ] && puid="1000"
  [ -z "$pgid" ] && pgid="1000"

  pihole_base="${ssd_root}${config_root}/pihole"
  pihole_dir="${pihole_base}/etc-pihole"
  dnsmasq_dir="${pihole_base}/etc-dnsmasq.d"

  if [ ! -d "$pihole_base" ]; then
    return 0
  fi

  echo "Normalizing Pi-hole permissions at: $pihole_base"

  # Recover from mode 000 directories first so recursive operations can traverse.
  chmod 755 "$pihole_base" 2>/dev/null || true
  [ -d "$pihole_dir" ] && chmod 755 "$pihole_dir" 2>/dev/null || true
  [ -d "$dnsmasq_dir" ] && chmod 755 "$dnsmasq_dir" 2>/dev/null || true

  chown -R "${puid}:${pgid}" "$pihole_base" 2>/dev/null || true

  if command -v find >/dev/null 2>&1; then
    find "$pihole_base" -type d -exec chmod 755 {} + 2>/dev/null || true
    find "$pihole_base" -type f -exec chmod 644 {} + 2>/dev/null || true
  fi
}

normalize_immich_redis_permissions() {
  local ssd_root config_root redis_base puid pgid

  if ! is_target_container "immich-redis"; then
    return 0
  fi

  ssd_root="$(get_env_value SSD_VOLUME_ROOT)"
  config_root="$(get_env_value CONFIG_ROOT)"
  puid="$(get_env_value PUID)"
  pgid="$(get_env_value PGID)"

  [ -z "$ssd_root" ] && ssd_root="/volume2"
  [ -z "$config_root" ] && config_root="/docker/config"
  [ -z "$puid" ] && puid="1000"
  [ -z "$pgid" ] && pgid="1000"

  redis_base="${ssd_root}${config_root}/media/immich/redis"

  if [ ! -d "$redis_base" ]; then
    return 0
  fi

  echo "Normalizing Immich Redis permissions at: $redis_base"

  chmod 755 "$redis_base" 2>/dev/null || true
  chown -R "${puid}:${pgid}" "$redis_base" 2>/dev/null || true

  if command -v find >/dev/null 2>&1; then
    find "$redis_base" -type d -exec chmod 755 {} + 2>/dev/null || true
    find "$redis_base" -type f -exec chmod 644 {} + 2>/dev/null || true
  fi
}

require_command docker

if [ ! -f "$ENV_FILE" ] || [ ! -f "$SECRETS_FILE" ]; then
  echo "ERROR: .env and/or .secrets.env are missing in $PROJECT_DIR"
  exit 1
fi

project_name="$(get_env_value COMPOSE_PROJECT_NAME)"
[ -z "$project_name" ] && project_name="homelab"

pause_automation=true
containers=()

while [ $# -gt 0 ]; do
  case "$1" in
    --no-pause-automation)
      pause_automation=false
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        containers+=("$1")
        shift
      done
      ;;
    -*)
      echo "ERROR: unknown option '$1'"
      usage
      exit 1
      ;;
    *)
      containers+=("$1")
      shift
      ;;
  esac
done

if [ ${#containers[@]} -lt 1 ]; then
  usage
  exit 1
fi

stopped_automation=()

is_target_container() {
  local name="$1"
  for target in "${containers[@]}"; do
    if [ "$target" = "$name" ]; then
      return 0
    fi
  done
  return 1
}

pause_automation_containers() {
  local automation_names=(deunhealth)
  local name

  for name in "${automation_names[@]}"; do
    if is_target_container "$name"; then
      continue
    fi

    if docker ps --format '{{.Names}}' | grep -Fxq "$name"; then
      echo "Pausing automation container: $name"
      docker stop "$name" >/dev/null
      stopped_automation+=("$name")
    fi
  done
}

resume_automation_containers() {
  local name
  for name in "${stopped_automation[@]}"; do
    echo "Resuming automation container: $name"
    docker start "$name" >/dev/null || true
  done
}

cleanup() {
  if [ "$pause_automation" = true ] && [ ${#stopped_automation[@]} -gt 0 ]; then
    resume_automation_containers
  fi
}

trap cleanup EXIT

wait_for_container_removal() {
  local name="$1"
  local timeout_seconds="${2:-60}"
  local elapsed=0

  while docker ps -a --format '{{.Names}}' | grep -Fxq "$name"; do
    if [ "$elapsed" -ge "$timeout_seconds" ]; then
      echo "ERROR: timed out waiting for container '$name' to be removed"
      return 1
    fi

    sleep 1
    elapsed=$((elapsed + 1))
  done

  return 0
}

compose_up_with_retries() {
  local max_attempts=6
  local retry_delay_seconds=3
  local attempt=1
  local compose_output=""

  while true; do
    if compose_output=$(docker compose \
      --project-name "$project_name" \
      --env-file "$ENV_FILE" \
      --env-file "$SECRETS_FILE" \
      -f "$COMPOSE_DIR/base.yml" \
      -f "$COMPOSE_DIR/core.yml" \
      -f "$COMPOSE_DIR/media.yml" \
      -f "$COMPOSE_DIR/photo.yml" \
      -f "$COMPOSE_DIR/utility.yml" \
      up -d "${containers[@]}" 2>&1); then
      [ -n "$compose_output" ] && echo "$compose_output"
      return 0
    fi

    echo "$compose_output"

    if echo "$compose_output" | grep -Eiq 'address already in use|port is already allocated|driver failed programming external connectivity'; then
      if [ "$attempt" -lt "$max_attempts" ]; then
        echo "WARN: transient port allocation race detected (attempt $attempt/$max_attempts)."
        echo "      Waiting ${retry_delay_seconds}s and retrying recreate..."

        docker rm -f "${containers[@]}" >/dev/null 2>&1 || true
        for container_name in "${containers[@]}"; do
          wait_for_container_removal "$container_name" 45 || true
        done

        sleep "$retry_delay_seconds"
        attempt=$((attempt + 1))
        continue
      fi

      echo ""
      echo "Last-resort recovery if this keeps failing:"
      if command -v systemctl >/dev/null 2>&1; then
        echo "  sudo systemctl restart docker"
      else
        echo "  restart the Docker service/daemon from your NAS UI or init system"
      fi
      echo "  then rerun: bash scripts/ops/safe-recreate-container.sh ${containers[*]}"
    fi

    echo "ERROR: failed to recreate container(s): ${containers[*]}"
    return 1
  done
}

echo "=== Safe Recreate ==="
echo "Project     : $project_name"
echo "Containers  : ${containers[*]}"
echo "Pause Auto  : $pause_automation"
echo ""

if [ "$pause_automation" = true ]; then
  pause_automation_containers
fi

normalize_pihole_permissions
normalize_immich_redis_permissions

docker rm -f "${containers[@]}" 2>/dev/null || true

for container_name in "${containers[@]}"; do
  wait_for_container_removal "$container_name" 90
done

sleep 2

compose_up_with_retries

echo ""
echo "=== Status ==="
docker ps --format 'table {{.Names}}\t{{.Status}}' --filter "label=com.docker.compose.project=$project_name"