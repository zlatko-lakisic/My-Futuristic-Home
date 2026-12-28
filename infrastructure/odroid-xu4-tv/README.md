# ODROID XU4 TV calling box

Living-room Android box (LineageOS 16 / Android 9) used for WhatsApp video calls on the TV.

| Item | Value |
| :--- | :--- |
| Hardware | ODROID-XU4 |
| OS | LineageOS 16 (VooDiK / Hardkernel Pie image) |
| Role | HDMI TV calling (WhatsApp) |
| Addressing | `wlan0` `172.16.90.119` on `iot_wifi`. `eth0` is present and unplugged (no carrier). Hostname `odroid-xu4-tv`. |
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
| `eth0` | House LAN when cabled | Currently unplugged, no carrier. Do **not** rename. On this image `eth0` is the USB `0bda:8153` adapter. |
| `wlan0` | `iot_wifi` (`172.16.90.119`) | Current management, ADB, and RTSP path. Saved Android Wi-Fi network. |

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
- Frigate `tv_camera` and WhatsApp share `/dev/video0`. Only one of them can hold the camera.

## RTSP pipeline

Canonical copies of the live scripts and config are in `files/rtsp/`.

Startup chain:

1. `/system/etc/init/odroid_rtsp.rc` starts service `odroid_rtsp` on `sys.boot_completed=1`.
2. That service runs `/system/bin/odroid_rtsp.sh` (same bytes as `/data/local/rtsp/odroid_rtsp.sh`).
3. The launcher turns the C525 LED off, starts `usb-watchdog.sh`, and `exec`s MediaMTX with `/data/local/rtsp/mediamtx.yml`.
4. MediaMTX listens on `:8554`. Path `live` is on-demand: the first reader starts `/data/local/rtsp/publish-live.sh`, and the publisher is asked to stop 10 s after the last reader leaves.

`publish-live.sh` captures C525 MJPEG from `/dev/video0` at 1280x720@10 and the C525 mic, then publishes H.264 baseline plus AAC to `rtsp://127.0.0.1:8554/live`. Repo copy encode settings: `-g 10 -keyint_min 10 -sc_threshold 0 -b:v 1500k -maxrate 1500k -bufsize 1500k`. Software `libx264` is used. The mic is opened as `-i /proc/self/fd/3`. ffmpeg disables interactive stdin commands when any input name starts with `pipe:`, so the earlier `-i pipe:3` made a write of `q` to `/data/local/rtsp/ffmpeg.ctrl` a no-op. A 2026-12-28 synthetic test with lavfi video and a zero PCM source, no camera and no MediaMTX, confirmed that: `-i pipe:3` ran the full `-t 20` after `q` at 5 s, and `-i /proc/self/fd/3` exited at 5 s.

Do **not** send SIGINT, SIGTERM, SIGKILL, or any other signal to `ffmpeg`, `tinycap`, `dd`, or `publish-live.sh`. The USB host controller on this board dies if a capture process is interrupted by a signal while it is changing a USB endpoint setting. The capture processes ignore those signals. The only permitted stop is writing `q` to the existing FIFO `/data/local/rtsp/ffmpeg.ctrl`, which is ffmpeg stdin. That stop works only after the publisher has been started with `-i /proc/self/fd/3`.

On 2026-12-27 a hardware-encode attempt with the on-box ffmpeg (`h264_v4l2m2m`, lavfi `testsrc`, no camera open) failed for `nv21`, `nv12`, and `yuv420p`: ffmpeg probed V4L2 nodes, `/dev/video7` (`s5p-mfc-enc0`) reported `v4l2 output format not supported`, and the encoder exited `Could not find a valid device`. Hardware encode stays out of scope for this ffmpeg build.

Binaries that run the pipeline are on the device and are **not** in this repo:

| File | Size | Date on device | Version / notes |
| :--- | :--- | :--- | :--- |
| `/data/local/rtsp/mediamtx` | 65871837 bytes | 2026-12-03 03:20 | MediaMTX `v1.22.1`, 32-bit ARM static |
| `/data/local/rtsp/uvcled` | 448624 bytes | 2026-12-21 10:26 | 32-bit ARM static; source not in repo |
| `/data/local/rtsp/blocksig` | 448132 bytes | 2026-12-21 11:31 | 32-bit ARM static; source not in repo |

Do not copy `auto.key` or `auto.crt` off the device.

### Deploy a script change

A running shell reads its script incrementally, so never edit the live file in place.

```text
adb push publish-live.sh /data/local/rtsp/publish-live.sh.new
adb shell chmod 755 /data/local/rtsp/publish-live.sh.new
adb shell cp -p /data/local/rtsp/publish-live.sh /data/local/rtsp/publish-live.sh.bak-YYYYMMDD
adb shell mv /data/local/rtsp/publish-live.sh.new /data/local/rtsp/publish-live.sh
```

Then re-check `/dev/video0` holders. If anything other than the pipeline ffmpeg holds the camera, leave the publisher running; the next on-demand start picks up the new script. If only the pipeline ffmpeg holds it and `/data/local/rtsp/ffmpeg.ctrl` is a FIFO, write `q` once:

```text
adb shell 'echo q > /data/local/rtsp/ffmpeg.ctrl'
```

Wait for MediaMTX to start a new publisher. If the publisher does not come back, restore the `.bak-YYYYMMDD` file with `mv` and write `q` again only if a pipeline ffmpeg is running.

On 2026-12-27 the new `publish-live.sh` was installed this way, but `echo q > /data/local/rtsp/ffmpeg.ctrl` did not stop the already-running ffmpeg PID. That process still had the old `-g 20` / `3000k` command line. No signal was sent.

On 2026-12-28 the `/proc/self/fd/3` script was installed the same way (`publish-live.sh.new`, `chmod 755`, `mv`). The running publisher was left alone, so it still has `-i pipe:3` and the old encode line until the next on-demand start. `publish-live.sh.bak-20261227` was not touched.

### Who pulls the stream

Live Frigate runs on the Jetson (`10.0.10.20`), not on the NVR. go2rtc pulls `rtsp://172.16.90.119:8554/live`. On 2026-12-27 the Jetson Wi-Fi interface `wlP1p1s0` was disconnected, `eno1` was `10.0.10.20/24`, and `ip route get 172.16.90.119` already used `via 10.0.10.1 dev eno1`. No extra host route was added.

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

1. `dhcp` — make MikroTik DHCP lease static (needs `.cursor/secrets/.router-kuca`). Do **not** run this phase until Ethernet is cabled and an address is chosen.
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

- `wlan0` on `iot_wifi` at `172.16.90.119`
- `eth0` present; carrier only after Ethernet is cabled
- Bluetooth `enabled: true` / `state: ON` without a rising crash counter
