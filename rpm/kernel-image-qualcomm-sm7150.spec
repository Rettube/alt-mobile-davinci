%define flavour qualcomm-sm7150
%define kversion 7.1.0
%define krelease rc3
%define full_kver %{kversion}-%{krelease}-%{flavour}

Name: kernel-image-%{flavour}
Version: %{kversion}
Release: alt1.touch1.%{krelease}

Summary: Mainline Linux kernel for Qualcomm SM7150 mobile devices (Xiaomi Mi 9T / davinci)
License: GPL-2.0-only
Group: System/Kernel and hardware
Url: https://github.com/sm7150-mainline/linux

ExclusiveArch: aarch64

Source0: linux-%{kversion}-%{krelease}-sm7150.tar.xz
Source1: config-sm7150-%{kversion}-%{krelease}
Patch2: kernel-goodix-davinci.patch

BuildRequires: bc bison flex gcc make
BuildRequires: libssl-devel libelf-devel dwarves
BuildRequires: zstd kmod cpio rsync perl

Provides: kernel = %{version}-%{release}
Provides: kernel-image = %{version}-%{release}

%description
Mainline Linux kernel (sm7150-mainline fork, v%{kversion}-%{krelease}) configured
for Qualcomm Snapdragon 730/730G/732G (SM7150) devices including Xiaomi Mi 9T
(davinci). Built with CONFIG_EFI_STUB=y for U-Boot + systemd-boot boot flow,
ZSTD-compressed modules and firmware loader support, MSM DPU/DSI DRM, UFS,
QRTR/Q6V5 remoteproc, ath10k_snoc Wi-Fi, btqca Bluetooth, Goodix GT9886
touchscreen, and USB configfs CDC-NCM/RNDIS.

Stock mainline DTBs (including IRQ_TYPE_LEVEL_LOW for Goodix GT9886) are
preserved unmodified.

%prep
%setup -n linux-%{kversion}-%{krelease}-sm7150
%patch -P 2 -p1
cp %SOURCE1 .config

%build
make ARCH=arm64 olddefconfig
scripts/config --file .config --disable ARM64_MTE --enable SHADOW_CALL_STACK
sed -i -E '/^CONFIG_ARM64_MTE=/d; /^# CONFIG_ARM64_MTE is not set$/d; /^CONFIG_SHADOW_CALL_STACK=/d' .config
printf '%s\n' '# CONFIG_ARM64_MTE is not set' 'CONFIG_SHADOW_CALL_STACK=y' >> .config
sed -i -E '/^CONFIG_ARM64_MTE=/d; /^CONFIG_SHADOW_CALL_STACK=/d' include/config/auto.conf
printf '%s\n' 'CONFIG_SHADOW_CALL_STACK=y' >> include/config/auto.conf
touch include/config/auto.conf include/generated/autoconf.h
make ARCH=arm64 KCFLAGS=-Wno-error=incompatible-pointer-types \
    %{?_smp_mflags} vmlinuz.efi dtbs modules

%install
mkdir -p %buildroot/boot/dtbs/%{full_kver}/qcom
mkdir -p %buildroot/lib/modules/%{full_kver}

install -m 0644 arch/arm64/boot/vmlinuz.efi %buildroot/boot/vmlinuz-%{full_kver}
install -m 0644 System.map %buildroot/boot/System.map-%{full_kver}
install -m 0644 .config %buildroot/boot/config-%{full_kver}

install -m 0644 arch/arm64/boot/dts/qcom/sm7150-*.dtb \
    %buildroot/boot/dtbs/%{full_kver}/qcom/

make ARCH=arm64 INSTALL_MOD_PATH=%buildroot INSTALL_MOD_STRIP=1 modules_install
rm -f %buildroot/lib/modules/%{full_kver}/{build,source}

%post
/sbin/depmod -a %{full_kver} || :
if [ -x /usr/bin/make-initrd ]; then
    echo "NOTE: configure /etc/initrd.mk for UFS/SM7150 modules before running make-initrd -k %{full_kver}"
fi

%files
/boot/vmlinuz-%{full_kver}
/boot/System.map-%{full_kver}
/boot/config-%{full_kver}
/boot/dtbs/%{full_kver}/
/lib/modules/%{full_kver}/

%changelog
* Fri Dec 25 2026 ALT Mobile SM7150 Port <noreply@local> 7.1.0-alt1.touch1.rc3
- Add Goodix GT9886 report retry before rejecting a torn checksum packet
- Add davinci camera, LSM6DSM and fastrpc device-tree enablement
- Keep the Samsung touchscreen IRQ and reset GPIO values unchanged
