#!/bin/bash
# Add missing keys from .env.example and .secrets.env.example without
# overwriting existing values. Missing keys are inserted under the matching
# section header where possible.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"
ENV_EXAMPLE_FILE="$PROJECT_DIR/.env.example"
SECRETS_FILE="$PROJECT_DIR/.secrets.env"
SECRETS_EXAMPLE_FILE="$PROJECT_DIR/.secrets.env.example"
SYNC_ENV=true
SYNC_SECRETS=true
APPLY=false
BACKUP=true

usage() {
  cat <<'EOF'
Add missing keys from the repo templates into your local env files.

Default mode is dry-run (no file changes).
By default this checks BOTH:
- .env against .env.example
- .secrets.env against .secrets.env.example

Usage:
  bash scripts/ops/env-sync-missing-keys.sh
  bash scripts/ops/env-sync-missing-keys.sh --apply

Optional:
  --env-only                 Sync only .env from .env.example
  --secrets-only             Sync only .secrets.env from .secrets.env.example
  --env-file <path>          Path to target .env file
  --example-file <path>      Path to template .env.example file
  --secrets-file <path>      Path to target .secrets.env file
  --secrets-example <path>   Path to template .secrets.env.example file
  --apply                    Write changes to target file(s)
  --no-backup                Do not create backup before writing (default: backup on)
  -h, --help                 Show this help

Behavior:
- Existing values are never overwritten.
- Only active KEY=VALUE lines from template files are considered.
- Missing keys are inserted into the matching section when possible.
- If a section is missing, it is appended at the end.
EOF
}

require_file() {
  if [ ! -f "$1" ]; then
    echo "ERROR: file not found: $1"
    exit 1
  fi
}

sync_one_file() {
  local target_file="$1"
  local example_file="$2"
  local label="$3"
  local local_tmp_dir sections_order_file existing_keys_file work_file total_missing backup_path
  local current_section line key section_file count missing_count section

  require_file "$target_file"
  require_file "$example_file"

  local_tmp_dir="$(mktemp -d)"
  sections_order_file="$local_tmp_dir/sections-order.txt"
  existing_keys_file="$local_tmp_dir/existing-keys.txt"
  work_file="$local_tmp_dir/work.env"
  cp "$target_file" "$work_file"

  grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$target_file" | cut -d= -f1 > "$existing_keys_file" || true

  current_section="UNSCOPED"
  : > "$sections_order_file"

  while IFS= read -r line; do
    if [[ "$line" =~ ^#\ [A-Z0-9][A-Z0-9\ \_\(\)\/-]*$ ]]; then
      current_section="${line#\# }"
      if ! grep -Fxq "$current_section" "$sections_order_file"; then
        echo "$current_section" >> "$sections_order_file"
      fi
      continue
    fi

    if [[ "$line" =~ ^([A-Za-z_][A-Za-z0-9_]*)= ]]; then
      key="${BASH_REMATCH[1]}"
      if ! grep -Fxq "$key" "$existing_keys_file"; then
        section_file="$local_tmp_dir/section-${current_section}.txt"
        echo "$line" >> "$section_file"
      fi
    fi
  done < "$example_file"

  total_missing=0
  for section_file in "$local_tmp_dir"/section-*.txt; do
    [ -e "$section_file" ] || continue
    count=$(wc -l < "$section_file")
    total_missing=$((total_missing + count))
  done

  echo "=== Env Sync ($label) ==="
  echo "Target env : $target_file"
  echo "Template   : $example_file"
  echo "Missing keys found: $total_missing"
  echo "Apply mode : $APPLY"
  echo ""

  if [ "$total_missing" -eq 0 ]; then
    echo "No missing keys detected for $label."
    echo ""
    rm -rf "$local_tmp_dir"
    return 0
  fi

  while IFS= read -r section; do
    section_file="$local_tmp_dir/section-${section}.txt"
    [ -f "$section_file" ] || continue

    missing_count=$(wc -l < "$section_file")
    echo "[$section] +$missing_count key(s)"

    if grep -Fqx "# $section" "$work_file"; then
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
      ' "$work_file" > "$local_tmp_dir/work.new"
      mv "$local_tmp_dir/work.new" "$work_file"
    else
      {
        echo ""
        echo "##############################"
        echo "# $section"
        echo "##############################"
        cat "$section_file"
      } >> "$work_file"
    fi
  done < "$sections_order_file"

  echo ""
  if [ "$APPLY" = false ]; then
    echo "Dry-run complete for $label. Re-run with --apply to write changes."
    echo ""
    rm -rf "$local_tmp_dir"
    return 0
  fi

  if [ "$BACKUP" = true ]; then
    backup_path="${target_file}.bak.$(date +%Y%m%d-%H%M%S)"
    cp "$target_file" "$backup_path"
    echo "Backup created: $backup_path"
  fi

  cp "$work_file" "$target_file"
  echo "Updated: $target_file"
  echo ""
  rm -rf "$local_tmp_dir"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --env-only) SYNC_ENV=true; SYNC_SECRETS=false; shift ;;
    --secrets-only) SYNC_ENV=false; SYNC_SECRETS=true; shift ;;
    --env-file) ENV_FILE="${2:-}"; shift 2 ;;
    --example-file) ENV_EXAMPLE_FILE="${2:-}"; shift 2 ;;
    --secrets-file) SECRETS_FILE="${2:-}"; shift 2 ;;
    --secrets-example) SECRETS_EXAMPLE_FILE="${2:-}"; shift 2 ;;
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

if [ "$SYNC_ENV" = true ]; then
  sync_one_file "$ENV_FILE" "$ENV_EXAMPLE_FILE" ".env"
fi

if [ "$SYNC_SECRETS" = true ]; then
  sync_one_file "$SECRETS_FILE" "$SECRETS_EXAMPLE_FILE" ".secrets.env"
fi
