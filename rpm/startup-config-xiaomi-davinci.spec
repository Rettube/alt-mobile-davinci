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
Recommends: pd-mapper
Recommends: tqftpserv
Recommends: qrtr-tools
Recommends: msm-firmware-loader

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
mkdir -p %buildroot/usr/lib/systemd/system
mkdir -p %buildroot/usr/local/sbin
mkdir -p %buildroot/usr/lib/sysusers.d
mkdir -p %buildroot/usr/lib/udev/rules.d

install -m 0644 etc/modules-load.d/sm7150-davinci.conf %buildroot/etc/modules-load.d/
install -m 0644 etc/modprobe.d/sm7150-davinci.conf %buildroot/etc/modprobe.d/
install -m 0644 etc/NetworkManager/conf.d/10-ignore-usb-gadget.conf %buildroot/etc/NetworkManager/conf.d/
install -m 0644 etc/systemd/system/davinci-usb-gadget.service %buildroot/usr/lib/systemd/system/
install -m 0755 usr/local/sbin/davinci-usb-gadget.sh %buildroot/usr/local/sbin/
install -m 0644 usr/lib/sysusers.d/zz-phrog-greeter-input.conf %buildroot/usr/lib/sysusers.d/
install -m 0644 usr/lib/udev/rules.d/65-rmtfs.rules %buildroot/usr/lib/udev/rules.d/
install -m 0644 usr/lib/udev/rules.d/80-rmtfs-trigger.rules %buildroot/usr/lib/udev/rules.d/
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
/usr/local/sbin/davinci-usb-gadget.sh
/usr/lib/sysusers.d/zz-phrog-greeter-input.conf
/usr/lib/udev/rules.d/65-rmtfs.rules
/usr/lib/udev/rules.d/80-rmtfs-trigger.rules
/usr/lib/udev/rules.d/90-davinci-input.rules

%changelog
* Tue Dec 23 2026 ALT Mobile SM7150 Port <noreply@local> 1.0-alt1
- Initial hardware enablement config package for Xiaomi Mi 9T (davinci)
