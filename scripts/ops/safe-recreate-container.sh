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

validate_static_proxy_ips() {
  # Check that any service being recreated is not blocked by a stale container
  # already occupying its configured static proxy IP on the live network.
  # Extend the map below when new services gain static proxy IPs.
  local -A service_ip_map
  service_ip_map["pihole"]="$(get_env_value PIHOLE_PROXY_IP)"
  service_ip_map["npm"]="$(get_env_value NPM_VIRTUAL_IP)"
  service_ip_map["portainer"]="$(get_env_value PORTAINER_PROXY_IP)"
  service_ip_map["gluetun"]="$(get_env_value GLUETUN_PROXY_IP)"
  service_ip_map["jellyfin"]="$(get_env_value JELLYFIN_PROXY_IP)"
  service_ip_map["seerr"]="$(get_env_value SEERR_PROXY_IP)"
  service_ip_map["bazarr"]="$(get_env_value BAZARR_PROXY_IP)"
  service_ip_map["recyclarr"]="$(get_env_value RECYCLARR_PROXY_IP)"
  service_ip_map["immich-server"]="$(get_env_value IMMICH_SERVER_PROXY_IP)"
  service_ip_map["duplicati"]="$(get_env_value DUPLICATI_PROXY_IP)"
  service_ip_map["uptime-kuma"]="$(get_env_value UPTIME_KUMA_PROXY_IP)"

  local proxy_network="${project_name}_proxy"
  local proxy_rows
  proxy_rows="$(docker network inspect "$proxy_network" --format '{{range .Containers}}{{println .Name .IPv4Address}}{{end}}' 2>/dev/null || true)"

  local target_service target_ip holder conflict=false
  for target_service in "${containers[@]}"; do
    target_ip="${service_ip_map[$target_service]:-}"
    [ -z "$target_ip" ] && continue
    [ -z "$proxy_rows" ] && continue

    holder="$(echo "$proxy_rows" | awk -v ip="$target_ip" 'index($2, ip"/") == 1 { print $1 }' | head -n1)"
    if [ -n "$holder" ] && [ "$holder" != "$target_service" ]; then
      echo "ERROR: static IP conflict — $target_service needs $target_ip on $proxy_network"
      echo "       but it is currently held by: $holder"
      echo ""
      echo "Current proxy allocations:"
      echo "$proxy_rows"
      echo ""
      echo "Fix: update the IP variable for $target_service in .env to a free address"
      echo "     in PROXY_SUBNET, or recreate the network after stopping all containers:"
      echo "       docker network rm $proxy_network"
      echo "       bash scripts/docker-compose-restart.sh"
      conflict=true
    fi
  done

  [ "$conflict" = true ] && return 1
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
      if is_target_container "pihole" && echo "$compose_output" | grep -Eiq 'address already in use'; then
        local pihole_ip macvlan_network network_rows

        pihole_ip="$(get_env_value PIHOLE_MACVLAN_IP)"
        macvlan_network="${project_name}_macvlan"

        echo ""
        echo "Detected persistent Pi-hole address conflict (not a transient restart race)."
        echo "This is usually a duplicate macvlan IP assignment or stale Docker/macvlan network state."
        echo ""
        echo "Suggested recovery:"
        echo "  1) docker rm -f pihole 2>/dev/null || true"
        if command -v systemctl >/dev/null 2>&1; then
          echo "  2) sudo systemctl restart docker"
          echo "  3) sudo systemctl restart docker-macvlan-init"
        else
          echo "  2) restart Docker service/daemon from NAS UI"
          echo "  3) rerun your macvlan-init script/service"
        fi
        echo "  4) bash scripts/ops/safe-recreate-container.sh pihole"

        if [ -n "$pihole_ip" ]; then
          echo ""
          echo "Diagnostics for PIHOLE_MACVLAN_IP=$pihole_ip on network $macvlan_network:"
          if docker network inspect "$macvlan_network" >/dev/null 2>&1; then
            network_rows="$(docker network inspect "$macvlan_network" --format '{{range .Containers}}{{println .Name .IPv4Address}}{{end}}' 2>/dev/null || true)"
            if [ -n "$network_rows" ]; then
              echo "$network_rows"
              if echo "$network_rows" | grep -Fq "$pihole_ip/"; then
                echo "NOTE: a container endpoint already holds $pihole_ip on $macvlan_network"
              fi
            else
              echo "No attached endpoints found on $macvlan_network"
            fi
          else
            echo "Network $macvlan_network not found (compose may recreate it on next run)."
          fi
        fi

        echo ""
        echo "ERROR: failed to recreate container(s): ${containers[*]}"
        return 1
      fi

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

bash "$SCRIPT_DIR/fix-config-permissions.sh" --quiet

validate_static_proxy_ips

docker rm -f "${containers[@]}" 2>/dev/null || true

for container_name in "${containers[@]}"; do
  wait_for_container_removal "$container_name" 90
done

sleep 2

compose_up_with_retries

echo ""
echo "=== Status ==="
docker ps --format 'table {{.Names}}\t{{.Status}}' --filter "label=com.docker.compose.project=$project_name"