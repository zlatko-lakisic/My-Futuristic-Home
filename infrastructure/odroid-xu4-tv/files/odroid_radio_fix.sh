#!/system/bin/sh
# Safe ODROID radio bring-up: do NOT rename eth0.
# Do NOT hciconfig hci0 up -- Android btlinux HAL must own the HCI socket.
export PATH=/system/bin:/vendor/bin:$PATH
setprop persist.disable_bluetooth false
settings put global bluetooth_on 1
settings put global wifi_on 1
# Ensure Realtek BT USB id is claimed, then start HAL after hci0 appears
if lsusb | grep -qi '0bda:c820'; then
  echo '0bda c820' > /sys/bus/usb/drivers/btusb/new_id 2>/dev/null || true
fi
# Wait briefly for hci0 sysfs node
i=0
while [ $i -lt 20 ]; do
  [ -e /sys/class/bluetooth/hci0 ] && break
  i=$((i+1)); sleep 1
done
# Make sure interface is down so HAL can open HCI user channel
hciconfig hci0 down 2>/dev/null || true
setprop ctl.start btlinux-1.0 2>/dev/null || true
svc wifi enable
svc bluetooth enable 2>/dev/null || true
