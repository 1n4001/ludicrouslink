# Raspberry Pi in a Tesla

The Pi is the gateway. The Tesla joins the Pi's Wi-Fi and opens the viewer. The phone is plugged into the Pi and shares its connection with **USB tethering** (USB ethernet). The Pi NATs the car out through that link. Audio stays on the car's Bluetooth connection to the phone. It is not sent to the browser.

```
phone  --USB ethernet tether-->  Raspberry Pi  --Wi-Fi-->  Tesla browser
        (mobile data)            100.64.0.1:8080
```

Use a **Pi 4 or Pi 5** with its own power supply. The phone does not power the Pi. Plug the phone into a USB-A port, not the Pi's USB-C power port. A Pi Zero's USB port is the wrong role for phone tethering unless you add a host adapter and separate power.

`prototyping/pi-gateway/` is the old RTMP stack. Do not use those scripts.

## Why the address is 100.64.0.1

The Tesla browser will not open a normal LAN address (`192.168.x.x`, `10.x.x.x`). Car-link boxes get around that by answering on a **100.x.x.1** address in shared CGNAT space (`100.64.0.0/10`, RFC 6598). That range is not routed on the public internet. This setup uses **100.64.0.1**, which is the address the Tesla opens. Change it only to another `100.x.x.1/24` in `/etc/ludicrouslink.env`, then re-run setup.

## 1. Install on the Pi

Flash Raspberry Pi OS Lite (64-bit). Bookworm or Trixie, with NetworkManager, is what the script expects.

Build the gateway (on the Pi, or copy `backend/ludicrouslink` and `backend/public/` onto it):

```bash
./gradlew :backend:copyFrontend
(cd backend && CGO_ENABLED=0 go build -o ludicrouslink .)
sudo ./pi/setup.sh
```

The script turns `wlan0` into an access point. If you are SSH'd in over that Wi-Fi, it asks first. Pass `--yes` only when you already have another way in (console, Ethernet, or the phone tether).

It prints the Wi-Fi name and password. The password is also in `/etc/ludicrouslink.env` (root-only). Defaults:

| Setting | Value |
|---------|--------|
| SSID | `LudicrousLink` |
| AP address | `100.64.0.1/24` |
| Band | 5 GHz, channel 36 |
| Viewer | `http://100.64.0.1:8080` |

Setup also prints a pairing token like `K7QM-24HX`. Type it into the phone's **Pairing token** field and into the token box in the Tesla browser. The page loads without it. The video socket and the phone's publisher do not. Dashes and case do not matter. `sudo ludicrouslink-status` prints the token again.

If the car does not list the network, set `AP_BAND=2.4` and `AP_CHANNEL=6` in `/etc/ludicrouslink.env` and run `sudo ./pi/setup.sh` again.

Check the result:

```bash
sudo ludicrouslink-status
```

Reboot once after the first setup. That boot is the fast one.

## Boot time

`pi/fast-boot.sh` runs from setup. A desktop image will not get there; use Raspberry Pi OS Lite. After a reboot the gateway is up in roughly the low teens of seconds on a Pi 4, a few seconds less on a Pi 5. The bootloader itself is several seconds and cannot be removed.

What it changes:

- The gateway and NAT no longer wait for `network-online`. That wait is the phone tether, and it is often missing for half a minute when the car first supplies power. NAT is applied when the phone enumerates.
- HDMI detection, the camera probe, the splash screen, onboard audio, and Bluetooth are off. The Pi is headless. To use a monitor, delete the `ludicrouslink-fastboot` block in `config.txt` and reboot.
- NetworkManager's wait-online service, ModemManager, Avahi, swap, and the daily apt timers are masked. ModemManager otherwise probes the phone's USB gadget. Avahi otherwise holds UDP 5353, which the gateway uses for mDNS.
- On an SD-card boot, the EEPROM boot order becomes SD-only (`BOOT_ORDER=0xf1`) and network install is disabled. That skips the USB and netboot probes. A Pi that boots from USB or NVMe is left alone. This takes a power cycle, not just a reboot.
- Root filesystem checks are left on. The car cuts power. Skipping `fsck` would boot faster and then eat the card.

`systemd-analyze blame` after a reboot shows what is left.

## 2. Put the phone in USB ethernet tether

The Pi has to be the USB host. The phone becomes a USB ethernet gadget and is the gateway's upstream.

1. Use a **data** cable. A charge-only cable never shows a network interface on the Pi.
2. Power the Pi on its own. Plug the phone into a **USB-A** port.
3. On the phone, open Developer options (tap Build number seven times). Set **Default USB configuration** to **USB tethering**. On some phones the choice is named RNDIS or USB ethernet. That makes the mode stick the next time you plug in.
4. Turn the tether on now as well:
    - Pixel / stock: Settings → Network & internet → Hotspot & tethering → **USB tethering**.
    - Samsung: Settings → Connections → Mobile Hotspot and Tethering → **USB tethering**.
5. Unlock the phone once and accept the USB prompt if it asks.
6. Leave the phone's own Wi-Fi hotspot **off**. Do not join `LudicrousLink` from the phone. The phone's upstream is its mobile data. Joining the Pi's Wi-Fi as well creates a loop.

On the Pi you should see a new interface (`usb0`, `enx…`, or similar) with an address, usually in `192.168.42.0/24`. The exact subnet is chosen by Android. The script does not hard-code it.

```bash
sudo ludicrouslink-status
```

The NAT table should name that USB interface. A ping from the Pi (`ping -c 2 1.1.1.1`) should work while the phone has signal.

In the LudicrousLink app, enter the pairing token from setup. Leave the address blank if mDNS finds the Pi over the USB link. If it does not, enter the Pi's address on that USB interface with port `8080`. That address is in the status output. It is not `100.64.0.1` (that address is only on the Tesla Wi-Fi).

## 3. Tesla

1. Controls → Wi-Fi → `LudicrousLink`, and enter the password from setup.
2. Turn on **Remain connected in Drive**.
3. The car drops a Wi-Fi network that has no internet. The phone tether has to be up before this will stick.
4. Open the browser to **http://100.64.0.1:8080** and enter the pairing token.
5. Pair the phone to the car over **Bluetooth** for audio. The stream in the browser is video and touch only.

## What the script installs

| Piece | Role |
|-------|------|
| `ludicrouslink-ap` | hostapd on `wlan0` at `100.64.0.1` |
| `ludicrouslink-dhcp` | DHCP and DNS for the car, on that interface only |
| `ludicrouslink-nat` | Forwards `100.64.0.0/24` out the phone USB interface |
| `ludicrouslink` | The Go gateway, when `/opt/ludicrouslink/ludicrouslink` exists |

NAT is applied again when the phone enumerates (udev and NetworkManager). `journalctl -u ludicrouslink-ap -u ludicrouslink-dhcp` if the access point does not come up.
