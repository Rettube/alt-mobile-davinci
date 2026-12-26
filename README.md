# ALT Mobile Linux для Xiaomi Mi 9T (`davinci` / SM7150)

Воспроизводимый порт **ALT Mobile Sisyphus (`aarch64`, Phosh / phrog)** поверх mainline-ядра и загрузчика **postmarketOS `7.1.0-rc3-sm7150`** с сохранением U-Boot в разделе `boot`.

## Статус оборудования

| Подсистема | Статус | Примечание |
| :--- | :---: | :--- |
| **Экран и тачскрин** (`Goodix GT9886`) | ✅ | Исправлено зависание на `geni_i2c` (`86-davinci-i2c-pm.rules`), доступ `_greeter` к `input` |
| **Wi-Fi** (`ath10k_snoc`, `wld0`) | ✅ | 2.4 / 5 ГГц работают через `NetworkManager` + `tqftpserv` + `rmtfs` |
| **Bluetooth** (`WCN3990`, `hci0`) | ✅ | Статический public-адрес через `davinci-bt-addr.service` (`btmgmt`) |
| **Звук** (`snd_soc_sm8250` / PipeWire) | ✅ | Динамик (`Speaker playback`) через ALSA UCM2 (`Xiaomi/davinci`) |
| **Модем** (`qcom_q6v5_mss` / QMI) | ✅ | `ModemManager` + `rmtfs -s -P -r` + `pd-mapper` (требуется SIM-карта) |
| **USB-сеть (SSH)** (`usb0`) | ✅ | CDC-NCM `172.16.42.1/24` (`davinci-usb-gadget.service`) |
| **ADSP / сенсоры** (`hexagonrpcd`) | ✅ | `rootpd` и `sensorspd` с ресурсами `/usr/share/qcom/sm7150/Xiaomi/davinci/` |

> **Принципы сборки:**
> - Раздел `boot` (U-Boot) **не затрагивается** — образ прошивается в `userdata`.
> - Используются штатное ядро, `initramfs`, модули, `firmware` и DTB (`IRQ_TYPE_LEVEL_LOW = 0x08`) из `chroot_rootfs_qcom-sm7150`.
> - Сборка полностью воспроизводима и выполняется без `sudo` (`fakeroot`, `mkfs.fat`, `mtools`, `sfdisk`, `mkfs.ext4 -d`, `img2simg`).

---

## Структура репозитория

```text
alt-mobile-davinci/
├── build-image.sh                         # Сборка GPT (4K) + Android sparse образа
├── config/
│   ├── esp/loader/
│   │   ├── loader.conf                    # systemd-boot: default alt-mobile.conf, timeout 3
│   │   └── entries/alt-mobile.conf        # Параметры загрузки pmOS kernel/initramfs -> ALT rootfs
│   └── rootfs-overlay/
│       ├── etc/hostname                   # alt-mobile-davinci
│       ├── etc/fstab                      # Корень по UUID (ext4); /boot монтирует pmOS initramfs
│       ├── etc/modules-load.d/
│       │   └── sm7150-davinci.conf        # QRTR, Q6V5, ath10k_snoc, btqca, snd_soc_sm8250, ipa
│       ├── etc/modprobe.d/
│       │   └── sm7150-davinci.conf        # Дефолты и заметки по отладке
│       ├── etc/NetworkManager/conf.d/
│       │   └── 10-ignore-usb-gadget.conf  # usb0 не перехватывается NetworkManager
│       ├── etc/systemd/system/
│       │   ├── davinci-usb-gadget.service # USB CDC-NCM (172.16.42.1/24) для SSH
│       │   ├── davinci-bt-addr.service    # Назначение static public-addr для hci0 до bluetoothd
│       │   ├── ModemManager.service.d/10-davinci.conf
│       │   ├── hexagonrpcd-adsp-rootpd.service.d/10-davinci.conf
│       │   ├── hexagonrpcd-adsp-sensorspd.service.d/10-davinci.conf
│       │   └── rmtfs.service.d/10-order-tqftpserv.conf
│       ├── usr/local/sbin/
│       │   ├── davinci-usb-gadget.sh      # Конфигурация configfs usb_gadget (18d1:d001)
│       │   └── davinci-bt-addr.sh         # Генерация и установка BD-адреса из /etc/machine-id
│       ├── usr/lib/sysusers.d/
│       │   └── zz-phrog-greeter-input.conf # Доступ _greeter к input (тачскрин на экране входа)
│       ├── usr/lib/udev/rules.d/
│       │   ├── 65-rmtfs.rules             # Симлинк qcom_rmtfs_uio1
│       │   ├── 85-davinci-hexagonrpcd.rules # Автозапуск hexagonrpcd при появлении /dev/fastrpc-adsp
│       │   ├── 86-davinci-i2c-pm.rules    # Фикс зависания на geni_i2c (power/control=on)
│       │   └── 90-davinci-input.rules     # Классификация Goodix GT9886 как touchscreen
│       └── usr/share/alsa/ucm2/           # Профили звука Xiaomi/davinci
├── rpm/                                   # Спеки и патчи для сборки RPM в ALT Linux
│   ├── kernel-image-qualcomm-sm7150.spec
│   ├── kernel-goodix-davinci.patch
│   ├── alsa-ucm-conf-sm7150.spec
│   ├── startup-config-xiaomi-davinci.spec
│   └── config-sm7150-7.1.0-rc3
└── scripts/
    ├── post-install-alt.sh                # Доустановка qcom/btmgmt-пакетов + диагностика на устройстве
    ├── verify-image.sh                    # Проверка GPT, ESP, ext4, прав и DTB
    ├── prepare-kernel-source.sh
    ├── prepare-rpm-sources.sh
    └── build-rpms.sh
```

