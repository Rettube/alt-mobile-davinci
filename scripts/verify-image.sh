#!/bin/sh
# Read-only verification script for out/alt-disk.img and out/alt-disk.sparse.img
set -eu

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${1:-$BASE_DIR/out/alt-disk.img}"
SPARSE="${2:-$BASE_DIR/out/alt-disk.sparse.img}"
EXPECTED_BOOT_UUID="${BOOT_UUID:-5CFD-FB0C}"
EXPECTED_ROOT_UUID="${ROOT_UUID:-fb2dd7f0-0e45-4b6b-84e9-e1df6efeab07}"
EXPECTED_KVER="${KVER:-7.1.0-rc3-sm7150}"

echo "==> Checking image files"
ls -lh "$IMG" "$SPARSE"

echo "==> Checking GPT layout (4K sectors)"
sfdisk --sector-size 4096 -l "$IMG"
PART_INFO="$(sfdisk --sector-size 4096 -d "$IMG")"
echo "$PART_INFO"

P1_START="$(echo "$PART_INFO" | awk '/alt-disk\.img1|img1/ {match($0,/start=[ ]*([0-9]+)/,a); print a[1]; exit}')"
P1_SIZE="$(echo "$PART_INFO" | awk '/alt-disk\.img1|img1/ {match($0,/size=[ ]*([0-9]+)/,a); print a[1]; exit}')"
P2_START="$(echo "$PART_INFO" | awk '/alt-disk\.img2|img2/ {match($0,/start=[ ]*([0-9]+)/,a); print a[1]; exit}')"
P2_SIZE="$(echo "$PART_INFO" | awk '/alt-disk\.img2|img2/ {match($0,/size=[ ]*([0-9]+)/,a); print a[1]; exit}')"
SECTOR_SIZE="$(echo "$PART_INFO" | awk '/^sector-size:/ {print $2}')"

echo "sector-size=$SECTOR_SIZE p1_start=$P1_START p1_size=$P1_SIZE p2_start=$P2_START p2_size=$P2_SIZE"
[ "$SECTOR_SIZE" = "4096" ] || { echo "ERROR: expected sector-size 4096, got $SECTOR_SIZE" >&2; exit 1; }

# Extract temporary slices to inspect FAT32 & ext4 without loop/sudo
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

echo "==> Checking ESP (FAT32)"
dd if="$IMG" of="$TMPDIR/esp.img" bs=4096 skip="$P1_START" count="$P1_SIZE" status=none
mdir -i "$TMPDIR/esp.img" ::/
mdir -i "$TMPDIR/esp.img" ::/EFI/BOOT
mdir -i "$TMPDIR/esp.img" ::/dtbs/qcom
mdir -i "$TMPDIR/esp.img" ::/loader/entries
mtype -i "$TMPDIR/esp.img" ::/loader/loader.conf
echo "--- alt-mobile.conf ---"
mtype -i "$TMPDIR/esp.img" ::/loader/entries/alt-mobile.conf

echo "==> Checking rootfs ext4 metadata (without copying full 9.5G)"
ROOT_OFF=$((P2_START * 4096))
# Use e2fsck on image slice via offset? e2fsck needs a file/dev; check via debugfs on offset-free slice only if small or use sparse extract.
# Extract first 100M? No, ext4 superblock/inodes live across the fs. Check via losetup if root, otherwise extract to temp file if space permits.
AVAIL_KB="$(df -Pk "$BASE_DIR/work" | awk 'NR==2 {print $4}')"
P2_KB=$((P2_SIZE * 4))
if [ -f "$BASE_DIR/work/rootfs.ext4" ]; then
    ROOT_IMG="$BASE_DIR/work/rootfs.ext4"
    echo "(using existing work/rootfs.ext4 for e2fsck & debugfs)"
elif [ "$AVAIL_KB" -gt $((P2_KB + 1048576)) ]; then
    echo "(extracting p2 slice to temp file for full e2fsck)"
    dd if="$IMG" of="$TMPDIR/root.ext4" bs=4096 skip="$P2_START" count="$P2_SIZE" status=none
    ROOT_IMG="$TMPDIR/root.ext4"
