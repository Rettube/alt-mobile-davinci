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
        apt-get install -y rmtfs pd-mapper tqftpserv qrtr-tools msm-firmware-loader || true
    else
        echo "WARNING: apt-get update failed (no internet?); skipping package install." >&2
    fi
fi

echo "==> [3/4] Enabling available Qualcomm and debug services"
for svc in davinci-usb-gadget.service sshd.service qrtr-ns.service pd-mapper.service tqftpserv.service rmtfs.service ModemManager.service; do
    if systemctl list-unit-files "$svc" >/dev/null 2>&1 && [ "$(systemctl list-unit-files "$svc" --no-legend | wc -l)" -gt 0 ]; then
        systemctl enable "$svc" || true
    fi
done

# Configure rmtfs to read-only partition mode (-s -P -r) matching postmarketOS safety default
if [ -f /usr/lib/systemd/system/rmtfs.service ] && [ ! -f /etc/systemd/system/rmtfs.service.d/10-davinci-ro.conf ]; then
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
systemctl status --no-pager davinci-usb-gadget rmtfs pd-mapper tqftpserv qrtr-ns 2>/dev/null | head -n 40 || true
