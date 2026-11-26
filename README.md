# Docker WireGuard Server Setup

This repository contains scripts to easily set up a WireGuard VPN server using Docker containers. It supports multiple cloud providers and makes it simple to create, list and revoke clients, the same way [OpenVPN-Community](https://github.com/apoorvnema/OpenVPN-Community) does for OpenVPN.

It uses the [linuxserver/wireguard](https://github.com/linuxserver/docker-wireguard) Docker image (WireGuard has no official Docker image). The container runs in its "client mode": it brings up `wg0.conf` exactly as written, and the scripts in this repository manage that file and all client keys.

## Prerequisites

- Docker and Docker Compose installed on your server
- A Linux kernel with WireGuard support (5.6 or newer, which covers every current cloud image: Ubuntu 20.04+, Debian 11+, Amazon Linux 2023, ...)
- A cloud VM/instance with ports opened:
  - UDP 51820 (WireGuard)
- Bash shell environment

## Supported Cloud Providers

- Amazon Web Services (AWS)
- Google Cloud Platform (GCP)
- Microsoft Azure
- Oracle Cloud Infrastructure (OCI)
- DigitalOcean
- And others (manual IP input available)

## Quick Start

1. Clone this repository to your server:
   ```bash
   git clone https://github.com/apoorvnema/Wireguard-Community.git
   cd Wireguard-Community
   ```

2. Make the scripts executable:
   ```bash
   chmod +x setup-wireguard.sh create-client.sh revoke-client.sh list-clients.sh show-client.sh
   ```

3. Run the setup script:
   ```bash
   ./setup-wireguard.sh
   ```
   - Choose your cloud provider when prompted
   - The server keys and `wg0.conf` are generated and the container is started

   Optional settings can be passed as environment variables, for example:
   ```bash
   WG_PORT=51821 CLIENT_DNS="8.8.8.8" ./setup-wireguard.sh
   ```

   | Variable      | Default            | Meaning                                                     |
   |---------------|--------------------|-------------------------------------------------------------|
   | `WG_PORT`     | `51820`            | UDP port opened on the host                                 |
   | `VPN_SUBNET`  | `10.13.13`         | VPN subnet (`10.13.13.0/24`, server is `.1`)                 |
   | `CLIENT_DNS`  | `1.1.1.1, 1.0.0.1` | DNS servers used by clients                                 |
   | `ALLOWED_IPS` | `0.0.0.0/0, ::/0`  | Traffic routed through the VPN (default: all client traffic) |

4. Create a client:
   ```bash
   ./create-client.sh client-name
   ```
   Replace `client-name` with your desired client identifier (e.g., laptop, phone, etc.)

5. Find your client configuration:
   - The script will create a file named `client-name.conf` and print a QR code in the terminal
   - Transfer the file securely to your client device, or scan the QR code from the WireGuard mobile app

All traffic from clients is routed through the VPN by default, so no extra routing step is needed.

## Client Setup

1. Install a WireGuard client on your device:
   - **Windows/Mac/Linux**: [WireGuard](https://www.wireguard.com/install/)
   - **Android**: [WireGuard](https://play.google.com/store/apps/details?id=com.wireguard.android)
   - **iOS**: [WireGuard](https://apps.apple.com/app/wireguard/id1441195209)

2. Import the `.conf` file (or scan the QR code) in the WireGuard app

3. Activate the tunnel

## Management

All management changes are applied to the running server immediately; no restart is needed and other connected clients are not interrupted.

- To create additional clients:
  ```bash
  ./create-client.sh another-client
  ```

- To revoke a client (asks for confirmation, disconnects it immediately and deletes its keys and local `.conf` file):
  ```bash
  ./revoke-client.sh client-name
  ```
  Revocations are logged in `wireguard-data/clients/revoked.log`.

- To list all clients with their status (ACTIVE/OFFLINE), VPN IP, last handshake, data transferred and real IP:
  ```bash
  ./list-clients.sh
  ```
  WireGuard has no login sessions, so a client is shown as ACTIVE when it has completed a handshake in the last 3 minutes.

- To export an existing client's `.conf` file and QR code again:
  ```bash
  ./show-client.sh client-name
  ```

- Each client gets its own keys, VPN IP and `.conf` file
- Keep these files secure as they contain the keys needed to connect to your VPN

## Directory Structure After Setup

```
.
├── README.md
├── .env                       # PUID/PGID/port, written by setup-wireguard.sh
├── create-client.sh
├── docker-compose.yaml
├── list-clients.sh
├── revoke-client.sh
├── setup-wireguard.sh
├── show-client.sh
└── wireguard-data/
    ├── clients/
    │   ├── <client>.conf      # client configuration
    │   ├── <client>.png       # client QR code
    │   └── revoked.log
    ├── server/
    │   ├── privatekey-server
    │   ├── publickey-server
    │   └── server.env         # endpoint, subnet, DNS and AllowedIPs used for new clients
    └── wg_confs/
        └── wg0.conf           # server configuration with one [Peer] block per client
```

To change the endpoint or DNS for future clients, edit `wireguard-data/server/server.env`.

## Useful Commands

```bash
docker compose logs -f wireguard     # server logs
docker compose restart wireguard     # restart the server
docker exec wireguard wg show        # raw WireGuard status
```

(Use `docker-compose` instead of `docker compose` on older Docker installations.)

## Security Notes

- Keep `wireguard-data/` private; it contains the server private key and all client configurations
- Keep `.conf` files secure, and delete them from the server once delivered to the client
- Each client should have its own configuration
- Revoke the configuration of lost devices or departed users with `./revoke-client.sh`
- Every client also uses a preshared key for extra (post-quantum) protection

## Troubleshooting

- **`The wireguard module is not active` in the logs**: the host kernel lacks WireGuard. Use a kernel 5.6+ or install `wireguard` (e.g. `sudo apt install wireguard`) on the host, then `docker compose restart wireguard`.
- **Client connects but has no internet**: make sure UDP 51820 is open in the cloud firewall/security group, and that the client's `Endpoint` (in `server.env`) is the server's public IP.

## License

WireGuard is a registered trademark of Jason A. Donenfeld. This project uses the [linuxserver/wireguard](https://github.com/linuxserver/docker-wireguard) Docker image, which is licensed under the GNU General Public License v3.0 (GPL-3.0).

## Contributing

Feel free to open issues or submit pull requests for improvements.
