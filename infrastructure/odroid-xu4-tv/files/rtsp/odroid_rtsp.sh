#!/system/bin/sh
# Keep the Logitech C525 activity LED off, recover the USB camera if its
# controller stops, and run the on-demand RTSP server.

DIR=/data/local/rtsp

led_off() {
  if [ -e /dev/video0 ] && [ -x "$DIR/uvcled" ]; then
    "$DIR/uvcled" setxu 8 9 0 1 >/dev/null 2>&1
  fi
}

led_off

(
  while true; do
    sleep 30
    led_off
  done
) &

if [ -x "$DIR/usb-watchdog.sh" ]; then
  "$DIR/usb-watchdog.sh" &
fi

cd "$DIR" || exit 1
exec "$DIR/mediamtx" "$DIR/mediamtx.yml" >>"$DIR/mediamtx.log" 2>&1
