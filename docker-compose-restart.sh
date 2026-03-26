#!/bin/bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
COMPOSE_FILE="$SCRIPT_DIR/ugreen-nas-compose-v2.yml"

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found at $ENV_FILE"
  exit 1
fi

if [ ! -f "$COMPOSE_FILE" ]; then
  echo "ERROR: Compose file not found at $COMPOSE_FILE"
  exit 1
fi

BASE_CMD=(docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE")
ALL_PROFILES=(core media photo utility)

# --- If container names are passed, restart them directly ---
if [ $# -gt 0 ]; then
  CONTAINERS=("$@")
  echo "=== Restarting containers: ${CONTAINERS[*]} ==="
  PROFILE_FLAGS=()
  for p in "${ALL_PROFILES[@]}"; do
    PROFILE_FLAGS+=(--profile "$p")
  done
  "${BASE_CMD[@]}" "${PROFILE_FLAGS[@]}" restart "${CONTAINERS[@]}"
  echo ""
  echo "=== Status ==="
  for c in "${CONTAINERS[@]}"; do
    docker inspect --format '{{.Name}}  status={{.State.Status}}  health={{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$c" 2>/dev/null || echo "$c: not found"
  done
  exit 0
fi

# --- Interactive menu ---
echo "================================="
echo "   Docker Stack Restart"
echo "================================="
echo ""
echo "  1) ARR Stack    (core + media)"
echo "  2) Photos       (core + photo)"
echo "  3) Utility      (core + utility)"
echo "  4) All          (core + media + photo + utility)"
echo ""
echo "  Or pass container names directly:"
echo "    bash $0 pihole npm"
echo ""
read -rp "Enter choice [1-4]: " CHOICE

case "$CHOICE" in
  1) PROFILES=(core media) ;;
  2) PROFILES=(core photo) ;;
  3) PROFILES=(core utility) ;;
  4) PROFILES=(core media photo utility) ;;
  *)
    echo "ERROR: Invalid choice '$CHOICE'. Please enter 1, 2, 3, or 4."
    exit 1
    ;;
esac

PROFILE_FLAGS=()
for p in "${PROFILES[@]}"; do
  PROFILE_FLAGS+=(--profile "$p")
done

echo ""
echo "=== Restarting: ${PROFILES[*]} ==="
echo "  Stopping..."
"${BASE_CMD[@]}" "${PROFILE_FLAGS[@]}" stop

echo "  Starting..."
"${BASE_CMD[@]}" "${PROFILE_FLAGS[@]}" up -d --remove-orphans

echo ""
echo "=== Running containers ==="
"${BASE_CMD[@]}" "${PROFILE_FLAGS[@]}" ps
