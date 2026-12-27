#!/system/bin/sh
# If the USB controller serving the C525 dies, rebind it so the camera returns.
CTRL=xhci-hcd.2.auto
LOG=/data/local/rtsp/usb-watchdog.log

while true; do
  sleep 15
  if [ ! -e /dev/video0 ]; then
    camera_usb=0
    for f in /sys/bus/usb/devices/*/product; do
      if [ -f "$f" ] && grep -q "HD Webcam C525" "$f"; then
        camera_usb=1
      fi
    done
    if [ "$camera_usb" -eq 0 ]; then
      echo "$(date) camera missing; rebinding $CTRL" >> "$LOG"
      echo "$CTRL" > /sys/bus/platform/drivers/xhci-hcd/unbind
      sleep 2
      echo "$CTRL" > /sys/bus/platform/drivers/xhci-hcd/bind
      sleep 6
      if [ -e /dev/video0 ]; then
        /data/local/rtsp/uvcled setxu 8 9 0 1 >/dev/null 2>&1
        echo "$(date) camera restored" >> "$LOG"
      else
        echo "$(date) camera still missing" >> "$LOG"
      fi
    fi
  fi
done
