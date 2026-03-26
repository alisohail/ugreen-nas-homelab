#!/bin/bash

set -e

# Get script directory (so it works no matter where it's called from)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

echo "Loading environment from $ENV_FILE..."

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: .env file not found in $SCRIPT_DIR"
  exit 1
fi

# Load env variables
export $(grep -v '^#' "$ENV_FILE" | xargs)

INTERFACE_NAME="macvlan-host"

echo "Using:"
echo "  Parent interface: $LAN_PARENT"
echo "  Host macvlan IP: $HOST_MACVLAN_IP"
echo "  Subnet: $LAN_SUBNET"

# Extract CIDR (e.g., /24)
CIDR=$(echo "$LAN_SUBNET" | cut -d'/' -f2)

# Check if interface already exists
if ip link show "$INTERFACE_NAME" > /dev/null 2>&1; then
  echo "macvlan interface already exists. Skipping creation."
else
  echo "Creating macvlan interface..."
  ip link add "$INTERFACE_NAME" link "$LAN_PARENT" type macvlan mode bridge
fi

# Assign IP (clean + reassign to avoid duplicates)
echo "Assigning IP..."
ip addr flush dev "$INTERFACE_NAME" || true
ip addr add "${HOST_MACVLAN_IP}/${CIDR}" dev "$INTERFACE_NAME"

# Bring interface up
ip link set "$INTERFACE_NAME" up

echo "macvlan interface ready!"
