#!/bin/bash

# WireGuard Setup Script
# Sets up a WireGuard server in Docker (linuxserver/wireguard image) on any cloud VM.
#
# Optional environment overrides:
#   WG_PORT      UDP port exposed on the host        (default: 51820)
#   VPN_SUBNET   First three octets of the VPN subnet (default: 10.13.13 -> 10.13.13.0/24)
#   CLIENT_DNS   DNS servers pushed to clients        (default: 1.1.1.1, 1.0.0.1)
#   ALLOWED_IPS  Traffic routed through the VPN       (default: 0.0.0.0/0, ::/0 = everything)

set -e

IMAGE="linuxserver/wireguard:latest"
WG_PORT="${WG_PORT:-51820}"
VPN_SUBNET="${VPN_SUBNET:-10.13.13}"
CLIENT_DNS="${CLIENT_DNS:-1.1.1.1, 1.0.0.1}"
ALLOWED_IPS="${ALLOWED_IPS:-0.0.0.0/0, ::/0}"

echo "=== WireGuard Setup Script ==="

# Use "docker compose" (v2) if available, otherwise fall back to "docker-compose"
if docker compose version >/dev/null 2>&1; then
    COMPOSE="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
    COMPOSE="docker-compose"
else
    echo "Error: Docker Compose is not installed."
    exit 1
fi

if [ -f wireguard-data/wg_confs/wg0.conf ]; then
    echo "Error: wireguard-data/wg_confs/wg0.conf already exists - the server is already set up."
    echo "To start over, stop the container and delete the wireguard-data/ directory first."
    exit 1
fi

# Function to get public IP based on cloud provider
get_public_ip() {
    local provider=$1
    case $provider in
        "aws")
            curl -s http://checkip.amazonaws.com
            ;;
        "gcp")
            curl -s -H "Metadata-Flavor: Google" http://metadata.google.internal/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip
            ;;
        "azure")
            curl -s -H Metadata:true --noproxy "*" "http://169.254.169.254/metadata/instance/network/interface/0/ipv4/ipAddress/0/publicIpAddress?api-version=2021-02-01&format=text"
            ;;
        "oci")
            curl -s http://169.254.169.254/opc/v1/vnics/0/publicIp
            ;;
        "digitalocean")
            curl -s http://169.254.169.254/metadata/v1/interfaces/public/0/ipv4/address
            ;;
        *)
            echo ""
            return 1
            ;;
    esac
}

# Ask for cloud provider
echo "Please select your cloud provider:"
echo "1) AWS (Amazon Web Services)"
echo "2) GCP (Google Cloud Platform)"
echo "3) Azure (Microsoft Azure)"
echo "4) OCI (Oracle Cloud Infrastructure)"
echo "5) DigitalOcean"
echo "6) Other (manual input)"
read -p "Enter choice (1-6): " choice

case $choice in
    1) provider="aws" ;;
    2) provider="gcp" ;;
    3) provider="azure" ;;
    4) provider="oci" ;;
    5) provider="digitalocean" ;;
    6) provider="manual" ;;
    *)
        echo "Invalid choice. Exiting."
        exit 1
        ;;
esac

if [ "$provider" = "manual" ]; then
    read -p "Please enter your server's public IP address (or DNS name): " PUBLIC_IP
else
    PUBLIC_IP=$(get_public_ip $provider || true)
    if [ -z "$PUBLIC_IP" ]; then
        echo "Could not automatically detect IP. Please enter manually:"
        read -p "Server's public IP address (or DNS name): " PUBLIC_IP
    fi
fi

if [ -z "$PUBLIC_IP" ]; then
    echo "No public IP provided. Exiting."
    exit 1
fi

echo "Using Public IP: $PUBLIC_IP"

# Create directory structure and .env (container runs as the current user so files stay readable)
mkdir -p wireguard-data
cat > .env <<EOF
PUID=$(id -u)
PGID=$(id -g)
TZ=${TZ:-Etc/UTC}
WG_PORT=${WG_PORT}
EOF

# Step 1: Generate server keys and wg0.conf
echo "Step 1: Generating server keys and configuration..."
docker run --rm -v "$PWD/wireguard-data:/config" \
    -e PUBLIC_IP="$PUBLIC_IP" -e WG_PORT="$WG_PORT" -e VPN_SUBNET="$VPN_SUBNET" \
    -e CLIENT_DNS="$CLIENT_DNS" -e ALLOWED_IPS="$ALLOWED_IPS" \
    --entrypoint bash "$IMAGE" -c '
set -e
umask 077
mkdir -p /config/server /config/wg_confs /config/clients
wg genkey | tee /config/server/privatekey-server | wg pubkey > /config/server/publickey-server

cat > /config/server/server.env <<EOF
SERVER_ENDPOINT="${PUBLIC_IP}:${WG_PORT}"
VPN_SUBNET="${VPN_SUBNET}"
CLIENT_DNS="${CLIENT_DNS}"
ALLOWED_IPS="${ALLOWED_IPS}"
EOF

cat > /config/wg_confs/wg0.conf <<EOF
[Interface]
Address = ${VPN_SUBNET}.1/24
ListenPort = 51820
PrivateKey = $(cat /config/server/privatekey-server)
PostUp = iptables -A FORWARD -i %i -j ACCEPT; iptables -A FORWARD -o %i -j ACCEPT; iptables -t nat -A POSTROUTING -o eth+ -j MASQUERADE
PostDown = iptables -D FORWARD -i %i -j ACCEPT; iptables -D FORWARD -o %i -j ACCEPT; iptables -t nat -D POSTROUTING -o eth+ -j MASQUERADE

EOF
'

# Step 2: Start the WireGuard server
echo "Step 2: Starting WireGuard server..."
$COMPOSE up -d wireguard

echo ""
echo "=== WireGuard Server is Running! ==="
echo ""
echo "To create a client configuration, run:"
echo "  ./create-client.sh CLIENT_NAME"
echo ""
echo "Server IP: $PUBLIC_IP"
echo "Server Port: $WG_PORT/udp"
echo ""
echo "Make sure to open port $WG_PORT/udp in your cloud firewall / security group!"
