# ALT Mobile Linux для Xiaomi Mi 9T (`davinci` / SM7150)

Воспроизводимый порт **ALT Mobile Sisyphus (`aarch64`, Phosh/phrog)** поверх штатного mainline-ядра и загрузчика **postmarketOS `7.1.0-rc3-sm7150`** с сохранением U-Boot в разделе `boot`.

> **Принципы этой сборки:**
> - Раздел `boot` (U-Boot) **не затрагивается**.
> - Используются **штатное ядро, initramfs, модули, firmware и DTB** из `chroot_rootfs_qcom-sm7150` (без экспериментальных патчей камеры / `lsm6dsm` / `fastrpc_mem`).
> - Штатный триггер IRQ тачскрина Goodix GT9886 в mainline DTB (`IRQ_TYPE_LEVEL_LOW = 0x08`) сохранён без изменений.
> - Сборка образа полностью воспроизводима и выполняется без `sudo` (через `fakeroot`, `mkfs.fat`, `mtools`, `sfdisk`, `mkfs.ext4 -d`, `img2simg`).

---

## Структура проекта

```text
alt-mobile-davinci/
├── build-image.sh                         # Воспроизводимая сборка GPT (4K) + sparse образа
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
│       │   └── sm7150-davinci.conf        # Чистые дефолты + комментарии для отладки
│       ├── etc/NetworkManager/conf.d/
│       │   └── 10-ignore-usb-gadget.conf  # usb0 не перехватывается NetworkManager
│       ├── etc/systemd/system/
│       │   ├── davinci-usb-gadget.service # Подъём USB CDC-NCM (172.16.42.1/24) для SSH
│       │   ├── hexagonrpcd-adsp-rootpd.service.d/10-davinci.conf
│       │   ├── hexagonrpcd-adsp-sensorspd.service.d/10-davinci.conf
│       │   └── rmtfs.service.d/10-order-tqftpserv.conf
│       ├── usr/local/sbin/
│       │   └── davinci-usb-gadget.sh      # Конфигурация configfs usb_gadget (18d1:d001)
│       ├── usr/lib/sysusers.d/
│       │   └── zz-phrog-greeter-input.conf # Доступ _greeter к input (тачскрин на экране входа)
│       ├── usr/lib/udev/rules.d/
│       │   ├── 65-rmtfs.rules             # Симлинк qcom_rmtfs_uio1 (из pmOS)
│       │   ├── 85-davinci-hexagonrpcd.rules # Автозапуск hexagonrpcd при появлении /dev/fastrpc-adsp
│       │   ├── 86-davinci-i2c-pm.rules    # Фикс зависания при касании: a84000.i2c power/control=on
│       │   └── 90-davinci-input.rules     # Классификация Goodix GT9886 как touchscreen
│       └── usr/share/alsa/ucm2/           # Профили звука Xiaomi/davinci + симлинки вариантов панели
├── rpm/                                   # Спеки для переноса в ALT Linux Sisyphus / hasher (aarch64)
│   ├── kernel-image-qualcomm-sm7150.spec
│   ├── alsa-ucm-conf-sm7150.spec
│   ├── startup-config-xiaomi-davinci.spec
│   └── config-sm7150-7.1.0-rc3
├── scripts/prepare-kernel-source.sh       # Создание исходного tar.xz для RPM
├── scripts/prepare-rpm-sources.sh         # Подготовка всех Source-файлов RPM
├── scripts/build-rpms.sh                  # Сборка RPM-пакетов через rpmbuild
├── scripts/
│   ├── post-install-alt.sh                # Копируется в /root/ образа: доустановка qcom-пакетов + диагностика
│   └── verify-image.sh                    # Автоматическая проверка GPT, ESP, ext4, прав и DTB
└── out/
    ├── alt-disk.img                       # Полный GPT-образ 10 GiB (секторы 4096 Б)
    ├── alt-disk.sparse.img                # Android sparse-образ для fastboot flash userdata
    └── build.log                          # Полный лог последней сборки
```

---

## Архитектура загрузки

```text
Qualcomm ABL -> U-Boot (раздел boot, НЕ трогаем)
             -> systemd-boot с ESP (p1, FAT32 4K, метка pmOS_boot, UUID 5CFD-FB0C)
             -> vmlinuz (7.1.0-rc3-sm7150 EFI zboot) + initramfs pmOS + dynamic DTB (samsung/visionox)
             -> initramfs pmOS монтирует ESP в /boot и корень p2 (ext4, UUID fb2dd7f0-0e45-4b6b-84e9-e1df6efeab07)
             -> switch_root -> /sbin/init ALT Mobile (systemd)
```