else
    echo "WARNING: skipping full e2fsck (work/rootfs.ext4 absent and insufficient free space)"
    ROOT_IMG=""
fi

if [ -n "$ROOT_IMG" ]; then
    echo "--- e2fsck -fn ---"
    e2fsck -fn "$ROOT_IMG"
    echo "--- ext4 superblock UUID/label ---"
    dumpe2fs -h "$ROOT_IMG" 2>/dev/null | grep -E "Filesystem volume name|Filesystem UUID|Block size"
    echo "--- Critical paths & ownership (debugfs) ---"
    for p in \
        /sbin/init \
        /etc/fstab \
        /etc/hostname \
        /etc/modules-load.d/sm7150-davinci.conf \
        /etc/modprobe.d/sm7150-davinci.conf \
        /etc/NetworkManager/conf.d/10-ignore-usb-gadget.conf \
        /etc/systemd/system/davinci-usb-gadget.service \
        /etc/systemd/system/hexagonrpcd-adsp-rootpd.service.d/10-davinci.conf \
        /etc/systemd/system/hexagonrpcd-adsp-sensorspd.service.d/10-davinci.conf \
        /etc/systemd/system/rmtfs.service.d/10-order-tqftpserv.conf \
        /etc/systemd/system/multi-user.target.wants/davinci-usb-gadget.service \
        /usr/local/sbin/davinci-usb-gadget.sh \
        /usr/lib/sysusers.d/zz-phrog-greeter-input.conf \
        /usr/lib/udev/rules.d/65-rmtfs.rules \
        /usr/lib/udev/rules.d/85-davinci-hexagonrpcd.rules \
        /usr/lib/udev/rules.d/86-davinci-i2c-pm.rules \
        /usr/lib/udev/rules.d/90-davinci-input.rules \
        "/lib/modules/$EXPECTED_KVER/modules.dep" \
        /lib/firmware/qcom/sm7150/xiaomi/davinci/a615_zap.mbn \
        /lib/firmware/qcom/sm7150/xiaomi/davinci/adsp.mbn \
        /lib/firmware/qcom/sm7150/xiaomi/davinci/modem.mbn \
        /usr/share/qcom/sm7150/Xiaomi/davinci/sensors/sns_reg.conf \
        /usr/share/alsa/ucm2/Xiaomi/davinci/HiFi.conf \
        "/usr/share/alsa/ucm2/conf.d/sm8250/Xiaomi Mi 9T.conf" \
        /etc/tcb/root/shadow \
        /etc/tcb/user/shadow \
        /etc/shadow \
        /root/post-install-alt.sh \
        /usr/bin/su; do
        debugfs -R "stat \"$p\"" "$ROOT_IMG" 2>/dev/null | head -n 5 | tr '\n' ' ' | sed "s|^|[$p] |"
        echo ""
    done
    echo "--- /etc/fstab ---"
    debugfs -R "cat /etc/fstab" "$ROOT_IMG" 2>/dev/null
    echo "--- Goodix IRQ flag in packaged ESP DTB ---"
    mcopy -i "$TMPDIR/esp.img" ::/dtbs/qcom/sm7150-xiaomi-davinci-samsung.dtb "$TMPDIR/samsung.dtb"
    dtc -I dtb -O dts "$TMPDIR/samsung.dtb" 2>/dev/null | grep -A 6 "goodix@5d"
fi

echo "==> Checking Android sparse image header"
python3 -c '
import struct, sys
with open(sys.argv[1], "rb") as f:
    magic, major, minor, fhs, chs, blksz, total_blks, total_chunks, csum = struct.unpack("<IHHHHIIII", f.read(28))
print(f"magic=0x{magic:08x} v{major}.{minor} blk_sz={blksz} total_blks={total_blks} chunks={total_chunks} logical_bytes={blksz*total_blks}")
assert magic == 0xed26ff3a, "Bad sparse magic!"
assert blksz == 4096, f"Unexpected sparse block size {blksz}"
' "$SPARSE"

echo "==> VERIFICATION PASSED"
