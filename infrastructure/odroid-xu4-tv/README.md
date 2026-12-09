# ODROID XU4 TV calling box

Living-room Android box (LineageOS 16 / Android 9) used for WhatsApp video calls on the TV.

| Item | Value |
| :--- | :--- |
| Hardware | ODROID-XU4 |
| OS | LineageOS 16 (VooDiK / Hardkernel Pie image) |
| Role | HDMI TV calling (WhatsApp) |
| Ethernet | Static DHCP on house LAN (hostname `odroid-xu4-tv`) |
| Wi-Fi / BT | USB Realtek RTL8821CU combo dongle (`0bda:c820`) |
| Camera | Logitech C525 (USB) as external camera HAL |
| Setup script | `scripts/odroid-xu4-tv/Setup-OdroidXu4Tv.ps1` |

Secrets (Wi-Fi PSK, router SSH, UniFi login) stay under `.cursor/secrets/` and are never committed.

## USB layout (required)

The RTL8821CU is power-sensitive on XU4 USB.

- Put the **Wi-Fi/BT dongle on a USB 2.0 port** by itself when possible.
- Keep the keyboard (and camera when idle) on other ports.
- If `wlan0` never appears and dmesg shows `rtl8821c_power_on: Power ON Fail`, re-seat the dongle or free USB power (unplug camera) and use the USB 2 port.

## Networking model

| Interface | Network | Notes |
| :--- | :--- | :--- |
| `eth0` | House LAN | Primary management / ADB / internet. Do **not** rename. |
| `wlan0` | `iot_wifi` (IoT VLAN) | Saved Android Wi-Fi network. Ethernet score can block auto-join; setup script briefly drops `eth0` to associate, then restores it. |

**Never rename `eth0` to `lan0`.** That break was used once to force Wi-Fi selection and left the box without a usable LAN IP after reboot. Recovery required editing `/system` on the microSD from a PC (WSL + `usbipd`).

## Bluetooth model

ODROID images treat Bluetooth as opt-in:

- `persist.disable_bluetooth` must be the string `false` (empty string is **not** enough; this image defaults to disabled).
- Install `android.hardware.bluetooth.xml` under `/system/etc/permissions/`.
- Patch `/vendor/etc/init/android.hardware.bluetooth@1.0-service.btlinux.rc` so the HIDL interface line is present.
- **Do not** `hciconfig hci0 up` from our scripts. That steals the HCI user channel from `btlinux` and causes a crash loop (`FD_SET: file descriptor -1`).

Boot bring-up is handled by:

- `/system/etc/init/odroid_radio_fix.rc`
- `/system/bin/odroid_radio_fix.sh`
- `/system/bin/odroid_efs_setup.sh`

Canonical copies live in `files/` in this folder.

## WhatsApp / camera

- Prefer External Camera HAL: `persist.camera.legacy_hal=false` so the Logitech shows as Front for WhatsApp.
- Mic: USB headset / C525 USB-Audio as available.

## End-to-end setup

From the repo root on Windows (with `platform-tools` installed):

```powershell
# 1) Copy example env and fill non-secret values
Copy-Item scripts\odroid-xu4-tv\odroid-xu4-tv.example.env scripts\odroid-xu4-tv\odroid-xu4-tv.env

# 2) Put Wi-Fi PSK only in gitignored secrets (example key name WIFI_PSK)
#    .cursor/secrets/odroid-xu4-tv.secrets.env

# 3) Dry-run
powershell -ExecutionPolicy Bypass -File scripts\odroid-xu4-tv\Setup-OdroidXu4Tv.ps1

# 4) Apply
powershell -ExecutionPolicy Bypass -File scripts\odroid-xu4-tv\Setup-OdroidXu4Tv.ps1 -Apply
```

Phases the script can run (use `-Phases` to select):

1. `dhcp` — make MikroTik DHCP lease static (needs `.cursor/secrets/.router-kuca`)
2. `adb` — connect / root ADB over TCP
3. `display` — HDMI-CEC + density
4. `camera` — external camera HAL prop
5. `radio` — push radio/BT system files, set `persist.disable_bluetooth=false`
6. `wifi` — ensure `iot_wifi` is configured and associated
7. `bluetooth` — start HAL cleanly, enable adapter
8. `whatsapp` — install APK from local path or download URL
9. `verify` — print eth / wifi / BT health

## Offline microSD recovery

If a bad `/system` script bricks networking:

1. Power off, remove microSD, insert into a USB reader on the PC.
2. Attach the reader to WSL (`usbipd`) and mount the `system` ext4 partition.
3. Replace `odroid_radio_fix.sh` with the safe copy from `files/` (no `eth0` rename, no `hciconfig hci0 up`).
4. Unmount, eject, reinsert in ODROID, boot.
5. Re-run `Setup-OdroidXu4Tv.ps1 -Phases radio,wifi,bluetooth,verify -Apply`.

## Verify checklist

```text
adb connect <host>:5555
adb -s <host>:5555 shell ip -br addr
adb -s <host>:5555 shell wpa_cli -i wlan0 status
adb -s <host>:5555 shell dumpsys bluetooth_manager | head
adb -s <host>:5555 shell pm has-feature android.hardware.bluetooth
```

Expect:

- `eth0` with the static house LAN address
- `wlan0` on `iot_wifi` (IoT subnet)
- Bluetooth `enabled: true` / `state: ON` without a rising crash counter
