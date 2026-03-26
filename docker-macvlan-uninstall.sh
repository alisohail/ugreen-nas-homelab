#!/bin/bash

set -e

SERVICE_NAME="docker-macvlan-init"
SERVICE_PATH="/etc/systemd/system/${SERVICE_NAME}.service"
INTERFACE_NAME="macvlan-host"

echo "=== macvlan Uninstall ==="

# Stop the service if running
if systemctl is-active --quiet "$SERVICE_NAME"; then
  echo "Stopping service..."
  systemctl stop "$SERVICE_NAME"
else
  echo "Service is not running — skipping stop."
fi

# Disable so it no longer runs on boot
if systemctl is-enabled --quiet "$SERVICE_NAME" 2>/dev/null; then
  echo "Disabling service..."
  systemctl disable "$SERVICE_NAME"
else
  echo "Service is not enabled — skipping disable."
fi

# Remove the service file
if [ -f "$SERVICE_PATH" ]; then
  echo "Removing $SERVICE_PATH..."
  rm -f "$SERVICE_PATH"
else
  echo "Service file not found — skipping."
fi

# Reload systemd so it forgets the unit
systemctl daemon-reload
systemctl reset-failed "$SERVICE_NAME" 2>/dev/null || true

# Remove the macvlan host interface if it exists
if ip link show "$INTERFACE_NAME" > /dev/null 2>&1; then
  echo "Removing $INTERFACE_NAME interface..."
  ip link delete "$INTERFACE_NAME"
else
  echo "Interface $INTERFACE_NAME not found — skipping."
fi

echo ""
echo "Done. macvlan host bridge and systemd service have been removed."
echo "The NAS will no longer create the macvlan bridge on restart."
