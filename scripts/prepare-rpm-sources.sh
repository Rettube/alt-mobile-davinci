#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SRC=${1:-/home/germanio/sm7150-linux}
TOP=${2:-"$ROOT/rpm/.rpmbuild"}
SOURCES=$TOP/SOURCES
mkdir -p "$SOURCES"

"$ROOT/scripts/prepare-kernel-source.sh" "$SRC" \
    "$SOURCES/linux-7.1.0-rc3-sm7150.tar.xz"
cp "$ROOT/rpm/config-sm7150-7.1.0-rc3" "$SOURCES/"
cp "$ROOT/rpm/kernel-goodix-davinci.patch" "$SOURCES/"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/alsa-ucm-conf-sm7150-1.0/Xiaomi/davinci"
mkdir -p "$tmp/alsa-ucm-conf-sm7150-1.0/conf.d/sm8250"
cp "$ROOT/config/rootfs-overlay/usr/share/alsa/ucm2/Xiaomi/davinci/HiFi.conf" \
   "$tmp/alsa-ucm-conf-sm7150-1.0/Xiaomi/davinci/"
cp "$ROOT/config/rootfs-overlay/usr/share/alsa/ucm2/conf.d/sm8250/Xiaomi Mi 9T.conf" \
   "$tmp/alsa-ucm-conf-sm7150-1.0/conf.d/sm8250/"
for link in \
    xiaomi-XiaomiMi9T-.conf xiaomi-XiaomiMi9TSamsung.conf \
    xiaomi-XiaomiMi9TSamsung-.conf xiaomi-XiaomiMi9TVisionox.conf \
    xiaomi-XiaomiMi9TVisionox-.conf; do
    ln -s "Xiaomi Mi 9T.conf" \
        "$tmp/alsa-ucm-conf-sm7150-1.0/conf.d/sm8250/$link"
done
tar -C "$tmp" -cJf "$SOURCES/alsa-ucm-conf-sm7150-1.0.tar.xz" \
    alsa-ucm-conf-sm7150-1.0

mkdir -p "$tmp/startup-config-xiaomi-davinci-1.0"
cp -a "$ROOT/config/rootfs-overlay/etc" "$tmp/startup-config-xiaomi-davinci-1.0/"
cp -a "$ROOT/config/rootfs-overlay/usr" "$tmp/startup-config-xiaomi-davinci-1.0/"
tar -C "$tmp" -cJf "$SOURCES/startup-config-xiaomi-davinci-1.0.tar.xz" \
    startup-config-xiaomi-davinci-1.0

echo "prepared RPM sources in $SOURCES"
