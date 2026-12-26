#!/usr/bin/env bash
# Reproducible, rootless (fakeroot) builder for ALT Mobile Linux on Xiaomi Mi 9T (davinci / SM7150)
#
# Preserves:
#   - U-Boot in the phone's `boot` partition (never touched)
#   - Stock pmOS 7.1.0-rc3-sm7150 kernel, initramfs, modules, firmware, and DTBs
#   - Stock mainline Goodix GT9886 IRQ trigger (IRQ_TYPE_LEVEL_LOW = 0x08)
#
# Output:
#   out/alt-disk.img         (10 GiB GPT image, 4096-byte sectors)
#   out/alt-disk.sparse.img  (Android sparse image for `fastboot flash userdata`)
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK_DIR="$BASE_DIR/work"
OUT_DIR="$BASE_DIR/out"
CONFIG_DIR="$BASE_DIR/config"

ALT_TAR="${ALT_TAR:-/home/germanio/Загрузки/alt-mobile-phosh-def-latest-aarch64.tar.xz}"
PMOS_ROOT="${PMOS_ROOT:-/home/germanio/antigravity-arch/chroot_rootfs_qcom-sm7150}"
KVER="${KVER:-7.1.0-rc3-sm7150}"

BOOT_UUID_RAW="${BOOT_UUID_RAW:-5CFDFB0C}"
BOOT_UUID="${BOOT_UUID:-5CFD-FB0C}"
ROOT_UUID="${ROOT_UUID:-fb2dd7f0-0e45-4b6b-84e9-e1df6efeab07}"

DISK_MIB="${DISK_MIB:-10240}"   # 10 GiB
ESP_MIB="${ESP_MIB:-480}"       # 480 MiB (matches pmbootstrap SM7150 layout)
SECTOR_SIZE=4096

# Optional credentials (change immediately after first login!)
ROOT_PASS="${ROOT_PASS:-root}"
USER_NAME="${USER_NAME:-user}"
USER_PASS="${USER_PASS:-user}"

ROOTFS_STAGE="$WORK_DIR/rootfs"
FAKER_STATE="$WORK_DIR/fakeroot.env"
ESP_STAGE="$WORK_DIR/esp"
ESP_IMG="$WORK_DIR/esp.img"
ROOT_IMG="$WORK_DIR/rootfs.ext4"
DISK_IMG="$OUT_DIR/alt-disk.img"
SPARSE_IMG="$OUT_DIR/alt-disk.sparse.img"

log() { printf '\n==> %s\n' "$*"; }

# Sanity checks
for cmd in fakeroot tar xz mkfs.fat mmd mcopy sfdisk mkfs.ext4 img2simg openssl python3 e2fsck dtc; do
    command -v "$cmd" >/dev/null 2>&1 || { echo "Missing required tool: $cmd" >&2; exit 1; }
done
[ -f "$ALT_TAR" ] || { echo "ALT Mobile tarball not found: $ALT_TAR" >&2; exit 1; }
[ -d "$PMOS_ROOT/lib/modules/$KVER" ] || { echo "pmOS modules not found: $PMOS_ROOT/lib/modules/$KVER" >&2; exit 1; }
[ -f "$PMOS_ROOT/boot/vmlinuz" ] || { echo "pmOS kernel not found: $PMOS_ROOT/boot/vmlinuz" >&2; exit 1; }
[ -f "$PMOS_ROOT/boot/initramfs" ] || { echo "pmOS initramfs not found: $PMOS_ROOT/boot/initramfs" >&2; exit 1; }
[ -f "$PMOS_ROOT/boot/EFI/BOOT/BOOTAA64.EFI" ] || { echo "pmOS BOOTAA64.EFI not found" >&2; exit 1; }

mkdir -p "$WORK_DIR" "$OUT_DIR"

# Step 1: Extract ALT Mobile rootfs under fakeroot (preserves uid/gid/mode/setuid)
if [ "${SKIP_EXTRACT:-0}" = "1" ] && [ -f "$FAKER_STATE" ] && [ -d "$ROOTFS_STAGE/usr" ]; then
    log "Skipping extraction (SKIP_EXTRACT=1)"
