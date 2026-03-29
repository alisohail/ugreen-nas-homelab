#!/bin/bash

set -euo pipefail

failures=0
warnings=0
passes=0

pass() {
  echo "PASS: $1"
  passes=$((passes + 1))
}

warn() {
  echo "WARN: $1"
  warnings=$((warnings + 1))
}

fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

has_command() {
  command -v "$1" >/dev/null 2>&1
}

check_command_required() {
  local command_name="$1"
  local reason="$2"
  if has_command "$command_name"; then
    pass "command '$command_name' found ($reason)"
  else
    fail "command '$command_name' missing ($reason)"
  fi
}

check_command_optional() {
  local command_name="$1"
  local reason="$2"
  if has_command "$command_name"; then
    pass "command '$command_name' found ($reason)"
  else
    warn "command '$command_name' missing ($reason)"
  fi
}

echo "=== Host Compatibility Check (UGOS target) ==="

echo "[1/7] Base shell/runtime"
if [ "${BASH_VERSINFO[0]:-0}" -ge 4 ]; then
  pass "bash version ${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]} is compatible"
else
  fail "bash version is too old (need >= 4 for associative arrays in scripts)"
fi

if [ "$(uname -s)" = "Linux" ]; then
  pass "Linux host detected"
else
  warn "non-Linux host detected; this repo targets UGOS/Linux"
fi

echo "[2/7] Core command dependencies"
for c in awk grep cut sed tr find df chmod chown mktemp mv cp date ping ip seq realpath; do
  check_command_required "$c" "used by one or more helper scripts"
done

echo "[3/7] Docker and Compose"
check_command_required docker "all stack operations"
if has_command docker; then
  if docker info >/dev/null 2>&1; then
    pass "docker daemon reachable"
  else
    fail "docker daemon is not reachable by current user"
  fi

  if docker compose version >/dev/null 2>&1; then
    pass "docker compose plugin available"
  else
    fail "docker compose plugin missing (need 'docker compose')"
  fi

  if docker network ls >/dev/null 2>&1; then
    pass "docker network inspection available"
  else
    warn "docker network listing failed for current user"
  fi
fi

echo "[4/7] systemd/iproute capabilities"
check_command_required systemctl "macvlan install/uninstall scripts"
if has_command systemctl; then
  if systemctl list-unit-files >/dev/null 2>&1; then
    pass "systemctl operational"
  else
    warn "systemctl present but not operational for current user/session"
  fi
fi

if ip route show default | awk 'NR==1{exit 0} END{exit 1}'; then
  pass "default route detected"
else
  fail "no default route detected"
fi

if ip -4 -o addr show scope global | awk 'NR==1{exit 0} END{exit 1}'; then
  pass "global IPv4 address detected"
else
  fail "no global IPv4 address detected"
fi

echo "[5/7] Network/VPN support checks"
if [ -e /dev/net/tun ]; then
  pass "/dev/net/tun exists (VPN containers can use TUN)"
else
  warn "/dev/net/tun not found (Gluetun/Tailscale may fail)"
fi

if has_command curl || has_command wget; then
  pass "at least one HTTP client available (curl/wget)"
else
  fail "neither curl nor wget is available (health/leak scripts require one)"
fi

echo "[6/7] Privilege context"
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
  pass "running as root"
else
  warn "not running as root; macvlan install/uninstall scripts require sudo/root"
fi

echo "[7/7] Repo path assumptions"
if [ -f ./scripts/docker-compose-up.sh ] && [ -f ./compose/core.yml ]; then
  pass "running from repository root (expected layout found)"
else
  warn "not running from repository root; some relative-path commands may fail"
fi

echo ""
echo "Summary: PASS=$passes WARN=$warnings FAIL=$failures"

if [ "$failures" -gt 0 ]; then
  exit 1
fi

exit 0
