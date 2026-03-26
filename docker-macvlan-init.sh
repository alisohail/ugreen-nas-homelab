#!/bin/bash

set -e

# Get script directory (so it works no matter where it's called from)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

#########################
# INSTALL MODE
# Run with: sudo ./docker-macvlan-init.sh --install
# Installs itself as a systemd service that runs on every boot.
#########################
if [[ "$1" == "--install" ]]; then
  SERVICE_PATH="/etc/systemd/system/docker-macvlan-init.service"
  CURRENT_SCRIPT="$(realpath "${BASH_SOURCE[0]}")"

  echo "Writing systemd service to $SERVICE_PATH..."
  echo "  Script location: $CURRENT_SCRIPT"
  cat > "$SERVICE_PATH" <<EOF
[Unit]
Description=Create macvlan host bridge so the NAS can reach Pi-hole
After=network-online.target
Before=docker.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash $CURRENT_SCRIPT
ExecStop=/bin/bash -c 'ip link delete macvlan-host 2>/dev/null || true'

[Install]
WantedBy=multi-user.target
EOF

  echo "Enabling and starting service..."
  systemctl daemon-reload
  systemctl enable docker-macvlan-init.service
  systemctl start docker-macvlan-init.service

  echo ""
  echo "Done! Service status:"
  systemctl status docker-macvlan-init.service --no-pager
  exit 0
fi

#########################
# NORMAL MODE
# Sets up the macvlan host bridge interface.
#########################
STATUS_FILE="$SCRIPT_DIR/macvlan-status.log"
TIMESTAMP="$(date '+%Y-%m-%d %H:%M:%S')"

# Initialise status file with run header
echo "[$TIMESTAMP] macvlan setup started" > "$STATUS_FILE"

# log() — writes to both stdout and the status file
log() { echo "$1" | tee -a "$STATUS_FILE"; }

# On any error, append failure details to the status file then exit
trap 'log "[$TIMESTAMP] ERROR: macvlan setup FAILED at line $LINENO: $BASH_COMMAND"; log "  Run: journalctl -u docker-macvlan-init for full details."' ERR

log "Loading environment from $ENV_FILE..."

if [ ! -f "$ENV_FILE" ]; then
  log "[$TIMESTAMP] ERROR: .env file not found at $ENV_FILE"
  exit 1
fi

# Source env safely (handles values with spaces, special chars)
set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

# Validate required variables are present
for var in LAN_PARENT HOST_MACVLAN_IP LAN_SUBNET PIHOLE_MACVLAN_IP MACVLAN_IP_RANGE; do
  if [ -z "${!var}" ]; then
    log "[$TIMESTAMP] ERROR: required variable $var is not set in $ENV_FILE"
    exit 1
  fi
done

INTERFACE_NAME="macvlan-host"

log "Using:"
log "  Parent NIC    : $LAN_PARENT"
log "  Host IP       : $HOST_MACVLAN_IP"
log "  Subnet        : $LAN_SUBNET"
log "  Pi-hole IP    : $PIHOLE_MACVLAN_IP"
log "  macvlan range : $MACVLAN_IP_RANGE"

# Check for IP conflicts before doing anything
if ping -c 1 -W 1 "$HOST_MACVLAN_IP" >/dev/null 2>&1; then
  log "[$TIMESTAMP] ERROR: IP $HOST_MACVLAN_IP is already in use on the network — aborting."
  exit 1
fi

# Check if interface already exists
if ip link show "$INTERFACE_NAME" > /dev/null 2>&1; then
  log "Interface $INTERFACE_NAME already exists — skipping creation."
else
  log "Creating macvlan interface..."
  ip link add "$INTERFACE_NAME" link "$LAN_PARENT" type macvlan mode bridge
fi

# Assign IP using /32 — avoids claiming the whole subnet, preventing ARP/routing conflicts.
# The explicit route below handles reachability to the full macvlan range.
log "Assigning IP ${HOST_MACVLAN_IP}/32..."
ip addr flush dev "$INTERFACE_NAME" || true
ip addr add "${HOST_MACVLAN_IP}/32" dev "$INTERFACE_NAME"

# Bring interface up
ip link set "$INTERFACE_NAME" up

# Route the macvlan container range via this interface so the host can reach all macvlan IPs
log "Adding route for macvlan range ${MACVLAN_IP_RANGE}..."
ip route add "${MACVLAN_IP_RANGE}" dev "$INTERFACE_NAME" 2>/dev/null || \
  log "  Route already exists — skipping."

log "[$TIMESTAMP] OK: macvlan interface ready"
log "  Status file: $STATUS_FILE"
