#!/bin/bash
# Add missing .env keys from .env.example without overwriting existing values.
# Missing keys are inserted under the matching section header where possible.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
EXAMPLE_FILE="$PROJECT_DIR/.env.example"
APPLY=false
BACKUP=true

usage() {
  cat <<'EOF'
Add missing keys from .env.example into .env while keeping existing values.

Default mode is dry-run (no file changes).
Use --apply to write updates.

Usage:
  bash scripts/ops/env-sync-missing-keys.sh --apply

Optional:
  --env-file <path>      Path to target env file (default: .env)
  --example-file <path>  Path to template env file (default: .env.example)
  --apply                Write changes to target env file
  --no-backup            Do not create backup before writing (default: backup on)
  -h, --help             Show this help

Behavior:
- Existing values in .env are never overwritten.
- Only active KEY=VALUE lines from .env.example are considered.
- Missing keys are inserted into the matching section (e.g. HOMEPAGE, PORTS).
- If a section is missing in .env, that section is appended at the end.
EOF
}

require_file() {
  if [ ! -f "$1" ]; then
    echo "ERROR: file not found: $1"
    exit 1
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --env-file) ENV_FILE="${2:-}"; shift 2 ;;
    --example-file) EXAMPLE_FILE="${2:-}"; shift 2 ;;
    --apply) APPLY=true; shift ;;
    --no-backup) BACKUP=false; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "ERROR: unknown argument '$1'"
      echo ""
      usage
      exit 1
      ;;
  esac
done

require_file "$ENV_FILE"
require_file "$EXAMPLE_FILE"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

SECTIONS_ORDER_FILE="$TMP_DIR/sections-order.txt"
EXISTING_KEYS_FILE="$TMP_DIR/existing-keys.txt"
WORK_FILE="$TMP_DIR/work.env"
cp "$ENV_FILE" "$WORK_FILE"

# Build set of existing keys in target env.
grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$ENV_FILE" | cut -d= -f1 > "$EXISTING_KEYS_FILE" || true

# Parse .env.example into section-key lists and capture missing keys only.
current_section="UNSCOPED"

touch "$SECTIONS_ORDER_FILE"

while IFS= read -r line; do
  if [[ "$line" =~ ^#\ [A-Z0-9][A-Z0-9\ \_\(\)\/-]*$ ]]; then
    current_section="${line#\# }"
    if ! grep -Fxq "$current_section" "$SECTIONS_ORDER_FILE"; then
      echo "$current_section" >> "$SECTIONS_ORDER_FILE"
    fi
    continue
  fi

  if [[ "$line" =~ ^([A-Za-z_][A-Za-z0-9_]*)= ]]; then
    key="${BASH_REMATCH[1]}"
    if ! grep -Fxq "$key" "$EXISTING_KEYS_FILE"; then
      section_file="$TMP_DIR/section-${current_section}.txt"
      echo "$line" >> "$section_file"
    fi
  fi
done < "$EXAMPLE_FILE"

TOTAL_MISSING=0
for f in "$TMP_DIR"/section-*.txt; do
  [ -e "$f" ] || continue
  count=$(wc -l < "$f")
  TOTAL_MISSING=$((TOTAL_MISSING + count))
done

echo "=== Env Sync (missing keys) ==="
echo "Target env : $ENV_FILE"
echo "Template   : $EXAMPLE_FILE"
echo "Missing keys found: $TOTAL_MISSING"
echo "Apply mode : $APPLY"
echo ""

if [ "$TOTAL_MISSING" -eq 0 ]; then
  echo "No missing keys detected. Nothing to do."
  exit 0
fi

# Insert missing keys by section into a working copy.
while IFS= read -r section; do
  section_file="$TMP_DIR/section-${section}.txt"
  [ -f "$section_file" ] || continue

  missing_count=$(wc -l < "$section_file")
  echo "[$section] +$missing_count key(s)"

  if grep -Fqx "# $section" "$WORK_FILE"; then
    awk -v section="$section" -v insert_file="$section_file" '
      BEGIN { in_section=0; inserted=0 }
      {
        if ($0 == "# " section) {
          in_section=1
          print
          next
        }

        if (in_section && $0 ~ /^##############################$/ && inserted==0) {
          while ((getline l < insert_file) > 0) print l
          close(insert_file)
          inserted=1
          in_section=0
        }

        print
      }
      END {
        if (in_section && inserted==0) {
          while ((getline l < insert_file) > 0) print l
          close(insert_file)
        }
      }
    ' "$WORK_FILE" > "$TMP_DIR/work.new"
    mv "$TMP_DIR/work.new" "$WORK_FILE"
  else
    {
      echo ""
      echo "##############################"
      echo "# $section"
      echo "##############################"
      cat "$section_file"
    } >> "$WORK_FILE"
  fi

done < "$SECTIONS_ORDER_FILE"

echo ""
if [ "$APPLY" = false ]; then
  echo "Dry-run complete. Re-run with --apply to write changes."
  exit 0
fi

if [ "$BACKUP" = true ]; then
  backup_path="${ENV_FILE}.bak.$(date +%Y%m%d-%H%M%S)"
  cp "$ENV_FILE" "$backup_path"
  echo "Backup created: $backup_path"
fi

cp "$WORK_FILE" "$ENV_FILE"
echo "Updated: $ENV_FILE"
