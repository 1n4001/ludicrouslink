#!/bin/bash
# Bring wlan0 up before hostapd. The address is added after hostapd starts;
# hostapd resets the interface and would drop an address assigned here.
set -euo pipefail

ENV_FILE=/etc/ludicrouslink.env
# shellcheck disable=SC1090
source "$ENV_FILE"

rfkill unblock wifi || true
iw reg set "$AP_COUNTRY" || true
ip link set "$AP_IF" up
