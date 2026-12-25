# Pi gateway

Run this on a Raspberry Pi 4 or 5 (Raspberry Pi OS Lite, 64-bit):

```bash
./gradlew :backend:copyFrontend
(cd backend && CGO_ENABLED=0 go build -o ludicrouslink .)
sudo ./pi/setup.sh
```

The Pi serves the Tesla at **http://100.64.0.1:8080** and NATs that Wi-Fi out through the phone's USB ethernet tether. Full steps, including how to turn USB tethering on and what to tap in the car, are in [docs/pi-tesla.md](../docs/pi-tesla.md).

`sudo ludicrouslink-status` shows the Wi-Fi, the USB uplink, and whether NAT is installed.

Setup also applies [fast-boot.sh](fast-boot.sh): no HDMI probe, no wait for the phone tether, SD-only boot when the root disk is the SD card. Reboot once. Details are in [docs/pi-tesla.md](../docs/pi-tesla.md).