> **Почему в `/etc/fstab` нет строки `/boot`?**
> `init_functions.sh` в initramfs postmarketOS автоматически монтирует раздел `pmos_boot_uuid` в `/sysroot/boot` (rw) непосредственно перед `switch_root`.

---

## Сборка и проверка

```bash
cd /home/germanio/alt-mobile-davinci
./build-image.sh
```

Переопределяемые переменные окружения:
- `ALT_TAR` — путь к архиву rootfs ALT Mobile (по умолчанию `/home/germanio/Загрузки/alt-mobile-phosh-def-latest-aarch64.tar.xz`).
- `PMOS_ROOT` — путь к chroot pmOS (по умолчанию `/home/germanio/antigravity-arch/chroot_rootfs_qcom-sm7150`).
- `DISK_MIB` / `ESP_MIB` — размеры диска и ESP (по умолчанию `10240` и `480`).
- `ROOT_PASS` / `USER_NAME` / `USER_PASS` — учётные записи (по умолчанию `root`/`root` и `user`/`user` — **сразу смените после первого входа**).
- `SKIP_EXTRACT=1` — пересобрать образ из уже распакованного `work/rootfs` и `work/fakeroot.env`.

> **Особенности этой сборки ALT Mobile Sisyphus 2026.09 (phoenix):**
> - Пароли `root` и `user` прописываются одновременно в `/etc/shadow` и в **`/etc/tcb/<user>/shadow`** (`pam_tcb.so`, права `02710`/`0640`, группа `auth` `gid=27`).
> - В базовом архиве уже есть `sshd`, `greetd`, `phrog`; пакеты `rmtfs`, `pd-mapper`, `tqftpserv`, `qrtr-tools`, `msm-firmware-loader` доустанавливаются на устройстве через `/root/post-install-alt.sh`.
> - Итоговые размеры проверенных образов: `out/alt-disk.img` — **10 GiB**, `out/alt-disk.sparse.img` — **6.3 GiB** (`e2fsck -fn`: 0 ошибок, `magic=0xed26ff3a`).
> - На машинах с малым объёмом свободной RAM `build-image.sh` распаковывает `.tar.xz` через `xz -T1 -dc`, чтобы избежать OOM-kill (каждый блок архива ~201 MiB).

Проверка готового образа отдельно:

```bash
./scripts/verify-image.sh out/alt-disk.img out/alt-disk.sparse.img
```

---

## Прошивка (только после подтверждения!)

Перезапишет раздел `userdata` (текущую ОС на телефоне). Раздел `boot` (U-Boot) не изменяется.

```bash
# 1. Перевести телефон в режим fastboot (U-Boot / Qualcomm)
sudo fastboot devices

# 2. Прошить sparse-образ в userdata
sudo fastboot flash userdata /home/germanio/alt-mobile-davinci/out/alt-disk.sparse.img

# 3. Перезагрузить
sudo fastboot reboot
```

---

## Первый вход и настройка

После загрузки телефон поднимает USB CDC-NCM (`usb0`, `172.16.42.1/24`, VID:PID `18d1:d001`):

```bash
ssh user@172.16.42.1   # пароль: user (в группах wheel,video,render,input,audio,dialout,tty,...)
su -                   # пароль root: root (в базовом образе установлен su, без sudo)
```

После входа:
1. Смените пароли `passwd` (для `user`) и `su -c passwd` (для `root`).
2. Запустите скрипт доустановки Qualcomm-демонов (при наличии интернета) и диагностики:
   ```sh
   su -c /root/post-install-alt.sh
   ```
   Скрипт проверит `_greeter` в группе `input`, попытается установить из Sisyphus пакеты `rmtfs`, `pd-mapper`, `tqftpserv`, `qrtr-tools`, `msm-firmware-loader`, настроит `rmtfs -s -P -r` (безопасный режим read-only для EFS/IMEI) и выведет состояние экрана, тачскрина Goodix, звука, модулей и ошибок ядра.

---

## Исправленные ошибки (2026-12-26)

