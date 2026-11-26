#!/bin/bash

# Script to re-export an existing WireGuard client's configuration and QR code

CONTAINER_NAME="wireguard"

if [ -z "$1" ]; then
    echo "Usage: ./show-client.sh CLIENT_NAME"
    echo "Example: ./show-client.sh john-laptop"
    exit 1
fi

CLIENT_NAME=$1

if [[ ! "$CLIENT_NAME" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "Error: invalid CLIENT_NAME."
    exit 1
fi

if ! docker exec "$CONTAINER_NAME" test -f "/config/clients/$CLIENT_NAME.conf" 2>/dev/null; then
    echo "Error: no configuration found for '$CLIENT_NAME'. Run ./list-clients.sh to see all clients."
    exit 1
fi

(umask 077; docker exec "$CONTAINER_NAME" cat "/config/clients/$CLIENT_NAME.conf" > "$CLIENT_NAME.conf")

echo "Scan this QR code with the WireGuard mobile app:"
docker exec "$CONTAINER_NAME" qrencode -t ansiutf8 -r "/config/clients/$CLIENT_NAME.conf"
echo ""
echo "✓ Configuration file written to: $CLIENT_NAME.conf"
