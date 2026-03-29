#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

WRITE_MODE=false
ASSUME_YES=false

usage() {
  cat <<'EOF'
Auto-detect and fill MACVLAN network values in .env.

Usage:
  bash scripts/env-macvlan-autofill.sh [--write] [--yes] [--env-file PATH]

Options:
  --write          Apply detected values to .env (default is dry-run)
  --yes            Skip confirmation prompt in --write mode
  --env-file PATH  Use a specific env file path (default: /volume2/docker/.env)
  -h, --help       Show this help

Updates these keys:
  LAN_PARENT
  LAN_SUBNET
  MACVLAN_SUBNET
  MACVLAN_GATEWAY
  MACVLAN_IP_RANGE
  HOST_MACVLAN_IP
  PIHOLE_MACVLAN_IP

Notes:
- This script prefers the last /28 block in your detected LAN subnet for MACVLAN_IP_RANGE.
- It checks candidate IPs against local interface addresses, ping replies, and ARP neighbor cache.
- Run this on the NAS where Docker will run.
EOF
}

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "ERROR: required command '$command_name' is not available"
    exit 1
  fi
}

validate_ipv4() {
  local ip="$1"
  local a b c d
  IFS=. read -r a b c d <<< "$ip"
  if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
     [ -z "$a" ] || [ -z "$b" ] || [ -z "$c" ] || [ -z "$d" ]; then
    return 1
  fi

  local na nb nc nd
  na=$((10#$a)); nb=$((10#$b)); nc=$((10#$c)); nd=$((10#$d))
  if [ "$na" -gt 255 ] || [ "$nb" -gt 255 ] || [ "$nc" -gt 255 ] || [ "$nd" -gt 255 ]; then
    return 1
  fi

  return 0
}

ip_to_int() {
  local ip="$1"
  local a b c d
  IFS=. read -r a b c d <<< "$ip"
  echo $(( (10#$a << 24) + (10#$b << 16) + (10#$c << 8) + 10#$d ))
}

int_to_ip() {
  local val="$1"
  echo "$(( (val >> 24) & 255 )).$(( (val >> 16) & 255 )).$(( (val >> 8) & 255 )).$(( val & 255 ))"
}

cidr_bounds() {
  local cidr="$1"
  local ip prefix mask network broadcast host_int

  IFS=/ read -r ip prefix <<< "$cidr"
  if [ -z "$ip" ] || [ -z "$prefix" ] || [[ ! "$prefix" =~ ^[0-9]+$ ]]; then
    echo "ERROR: invalid CIDR '$cidr'"
    exit 1
  fi
  if [ "$prefix" -lt 0 ] || [ "$prefix" -gt 32 ]; then
    echo "ERROR: invalid CIDR '$cidr'"
    exit 1
  fi
  if ! validate_ipv4 "$ip"; then
    echo "ERROR: invalid CIDR '$cidr'"
    exit 1
  fi

  host_int="$(ip_to_int "$ip")"
  if [ "$prefix" -eq 0 ]; then
    mask=0
  else
    mask=$(( (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF ))
  fi

  network=$(( host_int & mask ))
  broadcast=$(( network | (0xFFFFFFFF ^ mask) ))
  echo "$network $broadcast"
}

is_local_ip_assigned() {
  local ip="$1"
  ip -4 -o addr show | awk '{print $4}' | cut -d/ -f1 | grep -Fxq -- "$ip"
}

is_ip_in_use() {
  local ip="$1"

  if is_local_ip_assigned "$ip"; then
    return 0
  fi

  if ping -c 1 -W 1 "$ip" >/dev/null 2>&1; then
    return 0
  fi

  if ip neigh show "$ip" 2>/dev/null | awk 'NF {print $0}' | grep -Eq 'lladdr .* (REACHABLE|STALE|DELAY|PROBE|PERMANENT)'; then
    return 0
  fi

  return 1
}

env_set_key() {
  local key="$1"
  local value="$2"
  local tmp_file
  tmp_file="$(mktemp)"

  awk -v k="$key" -v v="$value" '
    BEGIN { replaced = 0 }
    $0 ~ "^" k "=" {
      print k "=" v
      replaced = 1
      next
    }
    { print }
    END {
      if (replaced == 0) {
        print k "=" v
      }
    }
  ' "$ENV_FILE" > "$tmp_file"

  mv "$tmp_file" "$ENV_FILE"
}

find_free_ip_up() {
  local start="$1"
  local end="$2"
  local avoid_ip="${3:-}"
  local current ip

  current="$start"
  while [ "$current" -le "$end" ]; do
    ip="$(int_to_ip "$current")"
    if [ -n "$avoid_ip" ] && [ "$ip" = "$avoid_ip" ]; then
      current=$((current + 1))
      continue
    fi
    if ! is_ip_in_use "$ip"; then
      echo "$ip"
      return 0
    fi
    current=$((current + 1))
  done

  return 1
}

find_free_ip_down() {
  local start="$1"
  local end="$2"
  local current ip

  current="$start"
  while [ "$current" -ge "$end" ]; do
    ip="$(int_to_ip "$current")"
    if ! is_ip_in_use "$ip"; then
      echo "$ip"
      return 0
    fi
    current=$((current - 1))
  done

  return 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --write)
      WRITE_MODE=true
      shift
      ;;
    --yes)
      ASSUME_YES=true
      shift
      ;;
    --env-file)
      if [ $# -lt 2 ]; then
        echo "ERROR: --env-file requires a path"
        exit 1
      fi
      ENV_FILE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument '$1'"
      usage
      exit 1
      ;;
  esac
done

require_command ip
require_command awk
require_command grep
require_command cut
require_command mktemp
require_command mv
require_command cp
require_command date
require_command ping

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: env file not found at $ENV_FILE"
  echo "       Create it from .env.example first."
  exit 1
fi

default_iface="$(ip route show default 2>/dev/null | awk 'NR==1 {print $5}')"
default_gateway="$(ip route show default 2>/dev/null | awk 'NR==1 {print $3}')"

if [ -z "$default_iface" ] || [ -z "$default_gateway" ]; then
  echo "ERROR: could not detect default route interface/gateway"
  echo "       Check network config and run again."
  exit 1
fi

iface_cidr="$(ip -4 -o addr show dev "$default_iface" scope global 2>/dev/null | awk 'NR==1 {print $4}')"
if [ -z "$iface_cidr" ]; then
  echo "ERROR: no global IPv4 address found on interface '$default_iface'"
  exit 1
fi

lan_ip="${iface_cidr%/*}"
lan_prefix="${iface_cidr#*/}"
if [ -z "$lan_ip" ] || [ -z "$lan_prefix" ] || ! [[ "$lan_prefix" =~ ^[0-9]+$ ]]; then
  echo "ERROR: could not parse interface CIDR '$iface_cidr'"
  exit 1
fi

if ! validate_ipv4 "$lan_ip"; then
  echo "ERROR: detected invalid interface IP '$lan_ip'"
  exit 1
fi

if ! validate_ipv4 "$default_gateway"; then
  echo "ERROR: detected invalid default gateway '$default_gateway'"
  exit 1
fi

read -r lan_start lan_end <<< "$(cidr_bounds "$iface_cidr")"
macvlan_subnet="$(int_to_ip "$lan_start")/$lan_prefix"

range_prefix=28
if [ "$lan_prefix" -gt 28 ]; then
  range_prefix="$lan_prefix"
fi
range_size=$((1 << (32 - range_prefix)))
range_start=$((lan_end - (range_size - 1)))
range_end=$((range_start + range_size - 1))

if [ "$range_start" -lt "$lan_start" ]; then
  echo "ERROR: failed to derive a MACVLAN range inside detected subnet '$macvlan_subnet'"
  exit 1
fi

macvlan_ip_range="$(int_to_ip "$range_start")/$range_prefix"

if [ "$range_prefix" -eq "$lan_prefix" ]; then
  echo "WARN: detected LAN prefix /$lan_prefix is smaller than /28."
  echo "      MACVLAN_IP_RANGE is set to the full detected subnet: $macvlan_ip_range"
fi

host_candidate=$((range_start - 1))
if [ "$host_candidate" -le $((lan_start + 1)) ] || [ "$host_candidate" -ge "$lan_end" ]; then
  host_candidate=$((lan_end - 2))
fi

host_macvlan_ip=""
if host_macvlan_ip="$(find_free_ip_down "$host_candidate" $((lan_start + 1)))"; then
  :
else
  echo "ERROR: could not find a free HOST_MACVLAN_IP candidate in detected LAN subnet"
  exit 1
fi

pihole_first=$((range_start + 1))
pihole_last=$((range_end - 1))
if [ "$pihole_first" -gt "$pihole_last" ]; then
  echo "ERROR: MACVLAN range '$macvlan_ip_range' has no usable host IPs"
  exit 1
fi

pihole_macvlan_ip=""
if pihole_macvlan_ip="$(find_free_ip_up "$pihole_first" "$pihole_last" "$host_macvlan_ip")"; then
  :
else
  echo "ERROR: could not find a free PIHOLE_MACVLAN_IP candidate in $macvlan_ip_range"
  exit 1
fi

echo "=== Detected network values ==="
echo "LAN_PARENT=$default_iface"
echo "LAN_SUBNET=$macvlan_subnet"
echo "MACVLAN_SUBNET=$macvlan_subnet"
echo "MACVLAN_GATEWAY=$default_gateway"
echo "MACVLAN_IP_RANGE=$macvlan_ip_range"
echo "HOST_MACVLAN_IP=$host_macvlan_ip"
echo "PIHOLE_MACVLAN_IP=$pihole_macvlan_ip"
echo ""

if [ "$WRITE_MODE" != "true" ]; then
  echo "Dry-run only. No files changed."
  echo "Apply these values with:"
  echo "  bash scripts/env-macvlan-autofill.sh --write"
  exit 0
fi

if [ "$ASSUME_YES" != "true" ]; then
  read -rp "Write detected values to $ENV_FILE? [y/N]: " confirm
  case "$confirm" in
    y|Y|yes|YES)
      ;;
    *)
      echo "Cancelled. No changes written."
      exit 0
      ;;
  esac
fi

backup_file="${ENV_FILE}.bak.$(date +%Y%m%d-%H%M%S)"
cp "$ENV_FILE" "$backup_file"

env_set_key "LAN_PARENT" "$default_iface"
env_set_key "LAN_SUBNET" "$macvlan_subnet"
env_set_key "MACVLAN_SUBNET" "$macvlan_subnet"
env_set_key "MACVLAN_GATEWAY" "$default_gateway"
env_set_key "MACVLAN_IP_RANGE" "$macvlan_ip_range"
env_set_key "HOST_MACVLAN_IP" "$host_macvlan_ip"
env_set_key "PIHOLE_MACVLAN_IP" "$pihole_macvlan_ip"

echo "Updated $ENV_FILE"
echo "Backup saved to $backup_file"
