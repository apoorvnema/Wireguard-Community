#!/bin/bash

# Script to revoke WireGuard clients

CONTAINER_NAME="wireguard"

# Usage: ./revoke-client.sh [-y] CLIENT_NAME   (-y skips the confirmation prompt)
ASSUME_YES=0
if [ "$1" = "-y" ] || [ "$1" = "--yes" ]; then
    ASSUME_YES=1
    shift
fi

if [ -z "$1" ]; then
    echo "Usage: ./revoke-client.sh [-y] CLIENT_NAME"
    echo "Example: ./revoke-client.sh john-laptop"
    exit 1
fi

CLIENT_NAME=$1

if [[ ! "$CLIENT_NAME" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "Error: invalid CLIENT_NAME."
    exit 1
fi

if ! docker exec "$CONTAINER_NAME" true 2>/dev/null; then
    echo "Error: the '$CONTAINER_NAME' container is not running."
    exit 1
fi

if ! docker exec "$CONTAINER_NAME" grep -q "^### Client: $CLIENT_NAME$" /config/wg_confs/wg0.conf; then
    echo "Error: no client named '$CLIENT_NAME' found. Run ./list-clients.sh to see all clients."
    exit 1
fi

echo "Revoking client: $CLIENT_NAME"

# Warn the user
if [ "$ASSUME_YES" -ne 1 ]; then
    read -p "Are you sure you want to revoke $CLIENT_NAME? (y/n) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "Revocation cancelled."
        exit 1
    fi
fi

# Remove the peer from wg0.conf, apply it live (disconnects the client immediately)
# and delete the client's keys/config from the server
docker exec -e CLIENT_NAME="$CLIENT_NAME" "$CONTAINER_NAME" bash -c '
set -e
CONF=/config/wg_confs/wg0.conf
PUB=$(sed -n "/^### Client: ${CLIENT_NAME}$/,/^### End: ${CLIENT_NAME}$/p" "$CONF" | awk -F" = " "/^PublicKey/ {print \$2}")
sed -i "/^### Client: ${CLIENT_NAME}$/,/^### End: ${CLIENT_NAME}$/d" "$CONF"
sed -i "/^$/N;/^\n$/D" "$CONF"   # collapse the blank lines left behind
wg syncconf wg0 <(wg-quick strip "$CONF")
rm -f "/config/clients/${CLIENT_NAME}.conf" "/config/clients/${CLIENT_NAME}.png"
echo "$(date -u "+%Y-%m-%d %H:%M:%S UTC") ${CLIENT_NAME} ${PUB}" >> /config/clients/revoked.log
' || exit 1

# Remove the local config file if it exists
if [ -f "$CLIENT_NAME.conf" ]; then
    rm "$CLIENT_NAME.conf"
    echo "✓ Local configuration file $CLIENT_NAME.conf removed."
fi

echo ""
echo "✓ Client '$CLIENT_NAME' has been revoked."
echo "✓ The client will no longer be able to connect (change applied immediately, no restart needed)."
echo "✓ Logged in wireguard-data/clients/revoked.log"
