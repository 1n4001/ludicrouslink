#!/bin/bash
# hostapd resets wlan0 as it starts, so the address is assigned here.
set -euo pipefail

ENV_FILE=/etc/ludicrouslink.env
# shellcheck disable=SC1090
source "$ENV_FILE"

ip addr replace "$AP_ADDRESS" dev "$AP_IF"
iw dev "$AP_IF" set power_save off || true
