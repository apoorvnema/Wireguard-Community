#!/bin/bash

# Script to create WireGuard client configurations

CONTAINER_NAME="wireguard"

if [ -z "$1" ]; then
    echo "Usage: ./create-client.sh CLIENT_NAME"
    echo "Example: ./create-client.sh john-laptop"
    exit 1
fi

CLIENT_NAME=$1

if [[ ! "$CLIENT_NAME" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "Error: CLIENT_NAME may only contain letters, numbers, '-' and '_'."
    exit 1
fi

if ! docker exec "$CONTAINER_NAME" true 2>/dev/null; then
    echo "Error: the '$CONTAINER_NAME' container is not running. Run ./setup-wireguard.sh first."
    exit 1
fi

echo "Creating client configuration for: $CLIENT_NAME"

# Generate keys, pick the next free IP, add the peer to wg0.conf and apply it live (no restart needed)
docker exec -e CLIENT_NAME="$CLIENT_NAME" "$CONTAINER_NAME" bash -c '
set -e
umask 077
CONF=/config/wg_confs/wg0.conf
. /config/server/server.env

if grep -q "^### Client: ${CLIENT_NAME}$" "$CONF"; then
    echo "Error: a client named ${CLIENT_NAME} already exists."
    exit 1
fi

CLIENT_IP=""
for i in $(seq 2 254); do
    if ! grep -q "AllowedIPs = ${VPN_SUBNET}.${i}/32" "$CONF"; then
        CLIENT_IP="${VPN_SUBNET}.${i}"
        break
    fi
done
if [ -z "$CLIENT_IP" ]; then
    echo "Error: no free IP addresses left in ${VPN_SUBNET}.0/24."
    exit 1
fi

mkdir -p /config/clients
PRIV=$(wg genkey)
PUB=$(echo "$PRIV" | wg pubkey)
PSK=$(wg genpsk)

cat >> "$CONF" <<EOF
### Client: ${CLIENT_NAME}
[Peer]
# Created = $(date -u "+%Y-%m-%d %H:%M:%S UTC")
PublicKey = ${PUB}
PresharedKey = ${PSK}
AllowedIPs = ${CLIENT_IP}/32
### End: ${CLIENT_NAME}

EOF

cat > "/config/clients/${CLIENT_NAME}.conf" <<EOF
[Interface]
PrivateKey = ${PRIV}
Address = ${CLIENT_IP}/32
DNS = ${CLIENT_DNS}

[Peer]
PublicKey = $(cat /config/server/publickey-server)
PresharedKey = ${PSK}
Endpoint = ${SERVER_ENDPOINT}
AllowedIPs = ${ALLOWED_IPS}
PersistentKeepalive = 25
EOF

qrencode -o "/config/clients/${CLIENT_NAME}.png" < "/config/clients/${CLIENT_NAME}.conf"

# Apply the change to the running interface without dropping existing connections
wg syncconf wg0 <(wg-quick strip "$CONF")
echo "Assigned VPN IP: ${CLIENT_IP}"
' || exit 1

# Copy the client configuration to the current directory
(umask 077; docker exec "$CONTAINER_NAME" cat "/config/clients/$CLIENT_NAME.conf" > "$CLIENT_NAME.conf")

echo ""
echo "Scan this QR code with the WireGuard mobile app:"
docker exec "$CONTAINER_NAME" qrencode -t ansiutf8 -r "/config/clients/$CLIENT_NAME.conf"

echo ""
echo "✓ Client configuration created successfully!"
echo "✓ Configuration file: $CLIENT_NAME.conf"
echo "✓ QR code image: wireguard-data/clients/$CLIENT_NAME.png"
echo ""
echo "Send this .conf file to your client and import it into the WireGuard app,"
echo "or scan the QR code above from a phone."
echo ""
echo "WireGuard clients:"
echo "  - Windows/Mac: WireGuard (wireguard.com/install)"
echo "  - Linux: wireguard-tools (wg-quick up ./$CLIENT_NAME.conf)"
echo "  - Android/iOS: WireGuard app"
