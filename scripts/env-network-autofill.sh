#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$PROJECT_DIR/.env"

WRITE_MODE=false
ASSUME_YES=false

usage() {
  cat <<'EOF'
Auto-detect and fill network values in .env.

Usage:
  bash scripts/env-network-autofill.sh [--write] [--yes] [--env-file PATH]

Options:
  --write          Apply detected values to .env (default is dry-run)
  --yes            Skip confirmation prompt in --write mode
  --env-file PATH  Use a specific env file path (default: PROJECT_DIR/.env)
  -h, --help       Show this help

Updates these keys:
  PROXY_SUBNET
  INTERNAL_SUBNET
  VPN_SUBNET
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
- It checks Docker bridge subnets and reassigns PROXY/INTERNAL/VPN subnets if conflicts are found.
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

validate_cidr() {
  local cidr="$1"
  local ip prefix

  IFS=/ read -r ip prefix <<< "$cidr"
  if [ -z "$ip" ] || [ -z "$prefix" ] || [[ ! "$prefix" =~ ^[0-9]+$ ]]; then
    return 1
  fi
  if [ "$prefix" -lt 0 ] || [ "$prefix" -gt 32 ]; then
    return 1
  fi
  validate_ipv4 "$ip"
}

cidr_overlaps() {
  local left="$1"
  local right="$2"
  local left_start left_end right_start right_end

  read -r left_start left_end <<< "$(cidr_bounds "$left")"
  read -r right_start right_end <<< "$(cidr_bounds "$right")"

  if [ "$left_start" -le "$right_end" ] && [ "$right_start" -le "$left_end" ]; then
    return 0
  fi

  return 1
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

collect_external_docker_subnets() {
  local project_name network_id network_name subnet

  if ! command -v docker >/dev/null 2>&1; then
    return 0
  fi

  if ! docker info >/dev/null 2>&1; then
    return 0
  fi

  project_name="$(get_env_value COMPOSE_PROJECT_NAME)"
  if [ -z "$project_name" ]; then
    project_name="homelab"
  fi

  while IFS= read -r network_id; do
    [ -z "$network_id" ] && continue
    network_name="$(docker network inspect --format '{{.Name}}' "$network_id" 2>/dev/null || true)"

    case "$network_name" in
      "${project_name}_proxy"|"${project_name}_internal"|"${project_name}_vpn"|"${project_name}_macvlan")
        continue
        ;;
    esac

    while IFS= read -r subnet; do
      [ -z "$subnet" ] && continue
      if validate_cidr "$subnet"; then
        EXTERNAL_DOCKER_SUBNETS+=("$subnet")
      fi
    done < <(docker network inspect --format '{{range .IPAM.Config}}{{println .Subnet}}{{end}}' "$network_id" 2>/dev/null || true)
  done < <(docker network ls -q 2>/dev/null || true)
}

subnet_available() {
  local candidate="$1"
  local existing

  if ! validate_cidr "$candidate"; then
    return 1
  fi

  if cidr_overlaps "$candidate" "$macvlan_subnet"; then
    return 1
  fi

  for existing in "${SELECTED_DOCKER_SUBNETS[@]:-}"; do
    [ -z "$existing" ] && continue
    if cidr_overlaps "$candidate" "$existing"; then
      return 1
    fi
  done

  for existing in "${EXTERNAL_DOCKER_SUBNETS[@]:-}"; do
    [ -z "$existing" ] && continue
    if cidr_overlaps "$candidate" "$existing"; then
      return 1
    fi
  done

  return 0
}

find_next_free_private_subnet() {
  local second third candidate

  for second in $(seq 20 31); do
    for third in $(seq 0 255); do
      candidate="172.${second}.${third}.0/24"
      if subnet_available "$candidate"; then
        echo "$candidate"
        return 0
      fi
    done
  done

  for second in $(seq 16 19); do
    for third in $(seq 0 255); do
      candidate="172.${second}.${third}.0/24"
      if subnet_available "$candidate"; then
        echo "$candidate"
        return 0
      fi
    done
  done

  return 1
}

pick_docker_subnet() {
  local label="$1"
  local current="$2"
  local preferred="$3"

  if [ -n "$current" ] && subnet_available "$current"; then
    SELECTED_DOCKER_SUBNETS+=("$current")
    echo "$current"
    return 0
  fi

  if subnet_available "$preferred"; then
    SELECTED_DOCKER_SUBNETS+=("$preferred")
    echo "$preferred"
    return 0
  fi

  local fallback
  if fallback="$(find_next_free_private_subnet)"; then
    SELECTED_DOCKER_SUBNETS+=("$fallback")
    echo "$fallback"
    return 0
  fi

  echo "ERROR: could not find available subnet for $label" >&2
  return 1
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
require_command seq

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

# For homelab macvlan, normalize the subnet to /24 (standard for home networks)
# If the interface is /22 or similar, we still use /24 for docker/macvlan purposes
normalized_prefix=24
if [ "$lan_prefix" -gt 24 ]; then
  normalized_prefix="$lan_prefix"
fi
macvlan_subnet="$(int_to_ip "$lan_start")/$normalized_prefix"

EXTERNAL_DOCKER_SUBNETS=()
SELECTED_DOCKER_SUBNETS=()
collect_external_docker_subnets

range_prefix=28
if [ "$normalized_prefix" -gt 28 ]; then
  range_prefix="$normalized_prefix"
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

current_proxy_subnet="$(get_env_value PROXY_SUBNET)"
current_internal_subnet="$(get_env_value INTERNAL_SUBNET)"
current_vpn_subnet="$(get_env_value VPN_SUBNET)"

proxy_subnet="$(pick_docker_subnet "PROXY_SUBNET" "$current_proxy_subnet" "172.20.0.0/24")"
internal_subnet="$(pick_docker_subnet "INTERNAL_SUBNET" "$current_internal_subnet" "172.21.0.0/24")"
vpn_subnet="$(pick_docker_subnet "VPN_SUBNET" "$current_vpn_subnet" "172.22.0.0/24")"

echo "=== Detected network values ==="
echo "PROXY_SUBNET=$proxy_subnet"
echo "INTERNAL_SUBNET=$internal_subnet"
echo "VPN_SUBNET=$vpn_subnet"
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
  echo "  bash scripts/env-network-autofill.sh --write"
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
env_set_key "PROXY_SUBNET" "$proxy_subnet"
env_set_key "INTERNAL_SUBNET" "$internal_subnet"
env_set_key "VPN_SUBNET" "$vpn_subnet"
env_set_key "LAN_SUBNET" "$macvlan_subnet"
env_set_key "MACVLAN_SUBNET" "$macvlan_subnet"
env_set_key "MACVLAN_GATEWAY" "$default_gateway"
env_set_key "MACVLAN_IP_RANGE" "$macvlan_ip_range"
env_set_key "HOST_MACVLAN_IP" "$host_macvlan_ip"
env_set_key "PIHOLE_MACVLAN_IP" "$pihole_macvlan_ip"

echo "Updated $ENV_FILE"
echo "Backup saved to $backup_file"
