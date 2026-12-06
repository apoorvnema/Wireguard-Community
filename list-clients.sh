#!/bin/bash

# list-clients.sh - WireGuard client dashboard
# Shows every client with its status, VPN IP, last handshake, data transferred and real IP.
#
# WireGuard has no "sessions": a client counts as ACTIVE if it completed a handshake
# within the last 3 minutes (peers re-handshake every 2 minutes while traffic flows).
#
# Usage: ./list-clients.sh [--json]
#   --json   machine-readable output (used by the web GUI)

CONTAINER_NAME="wireguard"
ACTIVE_WINDOW=180
NOW=$(date +%s)
JSON=0
[ "$1" = "--json" ] && JSON=1

SERVER_CONF=$(docker exec "$CONTAINER_NAME" cat /config/wg_confs/wg0.conf 2>/dev/null)
WG_DUMP=$(docker exec "$CONTAINER_NAME" wg show wg0 dump 2>/dev/null)

if [ -z "$SERVER_CONF" ] || [ -z "$WG_DUMP" ]; then
    [ "$JSON" -eq 1 ] && { echo '{"error": "Could not read WireGuard state from the container"}'; exit 1; }
    echo -e "\033[31mError: Could not read WireGuard state from the '$CONTAINER_NAME' container. Is it running?\033[0m"
    exit 1
fi

human_bytes() {
    awk -v b="$1" 'BEGIN {
        split("B KiB MiB GiB TiB", u, " "); i = 1
        while (b >= 1024 && i < 5) { b /= 1024; i++ }
        printf (i == 1) ? "%d %s" : "%.1f %s", b, u[i]
    }'
}

human_ago() {
    local s=$1
    if   [ "$s" -lt 60 ];    then echo "${s}s ago"
    elif [ "$s" -lt 3600 ];  then echo "$((s / 60))m $((s % 60))s ago"
    elif [ "$s" -lt 86400 ]; then echo "$((s / 3600))h $((s % 3600 / 60))m ago"
    else                          echo "$((s / 86400))d $((s % 86400 / 3600))h ago"
    fi
}

# Live peer state: public-key -> endpoint / latest-handshake / rx / tx
declare -A ENDPOINT HANDSHAKE RX TX
while IFS=$'\t' read -r pub _psk endpoint _allowed hs rx tx _ka; do
    ENDPOINT[$pub]=$endpoint; HANDSHAKE[$pub]=$hs; RX[$pub]=$rx; TX[$pub]=$tx
done < <(echo "$WG_DUMP" | tail -n +2)

# Configured clients from wg0.conf: name|ip|public-key
CLIENTS=$(echo "$SERVER_CONF" | awk '
    /^### Client: / { name = $3; pub = ""; ip = "" }
    name && /^PublicKey/  { pub = $3 }
    name && /^AllowedIPs/ { ip = $3; sub(/\/32,?$/, "", ip) }
    /^### End: /    { if (name) print name "|" ip "|" pub; name = "" }
')

if [ "$JSON" -eq 1 ]; then
    total=0; active=0; sep=""
    printf '{"clients": ['
    while IFS='|' read -r name ip pub; do
        [ -z "$name" ] && continue
        total=$((total + 1))
        hs=${HANDSHAKE[$pub]:-0}
        endpoint=${ENDPOINT[$pub]:-"(none)"}
        [ "$endpoint" = "(none)" ] && endpoint=""
        status="OFFLINE"
        if [ "$hs" -gt 0 ] && [ $((NOW - hs)) -le $ACTIVE_WINDOW ]; then status="ACTIVE"; active=$((active + 1)); fi
        if [ "$hs" -gt 0 ]; then
            last=$(human_ago $((NOW - hs)))
            transfer="$(human_bytes "${TX[$pub]:-0}") / $(human_bytes "${RX[$pub]:-0}")"
        else
            last="Never"; transfer="---"
        fi
        printf '%s{"name": "%s", "status": "%s", "vpn_ip": "%s", "last_handshake": "%s", "rx_bytes": %d, "tx_bytes": %d, "transfer": "%s", "real_ip": "%s"}' \
            "$sep" "$name" "$status" "$ip" "$last" "${RX[$pub]:-0}" "${TX[$pub]:-0}" "$transfer" "$endpoint"
        sep=", "
    done <<< "$CLIENTS"
    printf '], "total": %d, "active": %d}\n' "$total" "$active"
    exit 0
fi

printf "\n\033[1;36m┌─────────────────────┬────────────┬─────────────────┬─────────────────────┬───────────────────────┬───────────────────────────┐\n"
printf "│ %-19s │ %-10s │ %-15s │ %-19s │ %-21s │ %-25s │\n" "CLIENT NAME" "STATUS" "VPN IP" "LAST HANDSHAKE" "DOWN / UP" "REAL IP"
printf "├─────────────────────┼────────────┼─────────────────┼─────────────────────┼───────────────────────┼───────────────────────────┤\033[0m\n"

total=0; active=0
while IFS='|' read -r name ip pub; do
    [ -z "$name" ] && continue
    total=$((total + 1))
    hs=${HANDSHAKE[$pub]:-0}
    endpoint=${ENDPOINT[$pub]:-"(none)"}
    [ "$endpoint" = "(none)" ] && endpoint="---"

    if [ "$hs" -gt 0 ]; then
        last=$(human_ago $((NOW - hs)))
        # Traffic from the server's point of view: client downloads = server tx
        transfer="$(human_bytes "${TX[$pub]:-0}") / $(human_bytes "${RX[$pub]:-0}")"
    else
        last="Never"
        transfer="---"
    fi

    if [ "$hs" -gt 0 ] && [ $((NOW - hs)) -le $ACTIVE_WINDOW ]; then
        active=$((active + 1))
        printf "│ \033[1m%-19s\033[0m │ \033[32m%-10s\033[0m │ %-15s │ %-19s │ %-21s │ %-25s │\n" "$name" "ACTIVE" "$ip" "$last" "$transfer" "$endpoint"
    else
        printf "│ %-19s │ \033[31m%-10s\033[0m │ %-15s │ %-19s │ %-21s │ %-25s │\n" "$name" "OFFLINE" "$ip" "$last" "$transfer" "$endpoint"
    fi
done <<< "$CLIENTS"

printf "\033[1;36m└─────────────────────┴────────────┴─────────────────┴─────────────────────┴───────────────────────┴───────────────────────────┘\033[0m\n"
printf "  Summary: Total: %d | Active: \033[32m%d\033[0m | Offline: \033[31m%d\033[0m\n\n" "$total" "$active" "$((total - active))"
