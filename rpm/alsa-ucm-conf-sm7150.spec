Name: alsa-ucm-conf-sm7150
Version: 1.0
Release: alt1

Summary: ALSA Use Case Manager configuration files for Qualcomm SM7150 (Xiaomi Mi 9T / davinci)
License: BSD-3-Clause
Group: Sound
BuildArch: noarch

Source0: alsa-ucm-conf-sm7150-%{version}.tar.xz

Requires: alsa-ucm-conf

%description
ALSA UCM2 profiles and panel-variant symlinks for Xiaomi Mi 9T / Redmi K20
(davinci, SM7150) extracted from the working postmarketOS SM7150 port.

%prep
%setup -q

%build
# Data-only package

%install
mkdir -p %buildroot%_datadir/alsa/ucm2/Xiaomi/davinci
mkdir -p %buildroot%_datadir/alsa/ucm2/conf.d/sm8250

install -m 0644 Xiaomi/davinci/HiFi.conf \
    %buildroot%_datadir/alsa/ucm2/Xiaomi/davinci/HiFi.conf
install -m 0644 "conf.d/sm8250/Xiaomi Mi 9T.conf" \
    "%buildroot%_datadir/alsa/ucm2/conf.d/sm8250/Xiaomi Mi 9T.conf"

for link in \
    xiaomi-XiaomiMi9T-.conf \
    xiaomi-XiaomiMi9TSamsung.conf \
    xiaomi-XiaomiMi9TSamsung-.conf \
    xiaomi-XiaomiMi9TVisionox.conf \
    xiaomi-XiaomiMi9TVisionox-.conf; do
    ln -s "Xiaomi Mi 9T.conf" "%buildroot%_datadir/alsa/ucm2/conf.d/sm8250/$link"
done

%files
%_datadir/alsa/ucm2/Xiaomi/davinci/
"%_datadir/alsa/ucm2/conf.d/sm8250/Xiaomi Mi 9T.conf"
%_datadir/alsa/ucm2/conf.d/sm8250/xiaomi-XiaomiMi9T*.conf

%changelog
* Tue Dec 23 2026 ALT Mobile SM7150 Port <noreply@local> 1.0-alt1
- Initial ALT Mobile ALSA UCM2 package for Xiaomi Mi 9T (davinci / SM7150)