else
    log "Cleaning previous rootfs staging area"
    rm -rf "$ROOTFS_STAGE" "$FAKER_STATE"
    mkdir -p "$ROOTFS_STAGE"
    log "Extracting $ALT_TAR -> $ROOTFS_STAGE (stripping mnt/image3/, single-thread xz for low RAM)"
    xz -T1 -dc "$ALT_TAR" | fakeroot -s "$FAKER_STATE" tar --numeric-owner --strip-components=2 -xf - -C "$ROOTFS_STAGE"
fi

# Step 2: Inspect and adapt rootfs inside fakeroot
log "Injecting pmOS kernel modules, firmware, overlays, and configs"
export BASE_DIR CONFIG_DIR PMOS_ROOT KVER ROOT_UUID ROOT_PASS USER_NAME USER_PASS ROOTFS_STAGE
fakeroot -i "$FAKER_STATE" -s "$FAKER_STATE" bash -euo pipefail <<'EOF'
# 2a. Copy pmOS kernel modules (stock 7.1.0-rc3-sm7150)
mkdir -p "$ROOTFS_STAGE/lib/modules"
rm -rf "$ROOTFS_STAGE/lib/modules/$KVER"
cp -a "$PMOS_ROOT/lib/modules/$KVER" "$ROOTFS_STAGE/lib/modules/$KVER"
chown -R 0:0 "$ROOTFS_STAGE/lib/modules/$KVER"

# 2b. Copy pmOS firmware (ath10k, qca, qcom/sm7150/xiaomi/davinci, regulatory.db*)
# Merge into /lib/firmware without clobbering unrelated ALT firmware.
mkdir -p "$ROOTFS_STAGE/lib/firmware"
for item in ath10k qca regulatory.db regulatory.db.p7s; do
    if [ -e "$PMOS_ROOT/lib/firmware/$item" ]; then
        cp -a "$PMOS_ROOT/lib/firmware/$item" "$ROOTFS_STAGE/lib/firmware/"
    fi
done
# Only copy qcom top-level GPU/common files + sm7150/xiaomi/davinci to keep image lean & clean
mkdir -p "$ROOTFS_STAGE/lib/firmware/qcom/sm7150/xiaomi"
for f in "$PMOS_ROOT/lib/firmware/qcom/"*; do
    [ -f "$f" ] || [ -L "$f" ] || continue
    cp -a "$f" "$ROOTFS_STAGE/lib/firmware/qcom/"
done
rm -rf "$ROOTFS_STAGE/lib/firmware/qcom/sm7150/xiaomi/davinci"
cp -a "$PMOS_ROOT/lib/firmware/qcom/sm7150/xiaomi/davinci" "$ROOTFS_STAGE/lib/firmware/qcom/sm7150/xiaomi/"
chown -R 0:0 "$ROOTFS_STAGE/lib/firmware/ath10k" "$ROOTFS_STAGE/lib/firmware/qca" "$ROOTFS_STAGE/lib/firmware/qcom" 2>/dev/null || true

# 2b2. Copy pmOS hexagonrpcd/ADSP data (/usr/share/qcom/sm7150/Xiaomi/davinci) if present
if [ -d "$PMOS_ROOT/usr/share/qcom/sm7150/Xiaomi/davinci" ]; then
    mkdir -p "$ROOTFS_STAGE/usr/share/qcom/sm7150/Xiaomi"
    rm -rf "$ROOTFS_STAGE/usr/share/qcom/sm7150/Xiaomi/davinci"
    cp -a "$PMOS_ROOT/usr/share/qcom/sm7150/Xiaomi/davinci" "$ROOTFS_STAGE/usr/share/qcom/sm7150/Xiaomi/"
    chown -R 0:0 "$ROOTFS_STAGE/usr/share/qcom/sm7150/Xiaomi/davinci"
fi

# 2b3. Disable missing binder_linux autoload from anbox-kernel-conf (not built in 7.1.0-rc3-sm7150)
if [ -f "$ROOTFS_STAGE/etc/modules-load.d/anbox.conf" ]; then
    sed -i "s/^binder_linux$/# binder_linux (disabled: not built in $KVER kernel)/" \
        "$ROOTFS_STAGE/etc/modules-load.d/anbox.conf"
fi

