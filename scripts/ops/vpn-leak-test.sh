#!/bin/bash

set -euo pipefail

# Primary IP-check endpoint; override with IP_CHECK_URL env var if needed.
IP_CHECK_URL="${IP_CHECK_URL:-https://ipinfo.io/ip}"
# Internal ordered list of endpoints: primary first, then fallbacks.
_IP_CHECK_URLS=("$IP_CHECK_URL" "https://api.ipify.org" "https://icanhazip.com")

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "FAIL: required command '$command_name' is not available"
    exit 1
  fi
}

# Try each URL in order; return the first non-empty response.
get_host_ip() {
  if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    echo "FAIL: neither curl nor wget is available on the host; at least one is required for IP lookup" >&2
    return 1
  fi
  local url result
  for url in "${_IP_CHECK_URLS[@]}"; do
    result=""
    if command -v curl >/dev/null 2>&1; then
      result="$(curl -fsSL --connect-timeout 5 --max-time 10 "$url" 2>/dev/null || true)"
    elif command -v wget >/dev/null 2>&1; then
      result="$(wget -qO- --timeout=10 "$url" 2>/dev/null || true)"
    fi
    if [ -n "$result" ]; then
      echo "$result"
      return 0
    fi
  done
  echo ""
  return 1
}

container_exec_ip() {
  local container_name="$1"
  local url result
  for url in "${_IP_CHECK_URLS[@]}"; do
    result="$(docker exec "$container_name" sh -c '
      if command -v curl >/dev/null 2>&1; then
        curl -fsSL --connect-timeout 5 --max-time 10 "$1" 2>/dev/null
      elif command -v wget >/dev/null 2>&1; then
        wget -qO- --timeout=10 "$1" 2>/dev/null
      else
        exit 1
      fi
    ' sh "$url" 2>/dev/null || true)"
    if [ -n "$result" ]; then
      echo "$result"
      return 0
    fi
  done
  echo ""
  return 1
}

require_running_container() {
  local container_name="$1"
  local state
  state="$(docker inspect --format '{{.State.Status}}' "$container_name" 2>/dev/null || true)"
  if [ "$state" != "running" ]; then
    echo "FAIL: container '$container_name' is not running"
    exit 1
  fi
}

require_command docker
require_command awk
require_command tr

require_running_container gluetun
require_running_container qbittorrent

qbit_network_mode="$(docker inspect --format '{{.HostConfig.NetworkMode}}' qbittorrent)"
gluetun_id="$(docker inspect --format '{{.Id}}' gluetun)"
gluetun_health="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' gluetun)"
qbit_health="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' qbittorrent)"
firewall_subnets="$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' gluetun \
  | awk -F'=' '$1=="FIREWALL_OUTBOUND_SUBNETS" {print $2}' \
  | tr -d '[:space:]')"

host_ip="$(get_host_ip | tr -d '[:space:]' || true)"
gluetun_ip="$(container_exec_ip gluetun | tr -d '[:space:]' || true)"
qbit_ip="$(container_exec_ip qbittorrent | tr -d '[:space:]' || true)"

echo "=== VPN Leak Test ==="
echo "Host public IP      : ${host_ip:-unavailable}"
echo "Gluetun public IP   : ${gluetun_ip:-unavailable}"
echo "qBittorrent IP      : ${qbit_ip:-unavailable}"
echo "qBittorrent network : $qbit_network_mode"
echo "Gluetun health      : $gluetun_health"
echo "qBittorrent health  : $qbit_health"
echo "Firewall subnets    : ${firewall_subnets:-missing}"
echo ""

if [ -z "$host_ip" ] || [ -z "$gluetun_ip" ] || [ -z "$qbit_ip" ]; then
  echo "FAIL: could not retrieve one or more public IP addresses"
  exit 1
fi

if [ "$qbit_network_mode" != "container:$gluetun_id" ] && [ "$qbit_network_mode" != "container:gluetun" ]; then
  echo "FAIL: qBittorrent is not using Gluetun's network namespace"
  exit 1
fi

if [ -z "$firewall_subnets" ]; then
  echo "FAIL: Gluetun is missing FIREWALL_OUTBOUND_SUBNETS"
  exit 1
fi

if [ "$gluetun_ip" != "$qbit_ip" ]; then
  echo "FAIL: qBittorrent public IP does not match Gluetun public IP"
  exit 1
fi

if [ "$host_ip" = "$qbit_ip" ]; then
  echo "FAIL: qBittorrent public IP matches the host public IP"
  exit 1
fi

if [ "$gluetun_health" != "healthy" ]; then
  echo "FAIL: Gluetun is not healthy"
  exit 1
fi

echo "PASS: qBittorrent is egressing through Gluetun and not your host public IP"