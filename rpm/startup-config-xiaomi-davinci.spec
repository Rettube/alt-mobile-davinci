Name: startup-config-xiaomi-davinci
Version: 1.0
Release: alt1

Summary: Userspace hardware enablement for ALT Mobile on Xiaomi Mi 9T (davinci / SM7150)
License: MIT
Group: System/Configuration/Hardware
BuildArch: noarch

Source0: startup-config-xiaomi-davinci-%{version}.tar.xz

Requires: systemd
Requires: udev
Requires: alsa-ucm-conf-sm7150
Recommends: rmtfs
Recommends: tqftpserv
Recommends: hexagonrpcd
Recommends: qrtr-tools

%description
Configuration overlay for running ALT Mobile (Phosh/phrog) on Xiaomi Mi 9T
(davinci, SM7150):
- modules-load.d and modprobe.d defaults for SM7150
- udev rules for rmtfs and Goodix GT9886 touchscreen
- sysusers.d rule adding _greeter to the input group (touch on login screen)
- USB CDC-NCM gadget service (usb0 172.16.42.1/24) for debug SSH
- NetworkManager rule leaving usb0 unmanaged

%prep
%setup -q

%build
# Configuration-only package

%install
mkdir -p %buildroot/etc/modules-load.d
mkdir -p %buildroot/etc/modprobe.d
mkdir -p %buildroot/etc/NetworkManager/conf.d
mkdir -p %buildroot/usr/lib/systemd/system/hexagonrpcd-adsp-rootpd.service.d
mkdir -p %buildroot/usr/lib/systemd/system/hexagonrpcd-adsp-sensorspd.service.d
mkdir -p %buildroot/usr/lib/systemd/system/rmtfs.service.d
mkdir -p %buildroot/usr/local/sbin
mkdir -p %buildroot/usr/lib/sysusers.d
mkdir -p %buildroot/usr/lib/udev/rules.d

install -m 0644 etc/modules-load.d/sm7150-davinci.conf %buildroot/etc/modules-load.d/
install -m 0644 etc/modprobe.d/sm7150-davinci.conf %buildroot/etc/modprobe.d/
install -m 0644 etc/NetworkManager/conf.d/10-ignore-usb-gadget.conf %buildroot/etc/NetworkManager/conf.d/
install -m 0644 etc/systemd/system/davinci-usb-gadget.service %buildroot/usr/lib/systemd/system/
install -m 0644 etc/systemd/system/hexagonrpcd-adsp-rootpd.service.d/10-davinci.conf %buildroot/usr/lib/systemd/system/hexagonrpcd-adsp-rootpd.service.d/
install -m 0644 etc/systemd/system/hexagonrpcd-adsp-sensorspd.service.d/10-davinci.conf %buildroot/usr/lib/systemd/system/hexagonrpcd-adsp-sensorspd.service.d/
install -m 0644 etc/systemd/system/rmtfs.service.d/10-order-tqftpserv.conf %buildroot/usr/lib/systemd/system/rmtfs.service.d/
install -m 0755 usr/local/sbin/davinci-usb-gadget.sh %buildroot/usr/local/sbin/
install -m 0644 usr/lib/sysusers.d/zz-phrog-greeter-input.conf %buildroot/usr/lib/sysusers.d/
install -m 0644 usr/lib/udev/rules.d/65-rmtfs.rules %buildroot/usr/lib/udev/rules.d/
install -m 0644 usr/lib/udev/rules.d/85-davinci-hexagonrpcd.rules %buildroot/usr/lib/udev/rules.d/
install -m 0644 usr/lib/udev/rules.d/86-davinci-i2c-pm.rules %buildroot/usr/lib/udev/rules.d/
install -m 0644 usr/lib/udev/rules.d/90-davinci-input.rules %buildroot/usr/lib/udev/rules.d/

%post
%post_service davinci-usb-gadget

%preun
%preun_service davinci-usb-gadget

%files
%config(noreplace) /etc/modules-load.d/sm7150-davinci.conf
%config(noreplace) /etc/modprobe.d/sm7150-davinci.conf
%config(noreplace) /etc/NetworkManager/conf.d/10-ignore-usb-gadget.conf
/usr/lib/systemd/system/davinci-usb-gadget.service
/usr/lib/systemd/system/hexagonrpcd-adsp-rootpd.service.d/10-davinci.conf
/usr/lib/systemd/system/hexagonrpcd-adsp-sensorspd.service.d/10-davinci.conf
/usr/lib/systemd/system/rmtfs.service.d/10-order-tqftpserv.conf
/usr/local/sbin/davinci-usb-gadget.sh
/usr/lib/sysusers.d/zz-phrog-greeter-input.conf
/usr/lib/udev/rules.d/65-rmtfs.rules
/usr/lib/udev/rules.d/85-davinci-hexagonrpcd.rules
/usr/lib/udev/rules.d/86-davinci-i2c-pm.rules
/usr/lib/udev/rules.d/90-davinci-input.rules

%changelog
* Sat Dec 26 2026 ALT Mobile SM7150 Port <noreply@local> 1.0-alt2
- Fix instant SoC freeze on touch via a84000.i2c runtime PM udev rule
- Add hexagonrpcd drop-ins (-R /usr/share/qcom/sm7150/Xiaomi/davinci) and udev trigger
- Order rmtfs after tqftpserv and drop duplicate 80-rmtfs-trigger.rules

* Tue Dec 23 2026 ALT Mobile SM7150 Port <noreply@local> 1.0-alt1
- Initial hardware enablement config package for Xiaomi Mi 9T (davinci)