# 2c. Apply rootfs overlay
cp -a "$CONFIG_DIR/rootfs-overlay/." "$ROOTFS_STAGE/"
sed -i "s|__ROOT_UUID__|$ROOT_UUID|g" "$ROOTFS_STAGE/etc/fstab"
chown -R 0:0 \
    "$ROOTFS_STAGE/etc/hostname" \
    "$ROOTFS_STAGE/etc/fstab" \
    "$ROOTFS_STAGE/etc/modules-load.d/sm7150-davinci.conf" \
    "$ROOTFS_STAGE/etc/modprobe.d/sm7150-davinci.conf" \
    "$ROOTFS_STAGE/etc/NetworkManager/conf.d/10-ignore-usb-gadget.conf" \
    "$ROOTFS_STAGE/etc/systemd/system/davinci-usb-gadget.service" \
    "$ROOTFS_STAGE/etc/systemd/system/davinci-bt-addr.service" \
    "$ROOTFS_STAGE/etc/systemd/system/ModemManager.service.d" \
    "$ROOTFS_STAGE/etc/systemd/system/hexagonrpcd-adsp-rootpd.service.d" \
    "$ROOTFS_STAGE/etc/systemd/system/hexagonrpcd-adsp-sensorspd.service.d" \
    "$ROOTFS_STAGE/etc/systemd/system/rmtfs.service.d" \
    "$ROOTFS_STAGE/usr/local/sbin/davinci-usb-gadget.sh" \
    "$ROOTFS_STAGE/usr/local/sbin/davinci-bt-addr.sh" \
    "$ROOTFS_STAGE/usr/lib/sysusers.d/zz-phrog-greeter-input.conf" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/65-rmtfs.rules" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/85-davinci-hexagonrpcd.rules" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/86-davinci-i2c-pm.rules" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/90-davinci-input.rules" \
    "$ROOTFS_STAGE/usr/share/alsa/ucm2/Xiaomi/davinci"
chown 0:0 "$ROOTFS_STAGE/usr/share/alsa/ucm2/conf.d/sm8250/Xiaomi Mi 9T.conf"
chmod 0755 "$ROOTFS_STAGE/usr/local/sbin/davinci-usb-gadget.sh" "$ROOTFS_STAGE/usr/local/sbin/davinci-bt-addr.sh"
chmod 0644 "$ROOTFS_STAGE/etc/fstab" "$ROOTFS_STAGE/etc/hostname" \
    "$ROOTFS_STAGE/etc/modules-load.d/sm7150-davinci.conf" \
    "$ROOTFS_STAGE/etc/modprobe.d/sm7150-davinci.conf" \
    "$ROOTFS_STAGE/etc/NetworkManager/conf.d/10-ignore-usb-gadget.conf" \
    "$ROOTFS_STAGE/etc/systemd/system/davinci-usb-gadget.service" \
    "$ROOTFS_STAGE/etc/systemd/system/davinci-bt-addr.service" \
    "$ROOTFS_STAGE/etc/systemd/system/ModemManager.service.d/10-davinci.conf" \
    "$ROOTFS_STAGE/etc/systemd/system/hexagonrpcd-adsp-rootpd.service.d/10-davinci.conf" \
    "$ROOTFS_STAGE/etc/systemd/system/hexagonrpcd-adsp-sensorspd.service.d/10-davinci.conf" \
    "$ROOTFS_STAGE/etc/systemd/system/rmtfs.service.d/10-order-tqftpserv.conf" \
    "$ROOTFS_STAGE/usr/lib/sysusers.d/zz-phrog-greeter-input.conf" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/65-rmtfs.rules" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/85-davinci-hexagonrpcd.rules" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/86-davinci-i2c-pm.rules" \
    "$ROOTFS_STAGE/usr/lib/udev/rules.d/90-davinci-input.rules"
rm -f "$ROOTFS_STAGE/usr/lib/udev/rules.d/80-rmtfs-trigger.rules"

# 2d. Copy post-install helper script for on-device Sisyphus package setup
mkdir -p "$ROOTFS_STAGE/root"
install -o 0 -g 0 -m 0755 "$BASE_DIR/scripts/post-install-alt.sh" "$ROOTFS_STAGE/root/post-install-alt.sh"

# 2e. Ensure /boot mountpoint exists (pmOS initramfs mounts ESP here before switch_root)
mkdir -p "$ROOTFS_STAGE/boot"
chown 0:0 "$ROOTFS_STAGE/boot"

