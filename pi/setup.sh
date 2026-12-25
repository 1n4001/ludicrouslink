#!/bin/bash
# Configure a Raspberry Pi as the LudicrousLink gateway in a Tesla.
# Wi-Fi AP at 100.64.0.1 for the car, NAT out through the phone's USB tether.
set -euo pipefail

# 8 characters from a keyboard-safe alphabet, shown as ABCD-EFGH.
# 256 is divisible by 32, so a random byte has no modulo bias.
gen_pair_token() {
    local alphabet=ABCDEFGHJKLMNPQRSTUVWXYZ23456789
    local raw i hex dec idx out=""
    raw="$(openssl rand -hex 8)"
    for i in 0 1 2 3 4 5 6 7; do
        hex="${raw:i*2:2}"
        dec=$((16#$hex))
        idx=$((dec % 32))
        out+="${alphabet:idx:1}"
    done
    printf '%s-%s\n' "${out:0:4}" "${out:4:4}"
}

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Run as root: sudo $0" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")" && pwd)"
ENV_DEST=/etc/ludicrouslink.env
YES=0
[[ "${1:-}" == "--yes" ]] && YES=1

if [[ -f "$ENV_DEST" ]]; then
    # shellcheck disable=SC1090
    source "$ENV_DEST"
fi

AP_IF="${AP_IF:-wlan0}"
AP_SSID="${AP_SSID:-LudicrousLink}"
AP_COUNTRY="${AP_COUNTRY:-US}"
AP_BAND="${AP_BAND:-5}"
AP_CHANNEL="${AP_CHANNEL:-36}"
AP_ADDRESS="${AP_ADDRESS:-100.64.0.1/24}"
DHCP_START="${DHCP_START:-100.64.0.50}"
DHCP_END="${DHCP_END:-100.64.0.150}"
HTTP_PORT="${HTTP_PORT:-8080}"

if [[ -z "${AP_PASSWORD:-}" ]]; then
    AP_PASSWORD="$(openssl rand -hex 8)"
fi
if [[ -z "${LUDICROUSLINK_TOKEN:-}" ]]; then
    LUDICROUSLINK_TOKEN="$(gen_pair_token)"
fi

case "$AP_BAND" in
    5) HW_MODE=a ;;
    2.4|24) HW_MODE=g ;;
    *)
        echo "AP_BAND must be 5 or 2.4" >&2
        exit 1
        ;;
esac

if ip -4 route get 1.1.1.1 2>/dev/null | grep -q "dev ${AP_IF}"; then
    echo "${AP_IF} is the current default route. Turning it into an access point drops that link."
    if [[ "$YES" -ne 1 ]]; then
        if [[ -t 0 ]]; then
            read -r -p "Continue? [y/N] " answer
            [[ "$answer" == "y" || "$answer" == "Y" ]] || exit 1
        else
            echo "Re-run with --yes to continue anyway." >&2
            exit 1
        fi
    fi
fi

export DEBIAN_FRONTEND=noninteractive
# Mask the packaged units before apt starts them. They would bind wlan0 and port 53.
mkdir -p /etc/systemd/system
ln -sf /dev/null /etc/systemd/system/hostapd.service
ln -sf /dev/null /etc/systemd/system/dnsmasq.service
systemctl daemon-reload
apt-get update
apt-get install -y hostapd dnsmasq nftables iw rfkill openssl

install -d -m 0755 /etc/ludicrouslink /usr/local/sbin /opt/ludicrouslink

umask 077
cat >"$ENV_DEST" <<EOF
AP_IF=${AP_IF}
AP_SSID=${AP_SSID}
AP_PASSWORD=${AP_PASSWORD}
AP_COUNTRY=${AP_COUNTRY}
AP_BAND=${AP_BAND}
AP_CHANNEL=${AP_CHANNEL}
AP_ADDRESS=${AP_ADDRESS}
DHCP_START=${DHCP_START}
DHCP_END=${DHCP_END}
HTTP_PORT=${HTTP_PORT}
LUDICROUSLINK_TOKEN=${LUDICROUSLINK_TOKEN}
EOF
chmod 600 "$ENV_DEST"
printf 'LUDICROUSLINK_TOKEN=%s\n' "$LUDICROUSLINK_TOKEN" >/etc/ludicrouslink/gateway.env
chmod 600 /etc/ludicrouslink/gateway.env

GATEWAY="${AP_ADDRESS%%/*}"

cat >/etc/ludicrouslink/hostapd.conf <<EOF
interface=${AP_IF}
driver=nl80211
ssid=${AP_SSID}
country_code=${AP_COUNTRY}
ieee80211d=1
ieee80211n=1
wmm_enabled=1
hw_mode=${HW_MODE}
channel=${AP_CHANNEL}
auth_algs=1
wpa=2
wpa_passphrase=${AP_PASSWORD}
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
ignore_broadcast_ssid=0
EOF
chmod 600 /etc/ludicrouslink/hostapd.conf

cat >/etc/ludicrouslink/dnsmasq.conf <<EOF
interface=${AP_IF}
bind-interfaces
except-interface=lo
dhcp-range=${DHCP_START},${DHCP_END},255.255.255.0,12h
dhcp-option=option:router,${GATEWAY}
dhcp-option=option:dns-server,${GATEWAY}
server=1.1.1.1
server=9.9.9.9
no-resolv
no-hosts
domain-needed
bogus-priv
dhcp-authoritative
EOF

cat >/etc/sysctl.d/99-ludicrouslink.conf <<'EOF'
net.ipv4.ip_forward=1
net.ipv4.conf.all.rp_filter=2
net.ipv4.conf.default.rp_filter=2
EOF
sysctl --system >/dev/null

