#!/bin/sh
# Configure USB CDC-NCM gadget on Xiaomi Mi 9T (davinci / SM7150)
# Provides usb0 at 172.16.42.1/24 (same address convention as postmarketOS) for debug SSH.
set -eu

GADGET_DIR="/sys/kernel/config/usb_gadget/davinci"
IP_ADDR="${USB_GADGET_IP:-172.16.42.1/24}"

modprobe libcomposite 2>/dev/null || true

if [ ! -d /sys/kernel/config/usb_gadget ]; then
    mount -t configfs none /sys/kernel/config 2>/dev/null || true
fi

[ -d /sys/kernel/config/usb_gadget ] || exit 0

# Find first available UDC (typically a600000.usb on SM7150)
UDC=""
for u in /sys/class/udc/*; do
    [ -e "$u" ] || continue
    UDC="$(basename "$u")"
    break
done

[ -n "$UDC" ] || exit 0

# Do not clobber an already bound gadget (e.g. created by another service)
if [ -f "$GADGET_DIR/UDC" ] && [ -n "$(cat "$GADGET_DIR/UDC")" ]; then
    exit 0
fi

for g in /sys/kernel/config/usb_gadget/*; do
    [ -f "$g/UDC" ] || continue
    if [ -n "$(cat "$g/UDC")" ]; then
        exit 0
    fi
done

mkdir -p "$GADGET_DIR"
echo 0x18d1 > "$GADGET_DIR/idVendor"
echo 0xd001 > "$GADGET_DIR/idProduct"
echo 0x0100 > "$GADGET_DIR/bcdDevice"
echo 0x0200 > "$GADGET_DIR/bcdUSB"

mkdir -p "$GADGET_DIR/strings/0x409"
echo "alt-mobile-davinci" > "$GADGET_DIR/strings/0x409/serialnumber"
echo "ALT Mobile" > "$GADGET_DIR/strings/0x409/manufacturer"
echo "Xiaomi Mi 9T (SM7150)" > "$GADGET_DIR/strings/0x409/product"

mkdir -p "$GADGET_DIR/configs/c.1/strings/0x409"
echo "CDC-NCM Network" > "$GADGET_DIR/configs/c.1/strings/0x409/configuration"
echo 250 > "$GADGET_DIR/configs/c.1/MaxPower"

mkdir -p "$GADGET_DIR/functions/ncm.usb0"
ln -sf "$GADGET_DIR/functions/ncm.usb0" "$GADGET_DIR/configs/c.1/ncm.usb0"

echo "$UDC" > "$GADGET_DIR/UDC"

# Wait briefly for usb0 interface to appear and assign static IP
i=0
while [ "$i" -lt 20 ]; do
    if ip link show usb0 >/dev/null 2>&1; then
        ip addr replace "$IP_ADDR" dev usb0
        ip link set usb0 up
        break
    fi
    sleep 0.2
    i=$((i + 1))
done