# 2f. Enable systemd services (davinci-usb-gadget + sshd if present)
mkdir -p "$ROOTFS_STAGE/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/davinci-usb-gadget.service \
    "$ROOTFS_STAGE/etc/systemd/system/multi-user.target.wants/davinci-usb-gadget.service"
mkdir -p "$ROOTFS_STAGE/etc/systemd/system/bluetooth.target.wants"
ln -sf /etc/systemd/system/davinci-bt-addr.service \
    "$ROOTFS_STAGE/etc/systemd/system/bluetooth.target.wants/davinci-bt-addr.service"
for unit in sshd.service ssh.service; do
    if [ -e "$ROOTFS_STAGE/lib/systemd/system/$unit" ] || [ -e "$ROOTFS_STAGE/usr/lib/systemd/system/$unit" ]; then
        ln -sf "/lib/systemd/system/$unit" \
            "$ROOTFS_STAGE/etc/systemd/system/multi-user.target.wants/$unit"
        echo "Enabled $unit"
        break
    fi
done

# 2g. Add _greeter to input group directly in /etc/group (in addition to sysusers.d)
python3 - "$ROOTFS_STAGE" "$USER_NAME" "$ROOT_PASS" "$USER_PASS" <<'PYEOF'
import os, sys, subprocess

root, username, root_pass, user_pass = sys.argv[1:5]
passwd_p = os.path.join(root, "etc/passwd")
group_p = os.path.join(root, "etc/group")
shadow_p = os.path.join(root, "etc/shadow")
gshadow_p = os.path.join(root, "etc/gshadow")

def sha512_hash(pw):
    return subprocess.check_output(["openssl", "passwd", "-6", pw], text=True).strip()

def read_lines(p):
    with open(p, "r", encoding="utf-8") as f:
        return [l.rstrip("\n") for l in f]

def write_lines(p, lines, mode=None, uid=0, gid=0):
    tmp = p + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        for l in lines:
            f.write(l + "\n")
    os.chown(tmp, uid, gid)
    if mode is not None:
        os.chmod(tmp, mode)
    os.replace(tmp, p)

def write_tcb_shadow(acct, uid, pw_hash, auth_gid=27):
    tcb_dir = os.path.join(root, "etc/tcb", acct)
    os.makedirs(tcb_dir, exist_ok=True)
    os.chown(tcb_dir, uid, auth_gid)
    os.chmod(tcb_dir, 0o2710)
    sh_path = os.path.join(tcb_dir, "shadow")
    line = f"{acct}:{pw_hash}:19700:0:99999:7:::"
    write_lines(sh_path, [line], mode=0o640, uid=uid, gid=auth_gid)

def ensure_group_member(lines, grp, member):
    out = []
    found = False
    for line in lines:
        parts = line.split(":")
        if len(parts) >= 4 and parts[0] == grp:
            found = True
            members = [m for m in parts[3].split(",") if m]
            if member not in members:
                members.append(member)
            parts[3] = ",".join(members)
            out.append(":".join(parts))
        else:
            out.append(line)
    return out, found

def set_shadow_pw(lines, acct, pw_hash):
    out = []
    found = False
    for line in lines:
        parts = line.split(":")
        if parts[0] == acct:
            found = True
            parts[1] = pw_hash
            while len(parts) < 9:
                parts.append("")
            out.append(":".join(parts))
        else:
            out.append(line)
    if not found:
        out.append(f"{acct}:{pw_hash}:19700:0:99999:7:::")
    return out

passwd = read_lines(passwd_p)
group = read_lines(group_p)
shadow = read_lines(shadow_p)
existing_users = {l.split(":")[0] for l in passwd if l}
existing_groups = {l.split(":")[0] for l in group if l}

# 1. Ensure root password (both /etc/shadow and ALT Linux /etc/tcb/root/shadow)
root_hash = sha512_hash(root_pass)
shadow = set_shadow_pw(shadow, "root", root_hash)
write_tcb_shadow("root", 0, root_hash)

