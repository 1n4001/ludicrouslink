#!/bin/bash
# Wait until hostapd has finished resetting wlan0 and ap-post has addressed it.
set -euo pipefail

# shellcheck disable=SC1091
source /etc/ludicrouslink.env

for _ in $(seq 1 20); do
    if ip -4 addr show dev "$AP_IF" | grep -q 'inet '; then
        exit 0
    fi
    sleep 0.3
done
echo "timed out waiting for an address on $AP_IF" >&2
exit 1
