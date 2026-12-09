#!/system/bin/sh
DATA_EFS=/data/misc/bluetooth/efs
mkdir -p "$DATA_EFS/bluetooth"
ADDR=$(tr -d "\n" < /sys/class/bluetooth/hci0/address 2>/dev/null)
if [ -z "$ADDR" ] || [ "$ADDR" = "00:00:00:00:00:00" ]; then
  echo "odroid_efs_setup: no hci0 address yet" >&2
  exit 0
fi
if [ ! -s "$DATA_EFS/bluetooth/bt_addr" ]; then
  printf "%s\n" "$ADDR" > "$DATA_EFS/bluetooth/bt_addr"
fi
chown -R bluetooth:bluetooth "$DATA_EFS" 2>/dev/null || true
chmod 755 "$DATA_EFS" "$DATA_EFS/bluetooth"
chmod 644 "$DATA_EFS/bluetooth/bt_addr"
mount -o remount,rw / 2>/dev/null || true
mkdir -p /efs/bluetooth
if [ ! -s /efs/bluetooth/bt_addr ]; then
  cp "$DATA_EFS/bluetooth/bt_addr" /efs/bluetooth/bt_addr
  chown bluetooth:bluetooth /efs/bluetooth /efs/bluetooth/bt_addr 2>/dev/null || true
fi