# 2. Ensure normal user exists (uid 1000) with desktop/mobile groups
if username not in existing_users:
    if username not in existing_groups:
        group.append(f"{username}:x:1000:")
        existing_groups.add(username)
    passwd.append(f"{username}:x:1000:1000:ALT Mobile User:/home/{username}:/bin/bash")
    home = os.path.join(root, "home", username)
    os.makedirs(home, exist_ok=True)
    os.chown(home, 1000, 1000)
    os.chmod(home, 0o700)
    print(f"Created user {username} (uid 1000)")
else:
    print(f"User {username} already exists in /etc/passwd")

user_hash = sha512_hash(user_pass)
shadow = set_shadow_pw(shadow, username, user_hash)
write_tcb_shadow(username, 1000, user_hash)

target_groups = ["wheel", "video", "render", "input", "audio", "dialout", "tty", "netdev", "plugdev", "bluetooth"]
for g in target_groups:
    group, ok = ensure_group_member(group, g, username)
    if ok:
        print(f"Added {username} to group {g}")

# 3. Ensure _greeter is in input group if present
if "_greeter" in existing_users:
    group, ok = ensure_group_member(group, "input", "_greeter")
    if ok:
        print("Added _greeter to group input")

write_lines(passwd_p, passwd, 0o644)
write_lines(group_p, group, 0o644)
write_lines(shadow_p, shadow, 0o400)

# Sync gshadow if present
if os.path.exists(gshadow_p):
    gshadow = read_lines(gshadow_p)
    for g in target_groups:
        gshadow, _ = ensure_group_member(gshadow, g, username)
    if "_greeter" in existing_users:
        gshadow, _ = ensure_group_member(gshadow, "input", "_greeter")
    write_lines(gshadow_p, gshadow, 0o600)
PYEOF

# 2h. Report what Qualcomm packages are already preinstalled in the tarball
echo "--- Preinstalled Qualcomm binaries check ---"
for b in rmtfs pd-mapper tqftpserv hexagonrpcd qrtr-ns qrtr-lookup msm-firmware-loader sshd greetd phrog phosh; do
    found="$(find "$ROOTFS_STAGE/usr/bin" "$ROOTFS_STAGE/usr/sbin" "$ROOTFS_STAGE/bin" "$ROOTFS_STAGE/sbin" -maxdepth 1 -name "$b" 2>/dev/null | head -n 1 || true)"
    printf '  %-22s %s\n' "$b" "${found:-MISSING (install via /root/post-install-alt.sh)}"
done
EOF

# Step 3: Build ESP FAT32 image (4K sectors)
log "Building 4K-sector FAT32 ESP image ($ESP_MIB MiB, UUID $BOOT_UUID)"
rm -rf "$ESP_STAGE" "$ESP_IMG"
mkdir -p "$ESP_STAGE/EFI/BOOT" "$ESP_STAGE/dtbs/qcom" "$ESP_STAGE/loader/entries"

cp "$PMOS_ROOT/boot/EFI/BOOT/BOOTAA64.EFI" "$ESP_STAGE/EFI/BOOT/BOOTAA64.EFI"
cp "$PMOS_ROOT/boot/vmlinuz" "$ESP_STAGE/vmlinuz"
cp "$PMOS_ROOT/boot/initramfs" "$ESP_STAGE/initramfs"
cp "$PMOS_ROOT/boot/dtbs/qcom/sm7150-xiaomi-davinci-samsung.dtb" "$ESP_STAGE/dtbs/qcom/"
cp "$PMOS_ROOT/boot/dtbs/qcom/sm7150-xiaomi-davinci-visionox.dtb" "$ESP_STAGE/dtbs/qcom/"
cp "$CONFIG_DIR/esp/loader/loader.conf" "$ESP_STAGE/loader/loader.conf"
sed -e "s|__BOOT_UUID__|$BOOT_UUID|g" -e "s|__ROOT_UUID__|$ROOT_UUID|g" \
    "$CONFIG_DIR/esp/loader/entries/alt-mobile.conf" > "$ESP_STAGE/loader/entries/alt-mobile.conf"

