#!/bin/bash

set -euo pipefail

IP_CHECK_URL="https://ipinfo.io/ip"

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "FAIL: required command '$command_name' is not available"
    exit 1
  fi
}

get_host_ip() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --connect-timeout 5 --max-time 10 "$IP_CHECK_URL"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO- --timeout=10 "$IP_CHECK_URL"
  else
    echo ""
    return 1
  fi
}

container_exec_ip() {
  local container_name="$1"
  docker exec "$container_name" sh -c '
    if command -v curl >/dev/null 2>&1; then
      curl -fsSL --connect-timeout 5 --max-time 10 "$1"
    elif command -v wget >/dev/null 2>&1; then
      wget -qO- --timeout=10 "$1"
    else
      exit 1
    fi
  ' sh "$IP_CHECK_URL"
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

require_running_container gluetun
require_running_container qbittorrent

qbit_network_mode="$(docker inspect --format '{{.HostConfig.NetworkMode}}' qbittorrent)"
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

if [ "$qbit_network_mode" != "container:gluetun" ]; then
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