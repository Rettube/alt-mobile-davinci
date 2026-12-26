#!/bin/sh
# Run on booted ALT Mobile (Xiaomi Mi 9T / davinci) as root over SSH.
# Installs Qualcomm userspace daemons from Sisyphus, ensures greeter input access,
# and prints a hardware health summary.
set -eu

if [ "$(id -u)" -ne 0 ]; then
    echo "Run as root" >&2
    exit 1
fi

echo "==> [1/4] Ensuring _greeter is in input group (touchscreen on login screen)"
if id _greeter >/dev/null 2>&1; then
    usermod -aG input _greeter || true
fi
systemd-sysusers /usr/lib/sysusers.d/zz-phrog-greeter-input.conf 2>/dev/null || true

echo "==> [2/4] Installing Qualcomm userspace stack from ALT Sisyphus (if network is up)"
if command -v apt-get >/dev/null 2>&1; then
    if apt-get update; then
        apt-get install -y rmtfs tqftpserv hexagonrpcd qrtr-tools pd-mapper bluez-btmgmt || true
    else
        echo "WARNING: apt-get update failed (no internet?); skipping package install." >&2
    fi
fi

echo "==> [3/4] Configuring and enabling Qualcomm and stability fixes"
# Remove duplicate trigger rule (ALT rmtfs package installs /usr/lib/udev/rules.d/rmtfs.rules)
rm -f /usr/lib/udev/rules.d/80-rmtfs-trigger.rules

# Disable missing binder_linux autoload from anbox-kernel-conf (not built in 7.1.0-rc3-sm7150)
if [ -f /etc/modules-load.d/anbox.conf ]; then
    sed -i "s/^binder_linux$/# binder_linux (disabled: not built in 7.1.0-rc3-sm7150 kernel)/" \
        /etc/modules-load.d/anbox.conf
fi

# Point hexagonrpcd at Xiaomi Mi 9T (davinci) assets instead of ALT's hardcoded /var/lib/droid-juicer/sensors/
if [ -f /usr/lib/systemd/system/hexagonrpcd-adsp-rootpd.service ]; then
    mkdir -p /etc/systemd/system/hexagonrpcd-adsp-rootpd.service.d
    cat > /etc/systemd/system/hexagonrpcd-adsp-rootpd.service.d/10-davinci.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/bin/hexagonrpcd -f /dev/fastrpc-adsp -d adsp -R /usr/share/qcom/sm7150/Xiaomi/davinci
EOF
fi
if [ -f /usr/lib/systemd/system/hexagonrpcd-adsp-sensorspd.service ]; then
    mkdir -p /etc/systemd/system/hexagonrpcd-adsp-sensorspd.service.d
    cat > /etc/systemd/system/hexagonrpcd-adsp-sensorspd.service.d/10-davinci.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/bin/hexagonrpcd -f /dev/fastrpc-adsp -d adsp -s -R /usr/share/qcom/sm7150/Xiaomi/davinci
EOF
fi

# Ensure tqftpserv is up before rmtfs starts the modem remoteproc
if [ -f /usr/lib/systemd/system/rmtfs.service ]; then
    mkdir -p /etc/systemd/system/rmtfs.service.d
    cat > /etc/systemd/system/rmtfs.service.d/10-order-tqftpserv.conf <<'EOF'
[Unit]
Wants=tqftpserv.service
After=tqftpserv.service
EOF
fi

# Trigger hexagonrpcd on /dev/fastrpc-adsp appearance & prevent a84000.i2c autosuspend freeze on touch
cat > /etc/udev/rules.d/85-davinci-hexagonrpcd.rules <<'EOF'
ACTION=="add", SUBSYSTEM=="misc", KERNEL=="fastrpc-adsp", TAG+="systemd", ENV{SYSTEMD_WANTS}+="hexagonrpcd-adsp-rootpd.service hexagonrpcd-adsp-sensorspd.service"
EOF
cat > /etc/udev/rules.d/86-davinci-i2c-pm.rules <<'EOF'
ACTION=="add|change|bind", SUBSYSTEM=="platform", KERNEL=="888000.i2c|890000.i2c|a84000.i2c|a8c000.i2c", TEST=="power/control", ATTR{power/control}="on"
EOF
udevadm control --reload-rules || true
systemctl daemon-reload

for svc in davinci-usb-gadget.service sshd.service tqftpserv.service rmtfs.service hexagonrpcd-adsp-rootpd.service hexagonrpcd-adsp-sensorspd.service ModemManager.service; do
    if systemctl list-unit-files "$svc" >/dev/null 2>&1 && [ "$(systemctl list-unit-files "$svc" --no-legend | wc -l)" -gt 0 ]; then
        systemctl enable "$svc" || true
    fi
done

# Configure rmtfs to read-only partition mode (-s -P -r) matching postmarketOS safety default
if [ -f /usr/lib/systemd/system/rmtfs.service ] && ! grep -q "rmtfs -r -P -s" /usr/lib/systemd/system/rmtfs.service && [ ! -f /etc/systemd/system/rmtfs.service.d/10-davinci-ro.conf ]; then
    mkdir -p /etc/systemd/system/rmtfs.service.d
    cat > /etc/systemd/system/rmtfs.service.d/10-davinci-ro.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/bin/rmtfs -s -P -r
EOF
    systemctl daemon-reload
fi

echo "==> [4/4] Hardware diagnostic summary"
echo "--- Kernel ---"
uname -a
echo "--- Display panel / DT model ---"
tr '\0' '\n' < /proc/device-tree/model 2>/dev/null || true
echo "--- DRI devices ---"
ls -la /dev/dri 2>/dev/null || true
echo "--- Input devices (Goodix) ---"
grep -i -B1 -A4 goodix /proc/bus/input/devices 2>/dev/null || echo "Goodix not found in /proc/bus/input/devices"
echo "--- Sound cards ---"
cat /proc/asound/cards 2>/dev/null || true
echo "--- Loaded Qualcomm modules ---"
lsmod | grep -E "qrtr|qcom|ath10k|btqca|sm8250|ipa|msm|goodix" || true
echo "--- Recent kernel errors ---"
dmesg -l err,crit,alert,emerg 2>/dev/null | tail -n 30 || true
echo "--- Greeter groups ---"
id _greeter 2>/dev/null || true
echo "--- Enabled qcom services ---"
systemctl status --no-pager davinci-usb-gadget rmtfs tqftpserv hexagonrpcd-adsp-rootpd hexagonrpcd-adsp-sensorspd 2>/dev/null | head -n 50 || true
