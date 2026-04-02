#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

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

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found at $ENV_FILE"
  exit 1
fi

project_name="$(get_env_value COMPOSE_PROJECT_NAME)"
[ -z "$project_name" ] && project_name="homelab"

if [ $# -gt 0 ]; then
  container_names=("$@")
else
  mapfile -t container_names < <(docker ps -a \
    --filter "label=com.docker.compose.project=$project_name" \
    --format '{{.Names}}')
fi

if [ ${#container_names[@]} -eq 0 ]; then
  echo "No containers found for compose project '$project_name'."
  exit 0
fi

printf '%-24s %-12s %-12s %-12s %s\n' "CONTAINER" "STATUS" "HEALTH" "STARTED" "DETAIL"

for container_name in "${container_names[@]}"; do
  inspect_output="$(docker inspect --format '{{.Name}}|{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}|{{.State.StartedAt}}|{{.State.ExitCode}}|{{.State.Error}}' "$container_name" 2>/dev/null || true)"
  if [ -z "$inspect_output" ]; then
    printf '%-24s %-12s %-12s %-12s %s\n' "$container_name" "missing" "missing" "-" "container not found"
    continue
  fi

  IFS='|' read -r raw_name state_status health_status started_at exit_code state_error <<< "$inspect_output"
  container_label="${raw_name#/}"

  detail="ok"
  if [ "$state_status" != "running" ]; then
    detail="exit=$exit_code"
    [ -n "$state_error" ] && detail="$detail error=$state_error"
  elif [ "$health_status" = "unhealthy" ]; then
    detail="healthcheck failing"
  elif [ "$health_status" = "starting" ]; then
    detail="healthcheck starting"
  fi

  printf '%-24s %-12s %-12s %-12s %s\n' "$container_label" "$state_status" "$health_status" "${started_at%%T*}" "$detail"
done
