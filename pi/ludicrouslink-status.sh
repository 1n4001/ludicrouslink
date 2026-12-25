#!/bin/bash
set -euo pipefail

ENV_FILE=/etc/ludicrouslink.env
if [[ -f "$ENV_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$ENV_FILE"
fi

gateway="${AP_ADDRESS%%/*}"
echo "Tesla Wi-Fi:     ${AP_SSID:-LudicrousLink}"
echo "Tesla URL:       http://${gateway:-100.64.0.1}:${HTTP_PORT:-8080}"
echo "Pairing token:   ${LUDICROUSLINK_TOKEN:-<not set, sockets are open>}"
echo
echo "Addresses:"
ip -4 -br addr
echo
echo "Default route:"
ip -4 route show default || true
echo
if nft list table inet ludicrouslink >/dev/null 2>&1; then
    echo "NAT:"
    nft list table inet ludicrouslink
else
    echo "NAT: not installed (phone USB tether not seen yet)"
fi
