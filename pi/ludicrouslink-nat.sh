#!/bin/bash
# Masquerade the Tesla Wi-Fi subnet out of the phone's USB ethernet tether.
# Safe to run more than once. Exits 0 when the phone is not plugged in yet.
set -euo pipefail

ENV_FILE=/etc/ludicrouslink.env
# shellcheck disable=SC1090
source "$ENV_FILE"

sysctl -w net.ipv4.ip_forward=1 >/dev/null

wan=""
for iface in /sys/class/net/*; do
    name="$(basename "$iface")"
    [[ "$name" == "$AP_IF" || "$name" == "lo" ]] && continue
    driver="$(basename "$(readlink -f "$iface/device/driver" 2>/dev/null)" 2>/dev/null || true)"
    case "$driver" in
        rndis_host|cdc_ncm|cdc_ether|cdc_subset) wan="$name"; break ;;
    esac
done

if [[ -z "$wan" ]]; then
    logger -t ludicrouslink "USB ethernet tether not up; NAT not applied"
    exit 0
fi

if ! ip -4 addr show dev "$wan" | grep -q 'inet '; then
    logger -t ludicrouslink "$wan has no IPv4 address yet"
    exit 0
fi

prefix="${AP_ADDRESS#*/}"
subnet="${AP_ADDRESS%%/*}"
# 100.64.0.1/24 -> 100.64.0.0/24
IFS=. read -r o1 o2 o3 _ <<<"$subnet"
case "$prefix" in
    24) network="${o1}.${o2}.${o3}.0/24" ;;
    *)
        echo "unsupported AP prefix /$prefix" >&2
        exit 1
        ;;
esac

nft delete table inet ludicrouslink 2>/dev/null || true
nft -f - <<EOF
table inet ludicrouslink {
    chain forward {
        type filter hook forward priority filter; policy drop;
        ct state established,related accept
        iifname "$AP_IF" oifname "$wan" accept
    }
    chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        ip saddr $network oifname "$wan" masquerade
    }
}
EOF

logger -t ludicrouslink "NAT ${network} via ${wan}"
echo "NAT ${network} via ${wan}"