install -m 0755 "$ROOT/ap-prepare.sh" /usr/local/sbin/ludicrouslink-ap-prepare
install -m 0755 "$ROOT/ap-post.sh" /usr/local/sbin/ludicrouslink-ap-post
install -m 0755 "$ROOT/ap-stop.sh" /usr/local/sbin/ludicrouslink-ap-stop
install -m 0755 "$ROOT/dhcp-wait.sh" /usr/local/sbin/ludicrouslink-dhcp-wait
install -m 0755 "$ROOT/ludicrouslink-nat.sh" /usr/local/sbin/ludicrouslink-nat
install -m 0755 "$ROOT/ludicrouslink-status.sh" /usr/local/sbin/ludicrouslink-status

# The packaged units bind port 53 and wlan0 on their own. Ours replace them.
systemctl disable --now hostapd dnsmasq 2>/dev/null || true
systemctl mask hostapd dnsmasq 2>/dev/null || true

install -m 0644 "$ROOT/systemd/ludicrouslink-ap.service" /etc/systemd/system/ludicrouslink-ap.service
install -m 0644 "$ROOT/systemd/ludicrouslink-dhcp.service" /etc/systemd/system/ludicrouslink-dhcp.service
install -m 0644 "$ROOT/systemd/ludicrouslink-nat.service" /etc/systemd/system/ludicrouslink-nat.service
sed "s/-http 8080/-http ${HTTP_PORT}/" "$ROOT/systemd/ludicrouslink.service" \
    >/etc/systemd/system/ludicrouslink.service

install -m 0644 "$ROOT/udev/99-ludicrouslink-usb.rules" /etc/udev/rules.d/99-ludicrouslink-usb.rules
udevadm control --reload

install -d -m 0755 /etc/NetworkManager/dispatcher.d /etc/NetworkManager/conf.d
install -m 0755 "$ROOT/dispatcher/90-ludicrouslink-nat" /etc/NetworkManager/dispatcher.d/90-ludicrouslink-nat
cat >/etc/NetworkManager/conf.d/ludicrouslink-unmanaged.conf <<EOF
[device]
match-device=interface-name:${AP_IF}
managed=0
EOF

if [[ -f /etc/dhcpcd.conf ]] && ! grep -q "denyinterfaces ${AP_IF}" /etc/dhcpcd.conf; then
    echo "denyinterfaces ${AP_IF}" >>/etc/dhcpcd.conf
fi

install -d -m 0750 /etc/NetworkManager/system-connections
cat >/etc/NetworkManager/system-connections/ludicrouslink-phone.nmconnection <<'EOF'
[connection]
id=ludicrouslink-phone
type=ethernet
autoconnect=true

[match]
driver=rndis_host;cdc_ncm;cdc_ether;

[ipv4]
method=auto

[ipv6]
method=disabled
EOF
chmod 600 /etc/NetworkManager/system-connections/ludicrouslink-phone.nmconnection

if systemctl is-active --quiet NetworkManager; then
    nmcli dev set "$AP_IF" managed no 2>/dev/null || true
    systemctl reload NetworkManager || true
fi

if ! id ludicrouslink >/dev/null 2>&1; then
    useradd --system --home-dir /opt/ludicrouslink --shell /usr/sbin/nologin ludicrouslink
fi
install -d -o ludicrouslink -g ludicrouslink /opt/ludicrouslink

REPO_ROOT="$(cd "$ROOT/.." && pwd)"
bin=""
if [[ -x "$REPO_ROOT/backend/ludicrouslink" ]]; then
    bin="$REPO_ROOT/backend/ludicrouslink"
elif [[ -x "$REPO_ROOT/backend/backend" ]]; then
    bin="$REPO_ROOT/backend/backend"
fi
if [[ -n "$bin" && -d "$REPO_ROOT/backend/public" ]]; then
    install -o ludicrouslink -g ludicrouslink -m 0755 "$bin" /opt/ludicrouslink/ludicrouslink
    rm -rf /opt/ludicrouslink/public
    cp -a "$REPO_ROOT/backend/public" /opt/ludicrouslink/public
    chown -R ludicrouslink:ludicrouslink /opt/ludicrouslink/public
fi

if command -v raspi-config >/dev/null 2>&1; then
    raspi-config nonint do_wifi_country "$AP_COUNTRY" || true
fi

bash "$ROOT/fast-boot.sh"

systemctl daemon-reload
systemctl enable ludicrouslink-ap.service ludicrouslink-dhcp.service ludicrouslink-nat.service
if ! systemctl restart ludicrouslink-ap.service; then
    echo "Access point did not start. Check: journalctl -u ludicrouslink-ap -u ludicrouslink-dhcp" >&2
fi
systemctl restart ludicrouslink-nat.service || true

if [[ -x /opt/ludicrouslink/ludicrouslink ]]; then
    systemctl enable --now ludicrouslink.service
else
    echo
    echo "Gateway binary is not installed yet. On the Pi, from this repo:"
    echo "  ./gradlew :backend:copyFrontend"
    echo "  (cd backend && CGO_ENABLED=0 go build -o ludicrouslink .)"
    echo "  sudo ./pi/setup.sh"
fi

echo
echo "Tesla joins Wi-Fi \"${AP_SSID}\"  password: ${AP_PASSWORD}"
echo "Pairing token: ${LUDICROUSLINK_TOKEN}"
echo "Type that token into the phone and the Tesla browser. Dashes are optional."
echo "In the Tesla browser open  http://${GATEWAY}:${HTTP_PORT}"
echo "Password is stored in ${ENV_DEST}"
echo "Phone USB tether: plug the phone into a USB-A port, then run ludicrouslink-status"