---

## Архитектура загрузки

```text
Qualcomm ABL -> U-Boot (раздел boot, НЕ трогаем)
             -> systemd-boot с ESP (p1, FAT32 4K, метка pmOS_boot, UUID 5CFD-FB0C)
             -> vmlinuz (7.1.0-rc3-sm7150 EFI zboot) + initramfs pmOS + DTB (samsung/visionox)
             -> initramfs pmOS монтирует ESP в /boot и корень p2 (ext4, UUID fb2dd7f0-0e45-4b6b-84e9-e1df6efeab07)
             -> switch_root -> /sbin/init ALT Mobile (systemd)
```

---

## Сборка и прошивка

### 1. Сборка образа

```bash
cd /home/germanio/alt-mobile-davinci
./build-image.sh
```

Основные переменные окружения:
- `ALT_TAR` — архив rootfs ALT Mobile (по умолчанию `/home/germanio/Загрузки/alt-mobile-phosh-def-latest-aarch64.tar.xz`).
- `PMOS_ROOT` — chroot postmarketOS (по умолчанию `/home/germanio/antigravity-arch/chroot_rootfs_qcom-sm7150`).
- `DISK_MIB` / `ESP_MIB` — размеры диска и ESP (`10240` и `480`).
- `ROOT_PASS` / `USER_NAME` / `USER_PASS` — учётные записи (`root`/`root`, `user`/`user`).
- `SKIP_EXTRACT=1` — пересобрать образ без повторной распаковки `ALT_TAR`.

Отдельная проверка готового образа:

```bash
./scripts/verify-image.sh out/alt-disk.img out/alt-disk.sparse.img
```

### 2. Прошивка (в `userdata`)

```bash
sudo fastboot devices
sudo fastboot flash userdata out/alt-disk.sparse.img
sudo fastboot reboot
```

---

## Первый вход и доустановка пакетов

После загрузки телефон поднимает USB CDC-NCM (`172.16.42.1/24`):

```bash
ssh user@172.16.42.1   # пароль: user
su -                   # пароль root: root (или пароль, заданный в мастере первого входа)
```

Для установки Qualcomm-демонов (`rmtfs`, `tqftpserv`, `hexagonrpcd`, `qrtr-tools`, `pd-mapper`, `bluez-btmgmt`) и проверки подсистем выполните на телефоне (при наличии интернета):

```sh
su -c /root/post-install-alt.sh
```

---

## Ключевые исправления

1. **Зависание и перезагрузка при касании (`geni_i2c` runtime autosuspend)**
   - **Причина:** на ядре `7.1.0-rc3-sm7150` контроллеры `geni_i2c` (`a84000.i2c`, `890000.i2c`, `888000.i2c`, `a8c000.i2c`) уходят в `runtime_status=suspended` (`power/control=auto`), после чего обращение к шине при касании вызывает жёсткое зависание SoC.
   - **Решение:** [86-davinci-i2c-pm.rules](config/rootfs-overlay/usr/lib/udev/rules.d/86-davinci-i2c-pm.rules) переводит все 4 шины `geni_i2c` в `power/control="on"`.

2. **Bluetooth (`WCN3990` / `hci0`)**
   - **Причина:** контроллер `hci0` запускается без валидного BD-адреса (`Operation not supported` / `unconfigured`), из-за чего `bluetoothd` не видит адаптер.
   - **Решение:** [davinci-bt-addr.sh](config/rootfs-overlay/usr/local/sbin/davinci-bt-addr.sh) и [davinci-bt-addr.service](config/rootfs-overlay/etc/systemd/system/davinci-bt-addr.service) задают стабильный public-адрес через `btmgmt --index 0 public-addr` до старта `bluetooth.service`.

3. **Wi-Fi, модем и ADSP**
   - Ресурсы `/usr/share/qcom/sm7150/Xiaomi/davinci/` копируются в образ; `hexagonrpcd` и `rmtfs` настроены через drop-in overrides; для `ModemManager` добавлен [10-davinci.conf](config/rootfs-overlay/etc/systemd/system/ModemManager.service.d/10-davinci.conf) с зависимостью от `rmtfs.service` и `tqftpserv.service`.

4. **`binder_linux`**
   - Отсутствующий в `7.1.0-rc3-sm7150` модуль комментируется в `/etc/modules-load.d/anbox.conf`.

---

## Откат на postmarketOS

```bash
pmbootstrap install && pmbootstrap flasher flash_rootfs
```

---

## RPM-пакеты для ALT Linux

В каталоге `rpm/` находятся спеки для сборки в `hasher` / на `aarch64`-хосте ALT Linux:
- `kernel-image-qualcomm-sm7150.spec` + `kernel-goodix-davinci.patch`
- `alsa-ucm-conf-sm7150.spec`
- `startup-config-xiaomi-davinci.spec`

```bash
./scripts/prepare-kernel-source.sh /path/to/sm7150-linux
./scripts/prepare-rpm-sources.sh /path/to/sm7150-linux
./scripts/build-rpms.sh
```
