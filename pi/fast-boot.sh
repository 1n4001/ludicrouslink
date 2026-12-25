#!/bin/bash
# Shorten boot on a headless Pi used as the car gateway.
# Safe to run more than once. Takes effect on the next reboot.
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Run as root: sudo $0" >&2
    exit 1
fi

if [[ -f /boot/firmware/config.txt ]]; then
    BOOT=/boot/firmware
elif [[ -f /boot/config.txt ]]; then
    BOOT=/boot
else
    echo "No /boot/firmware/config.txt or /boot/config.txt; skipping firmware settings." >&2
    BOOT=""
fi

if [[ -n "$BOOT" ]]; then
    tmp="$(mktemp)"
    if grep -q '# BEGIN ludicrouslink-fastboot' "$BOOT/config.txt"; then
        awk '
            /# BEGIN ludicrouslink-fastboot/ { skip=1; next }
            /# END ludicrouslink-fastboot/ { skip=0; next }
            skip { next }
            { print }
        ' "$BOOT/config.txt" >"$tmp"
    else
        cp "$BOOT/config.txt" "$tmp"
    fi
    cat >>"$tmp" <<'EOF'

# BEGIN ludicrouslink-fastboot
disable_splash=1
boot_delay=0
boot_delay_ms=0
display_auto_detect=0
camera_auto_detect=0
dtparam=audio=off
dtoverlay=disable-bt
# END ludicrouslink-fastboot
EOF
    cat "$tmp" >"$BOOT/config.txt"
    rm -f "$tmp"

    if [[ -f "$BOOT/cmdline.txt" && ! -f "$BOOT/cmdline.txt.pre-ludicrouslink" ]]; then
        cp -a "$BOOT/cmdline.txt" "$BOOT/cmdline.txt.pre-ludicrouslink"
    fi
    if [[ -f "$BOOT/cmdline.txt" ]]; then
        read -r -a words <"$BOOT/cmdline.txt"
        keep=()
        for word in "${words[@]}"; do
            case "$word" in
                splash|quiet|logo.nologo|vt.global_cursor_default=*|loglevel=*) continue ;;
            esac
            keep+=("$word")
        done
        keep+=(quiet loglevel=1 logo.nologo vt.global_cursor_default=0)
        printf '%s\n' "${keep[*]}" >"$BOOT/cmdline.txt"
    fi
fi

# HDMI is off (display_auto_detect=0). Plug in a monitor only after deleting
# the ludicrouslink-fastboot block, or the console stays dark.

if command -v raspi-config >/dev/null 2>&1; then
    raspi-config nonint do_boot_splash 1 || true
    raspi-config nonint do_boot_wait 1 || true
fi

# NetworkManager-wait-online blocks multi-user until some interface is online.
# The phone tether is often absent when the car first powers the Pi.
for unit in \
    NetworkManager-wait-online.service \
    systemd-networkd-wait-online.service \
    bluetooth.service \
    hciuart.service \
    triggerhappy.service \
    triggerhappy.socket \
    ModemManager.service \
    wpa_supplicant.service \
    avahi-daemon.service \
    avahi-daemon.socket \
    cups.service \
    cups-browsed.service \
    dphys-swapfile.service \
    keyboard-setup.service \
    apt-daily.service \
    apt-daily.timer \
    apt-daily-upgrade.service \
    apt-daily-upgrade.timer \
    man-db.timer
do
    systemctl disable --now "$unit" >/dev/null 2>&1 || true
    systemctl mask "$unit" >/dev/null 2>&1 || true
done

if systemctl is-enabled NetworkManager.service >/dev/null 2>&1; then
    systemctl disable --now dhcpcd.service >/dev/null 2>&1 || true
    systemctl mask dhcpcd.service >/dev/null 2>&1 || true
fi

install -d -m 0755 /etc/systemd/journald.conf.d /etc/systemd/system.conf.d
cat >/etc/systemd/journald.conf.d/ludicrouslink.conf <<'EOF'
[Journal]
Storage=volatile
RuntimeMaxUse=16M
EOF
cat >/etc/systemd/system.conf.d/ludicrouslink-timeout.conf <<'EOF'
[Manager]
DefaultTimeoutStartSec=15s
DefaultTimeoutStopSec=10s
EOF

# SD-only boot order skips the USB and network-install probes. Leave the
# EEPROM alone when this system is not actually running from the SD card.
rootdev="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
case "$rootdev" in
    /dev/mmcblk*)
        if command -v rpi-eeprom-config >/dev/null 2>&1; then
            eeprom="$(mktemp)"
            if rpi-eeprom-config >"$eeprom"; then
                upsert() {
                    local key="$1" value="$2"
                    if grep -q "^${key}=" "$eeprom"; then
                        sed -i "s|^${key}=.*|${key}=${value}|" "$eeprom"
                    else
                        printf '%s=%s\n' "$key" "$value" >>"$eeprom"
                    fi
                }
                upsert BOOT_ORDER 0xf1
                upsert NET_INSTALL_ENABLED 0
                upsert NET_INSTALL_AT_POWER_ON 0
                if ! rpi-eeprom-config | cmp -s - "$eeprom"; then
                    if rpi-eeprom-config --apply "$eeprom"; then
                        echo "Bootloader set to SD-only. It applies on the next power cycle."
                    else
                        echo "Bootloader update failed. Other fast-boot settings still apply." >&2
                    fi
                fi
            fi
            rm -f "$eeprom"
        fi
        ;;
    *)
        echo "Root is ${rootdev:-unknown}, not an SD card. EEPROM boot order was not changed."
        ;;
esac

echo "Fast boot settings written. Reboot to use them."
echo "Undo the HDMI blank by deleting the ludicrouslink-fastboot block in ${BOOT:-/boot}/config.txt."