1. **Зависание и перезагрузка при касании экрана (`a84000.i2c` / `geni_i2c`)**
   - Причина: на ядре `7.1.0-rc3-sm7150` шина тачскрина `a84000.i2c` уходит в runtime autosuspend (`power/control=auto`, `runtime_status=suspended`), и первое обращение к ней — касание (`goodix-gtx8`) или прямое чтение `/dev/i2c-7` — мгновенно вешает SoC до аппаратного сброса. Штатный триггер IRQ Goodix (`0x08`, `IRQ_TYPE_LEVEL_LOW`) и DTB исправны.
   - Фикс: `config/rootfs-overlay/usr/lib/udev/rules.d/86-davinci-i2c-pm.rules` удерживает `power/control="on"` на `a84000.i2c`.
   - Проверено на живом устройстве: 679 IRQ без ошибок и зависаний.

2. **Цикл падений ADSP каждые 40 с (`sensor_process`), отсутствие Wi-Fi (`wld0`) и модема**
   - Причина: отсутствовали пакеты `rmtfs`, `tqftpserv`, `hexagonrpcd`, `qrtr-tools` и данные `/usr/share/qcom/sm7150/Xiaomi/davinci/` (`acdb`, `dsp`, `sensors`, `socinfo`), а юниты `hexagonrpcd-adsp-*` в ALT по умолчанию указывали `-R /var/lib/droid-juicer/sensors/`.
   - Фикс: установка `rmtfs`, `tqftpserv`, `hexagonrpcd`, `qrtr-tools` из Sisyphus, копирование `/usr/share/qcom/sm7150/Xiaomi/davinci/`, drop-in overrides `10-davinci.conf` и `10-order-tqftpserv.conf`, правило `85-davinci-hexagonrpcd.rules`, удаление дубликата `80-rmtfs-trigger.rules`.
   - Проверено на холодной загрузке: `adsp`/`cdsp`/`modem` — `running`, 0 падений ADSP, Wi-Fi `wld0` сканирует 2.4/5 ГГц, `qrtr0` отвечает по QMI.

3. **Ошибка загрузки `binder_linux`**
   - Модуль из `/etc/modules-load.d/anbox.conf` отсутствует в ядре `7.1.0-rc3-sm7150` — строка комментируется при сборке и в `post-install-alt.sh`.

## Проверка Goodix GT9886 на устройстве

В этом образе сохранён **штатный mainline DTB** (`interrupts-extended = <... 0x09 0x08>`, `IRQ_TYPE_LEVEL_LOW`).
При проблемах с тачскрином проверьте:
1. `cat /sys/devices/platform/soc@0/ac0000.geniqup/a84000.i2c/power/{control,runtime_status}` (должно быть `on` / `active`).
2. `dmesg | grep -i -E "goodix|gt9886|irq|oops|panic"`.
3. Какая панель установлена: `tr '\0' '\n' < /proc/device-tree/model`.

---

## Откат на postmarketOS

```bash
pmbootstrap install && pmbootstrap flasher flash_rootfs
```
(или прошить ранее сохранённый образ rootfs pmOS в раздел `userdata` через `fastboot flash userdata <pmos.img>`).

---

## RPM-пакеты для полноценного порта в ALT Linux

В каталоге `rpm/` подготовлены три спека для сборки в `hasher` / на `aarch64`-хосте ALT Linux:
- `kernel-image-qualcomm-sm7150.spec` + `config-sm7150-7.1.0-rc3` — ядро `sm7150-mainline` с `CONFIG_EFI_STUB=y`, `vmlinuz.efi`, ZSTD-модулями и штатными DTB.
- `alsa-ucm-conf-sm7150.spec` — ALSA UCM2 профили для `Xiaomi/davinci` (по аналогии с `alsa-ucm-conf-sdm845`).
- `startup-config-xiaomi-davinci.spec` — `udev`-правила, `sysusers.d`, `modules-load.d`, `davinci-usb-gadget.service` и NetworkManager-конфиг.

Для ядра с исправлением GT9886 подготовьте исходный архив и соберите пакеты:

```bash
./scripts/prepare-kernel-source.sh /path/to/sm7150-linux
./scripts/prepare-rpm-sources.sh /path/to/sm7150-linux
./scripts/build-rpms.sh
```

Патч `rpm/kernel-goodix-davinci.patch` добавляет повторное чтение повреждённого
Normandy-отчёта до трёх раз и сохраняет строгую проверку checksum. Он также
содержит текущие DTB-изменения для davinci. `boot`/U-Boot в эти пакеты не входит.
