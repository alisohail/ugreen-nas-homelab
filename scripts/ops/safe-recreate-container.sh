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
  bash scripts/ops/safe-recreate-container.sh <container-name> [container-name...]

What it does:
- removes the named container(s)
- recreates them with the full compose file set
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

if [ $# -lt 1 ]; then
  usage
  exit 1
fi

require_command docker

if [ ! -f "$ENV_FILE" ] || [ ! -f "$SECRETS_FILE" ]; then
  echo "ERROR: .env and/or .secrets.env are missing in $PROJECT_DIR"
  exit 1
fi

project_name="$(get_env_value COMPOSE_PROJECT_NAME)"
[ -z "$project_name" ] && project_name="homelab"

containers=("$@")

echo "=== Safe Recreate ==="
echo "Project     : $project_name"
echo "Containers  : ${containers[*]}"
echo ""

docker rm -f "${containers[@]}" 2>/dev/null || true

docker compose \
  --project-name "$project_name" \
  --env-file "$ENV_FILE" \
  --env-file "$SECRETS_FILE" \
  -f "$COMPOSE_DIR/base.yml" \
  -f "$COMPOSE_DIR/core.yml" \
  -f "$COMPOSE_DIR/media.yml" \
  -f "$COMPOSE_DIR/photo.yml" \
  -f "$COMPOSE_DIR/utility.yml" \
  up -d "${containers[@]}"

echo ""
echo "=== Status ==="
docker ps --format 'table {{.Names}}\t{{.Status}}' --filter "label=com.docker.compose.project=$project_name"