truncate -s "${ESP_MIB}M" "$ESP_IMG"
mkfs.fat -F 32 -S "$SECTOR_SIZE" -s 1 -i "$BOOT_UUID_RAW" -n "pmOS_boot" "$ESP_IMG" >/dev/null
mmd -i "$ESP_IMG" ::/EFI ::/EFI/BOOT ::/dtbs ::/dtbs/qcom ::/loader ::/loader/entries
mcopy -o -i "$ESP_IMG" "$ESP_STAGE/EFI/BOOT/BOOTAA64.EFI" ::/EFI/BOOT/BOOTAA64.EFI
mcopy -o -i "$ESP_IMG" "$ESP_STAGE/vmlinuz" ::/vmlinuz
mcopy -o -i "$ESP_IMG" "$ESP_STAGE/initramfs" ::/initramfs
mcopy -o -i "$ESP_IMG" "$ESP_STAGE/dtbs/qcom/sm7150-xiaomi-davinci-samsung.dtb" ::/dtbs/qcom/sm7150-xiaomi-davinci-samsung.dtb
mcopy -o -i "$ESP_IMG" "$ESP_STAGE/dtbs/qcom/sm7150-xiaomi-davinci-visionox.dtb" ::/dtbs/qcom/sm7150-xiaomi-davinci-visionox.dtb
mcopy -o -i "$ESP_IMG" "$ESP_STAGE/loader/loader.conf" ::/loader/loader.conf
mcopy -o -i "$ESP_IMG" "$ESP_STAGE/loader/entries/alt-mobile.conf" ::/loader/entries/alt-mobile.conf

# Step 4: Calculate partition layout (4K sectors, 1 MiB aligned)
TOTAL_SECTORS=$((DISK_MIB * 1024 * 1024 / SECTOR_SIZE))
P1_START=256                                # 1 MiB
P1_SIZE=$((ESP_MIB * 1024 * 1024 / SECTOR_SIZE))
P2_START=$((P1_START + P1_SIZE))
# Leave 256 sectors (1 MiB) at end for backup GPT header
P2_SIZE=$((TOTAL_SECTORS - P2_START - 256))
ROOT_MIB=$((P2_SIZE * SECTOR_SIZE / 1024 / 1024))

log "Layout (4K sectors): total=$TOTAL_SECTORS p1=[$P1_START + $P1_SIZE] (${ESP_MIB}M) p2=[$P2_START + $P2_SIZE] (${ROOT_MIB}M)"

# Step 5: Build ext4 rootfs image using fakeroot + mke2fs -d
log "Building ext4 rootfs image ($ROOT_MIB MiB, UUID $ROOT_UUID) via fakeroot"
rm -f "$ROOT_IMG"
truncate -s "$((P2_SIZE * SECTOR_SIZE))" "$ROOT_IMG"
fakeroot -i "$FAKER_STATE" mkfs.ext4 -F -b 4096 -L "pmOS_root" -U "$ROOT_UUID" \
    -O "^orphan_file,^metadata_csum_seed" \
    -d "$ROOTFS_STAGE" "$ROOT_IMG"

# Step 6: Assemble full 10 GiB GPT image (4K sectors)
log "Assembling GPT disk image -> $DISK_IMG"
rm -f "$DISK_IMG" "$SPARSE_IMG"
truncate -s "$((TOTAL_SECTORS * SECTOR_SIZE))" "$DISK_IMG"
sfdisk --sector-size "$SECTOR_SIZE" "$DISK_IMG" <<EOF
label: gpt
unit: sectors
sector-size: $SECTOR_SIZE

start=$P1_START, size=$P1_SIZE, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="pmOS_boot"
start=$P2_START, size=$P2_SIZE, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="pmOS_root"
EOF

dd if="$ESP_IMG" of="$DISK_IMG" bs="$SECTOR_SIZE" seek="$P1_START" conv=notrunc status=none
dd if="$ROOT_IMG" of="$DISK_IMG" bs="$SECTOR_SIZE" seek="$P2_START" conv=notrunc status=progress

# Step 7: Convert to Android sparse image for fastboot
log "Converting to Android sparse image -> $SPARSE_IMG"
img2simg "$DISK_IMG" "$SPARSE_IMG"

log "Running verification"
BOOT_UUID="$BOOT_UUID" ROOT_UUID="$ROOT_UUID" KVER="$KVER" \
    bash "$BASE_DIR/scripts/verify-image.sh" "$DISK_IMG" "$SPARSE_IMG"

log "BUILD COMPLETE"
ls -lh "$DISK_IMG" "$SPARSE_IMG"
