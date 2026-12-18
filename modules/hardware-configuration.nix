{ config, pkgs, lib, ... }:

let
  # UUID дисков
  bootUUID = "59A7-C7F6";                                     # EFI раздел
  sysUUID = "1964f286-7b1d-40df-8201-5824671e9631";           # корень системы + библиотека NIX + home
  sysBackupUUID = "67a25908-e1e2-4e53-a04b-909418c0eff8";     # второй раздел системного диска @ai, @sys-archiv, swap

  gamesUUID = "897f0999-d31e-45d1-b186-6822c7d17477";         # игры
  musicUUID = "3615f1b6-bb2e-4254-b795-f08e9a542523";         # музыка
  dataUUID = "09024d77-6155-4db0-ae3c-5655858a83ad";          # 1.8TB общий для всех подтомов btrfs
in

{
  # ========== ОСНОВНОЙ ДИСК ==========
  fileSystems = {
    "/boot" = {
      device = "/dev/disk/by-uuid/${bootUUID}";
      fsType = "vfat";
      options = [ "fmask=0077" "dmask=0077" ];
    };

    "/" = {
      device = "/dev/disk/by-uuid/${sysUUID}";
      fsType = "btrfs";
      options = [ "subvol=@" "compress=zstd" "noatime" "space_cache=v2" "ssd" "discard=async" ];
      neededForBoot = true;
    };

    "/nix" = {
      device = "/dev/disk/by-uuid/${sysUUID}";
      fsType = "btrfs";
      options = [ "subvol=@nix" "compress=zstd" "noatime" "space_cache=v2" "ssd" "discard=async" ];
      neededForBoot = true;
    };

    "/home" = {
      device = "/dev/disk/by-uuid/${sysUUID}";
      fsType = "btrfs";
      options = [ "subvol=@home" "compress=zstd" "noatime" "space_cache=v2" "ssd" "discard=async" ];
      neededForBoot = true;
    };


    # ========== ДОПОЛНИТЕЛЬНЫЕ ДИСКИ ==========
    # SSD раздел бэкапа с несколькими подтомами
    "/mnt/sys_archiv" = {
      device = "/dev/disk/by-uuid/${sysBackupUUID}";
      fsType = "btrfs";
      options = [ "subvol=@sys-archiv" "compress=zstd" "noatime" "space_cache=v2" "ssd" "discard=async" ];
    };

    "/mnt/ai" = {
      device = "/dev/disk/by-uuid/${sysBackupUUID}";
      fsType = "btrfs";
      options = [ "subvol=@ai" "compress=zstd" "noatime" "space_cache=v2" "ssd" "discard=async" ];
    };

    # ========== SWAP НА ДИСКЕ ==========
    # Подтом @swap на бэкап-SSD. nodatacow обязателен: иначе swapon откажет с "Invalid argument" ( особые права на директорию, проверка - sudo lsattr -d /swap )
    "/swap" = {
      device = "/dev/disk/by-uuid/${sysBackupUUID}";
      fsType = "btrfs";
      options = [ "subvol=@swap" "noatime" "nodatacow" ];
      neededForBoot = true;
    };

    # NVMe SSD для игр (ext4)
    "/mnt/games" = {
      device = "/dev/disk/by-uuid/${gamesUUID}";
      fsType = "ext4";
      options = [ "rw" "noatime"];
    # neededForBoot = true;
    };

    # HDD для музыки (btrfs с подтомом @music)
    "/mnt/music" = {
      device = "/dev/disk/by-uuid/${musicUUID}";
      fsType = "btrfs";
      options = [ "subvol=@music" "compress=zstd" "noatime" "space_cache=v2" ];
    };

  # HDD с несколькими подтомами
    "/mnt/archiv" = {
      device = "/dev/disk/by-uuid/${dataUUID}";
      fsType = "btrfs";
      options = [ "subvol=@archiv" "compress=zstd" "noatime" "space_cache=v2" ];
    };

    "/mnt/docs" = {
      device = "/dev/disk/by-uuid/${dataUUID}";
      fsType = "btrfs";
      options = [ "subvol=@docs" "compress=zstd" "noatime" "space_cache=v2" ];
    };

    "/mnt/images" = {
      device = "/dev/disk/by-uuid/${dataUUID}";
      fsType = "btrfs";
      options = [ "subvol=@images" "nodatacow" "noatime" "space_cache=v2" ];
    };

    "/mnt/video" = {
      device = "/dev/disk/by-uuid/${dataUUID}";
      fsType = "btrfs";
      options = [ "subvol=@video" "nodatacow" "noatime" "space_cache=v2" ];
    };

    "/mnt/video-temp" = {
      device = "/dev/disk/by-uuid/${dataUUID}";
      fsType = "btrfs";
      options = [ "subvol=@video-temp" "nodatacow" "noatime" "space_cache=v2" ];
    };
  };

  # ========== ВИРТУАЛЬНЫЙ ДИСК Zram0 ==========
  zramSwap = {
    enable = true;                                                          # Включить сжатие оперативной памяти в ZRAM (используется как подкачка)
    memoryPercent = 25;                                                     # Размер zram-устройства в процентах от общего объёма RAM (1/4 = 25%)
    algorithm = "zstd";                                                     # Алгоритм сжатия (zstd – сжатие ~2.5:1 – 4:1)
    priority = 60;                                                          # Приоритет использования zram-устройства (чем выше, тем предпочтительнее)
  };

  # ========== SWAP УСТРОЙСТВА ==========
  swapDevices = [                                                           # Защита от OOM-killer при тяжёлых сборках (libnvshmem, torch и т.п.)
    {
      device = "/swap/swapfile";                                            # Путь к swap-файлу (должен лежать в корне ФС или на выделенном разделе)
      size = 24576;                                                         # Размер файла в МиБ
      priority = 10;                                                        # Приоритет swap: чем выше число, тем раньше ядро начёт использовать его
      options = [ "discard=once" ];                                         # Освобождать блоки на SSD при активации swap
      # ПРОВЕРКА: "sudo lsattr /swap/swapfile" Должно быть "---------------C------ /swap/swapfile"
    }
  ];

  # ========== КОНЕЦ РАЗДЕЛА ДИСКОВ ==========

  # ========== ЖЕЛЕЗО ==========
  hardware = {
    cpu.intel.updateMicrocode = true;                                       # Включить загрузку актуального микрокода для процессоров Intel
    enableRedistributableFirmware = false;                                  # Отключить глобальный сбор ВСЕХ прошивок
    firmware = with pkgs; [                                                 # Точечные указания прошивок
      linux-firmware                                                        # Wi-Fi AX210, Bluetooth, Ethernet Realtek, базовая инициализация GPU
      sof-firmware                                                          # Звук (Sound Open Firmware для чипов на материнской плате)
    ];
    block.scheduler = {                                                     # ========== ПЛАНИРОВЩИКИ ВВОДА-ВЫВОДА ==========
      "nvme[0-9]n[0-9]" = "none";                                           # Игровой NVMe — максимальная пропускная способность
      "sd[a-z]" = "mq-deadline";                                            # Системный SSD и HDD — низкая задержка
    };
    bluetooth = {
      enable = true;                                                        # Включить поддержку Bluetooth
      powerOnBoot = true;                                                   # Включить Bluetooth-адаптер при загрузке
      settings = {                                                          # Настройки BlueZ (записываются в /etc/bluetooth/main.conf)
        General = {
          ControllerMode = "bredr";                                         # Режим контроллера: "bredr" (только Classic Bluetooth) вместо стандартного "dual". Устраняет баг прошивки Intel AX210, из-за которого PipeWire/WirePlumber сыплет предупреждениями "Missing completion reports" и возможны пропуски звука. ВАЖНО: отключает Bluetooth Low Energy (BLE) — для BLE-устройств (фитнес-трекеры, датчики), переключить обратно на "dual"
        };
      };
    };
    graphics = {
      enable = true;                                                        # Включить поддержку аппаратного ускорения графики
      enable32Bit = true;                                                   # Поддержка 32‑битных приложений
    };
    nvidia = {
      open = true;                                                          # Использовать открытые модули
      modesetting.enable = true;                                            # Обязательно для Wayland
#       package = config.boot.kernelPackages.nvidiaPackages.latest;           # Стабильный nvidia драйвер
      package = config.boot.kernelPackages.nvidiaPackages.mkDriver { # у 620.73.04 регрессии в DRM/KMS-части драйвера по этому пока что 615.78.08
        version = "615.78.08";
        sha256_64bit = "sha256-Pj9t3cLudnoIGFMAr3vjyyhuznZpjS3eNSRZl4LQf/4=";
        sha256_aarch64 = "sha256-UHYBE1AYHoGgMfD9AS/jX+S+N8eCDWUft6qolK9Eejc=";
        openSha256 = "sha256-HBINiOjL0ZJLIAJeNIBYHBnwgUXtNwPPtnFpAI1YwF4=";
        settingsSha256 = "sha256-inDRpG02sdDgHmlqgu/DsgK8OFdOt1fZIYyXdhlGC/c=";
        persistencedSha256 = "sha256-RzeR6Ldct6MUxjnXRyThdh5Y3jjMehTVg85MtwuWNX4=";
      };
    };
    ksm.enable = false;                                                     # Kernel Same‑page Merging – отключено (нужно только для виртуализации)
    xone.enable = true;                                                     # Включить поддержку беспроводных геймпадов Xbox (через официальный драйвер xone)
  };

  # ========== ЯДРО И ЗАГРУЗКА ==========
  boot = {
  # kernelPackages = pkgs.linuxPackages;                                    # Базовое LTS ядро
  # kernelPackages = pkgs.linuxPackages_latest;                             # Базовое ядро последней стабильной версии
    kernelPackages = pkgs.linuxPackages_zen;                                # Установка кастомного ZEN ядра
  # kernelPackages = inputs.nix-cachyos-kernel.legacyPackages.${pkgs.stdenv.hostPlatform.system}."linuxPackages-cachyos-bore-lto-x86_64-v3";  # Установка кастомного CachyOS ядра для intel i5 13400f процессора

    loader = {
      efi.canTouchEfiVariables = true;                                      # Разрешить запись в EFI-переменные (нужно для добавления записей загрузки)
      systemd-boot = {                                                      # Использовать systemd-boot вместо GRUB, нативно интегрирован с systemd и NixOS, не требует отдельного /boot-раздела с grub-модулями
        enable = true;                                                      # Использовать простой UEFI загрузчик systemd-boot
        consoleMode = "auto";                                               # Автоматически подбирать разрешение консоли в меню загрузчика и на ранней консоли
        configurationLimit = 5;                                             # Держать в загрузчике только 5 последних записей (старые initrd/ядра удаляются из /boot; откат в /nix/store через nixos-rebuild --rollback не затрагивается)
      };
    };
    #system.nixos-init.enable = true;                                       # Альтернативная система инициализации (пока не используется)

    kernelModules = [                                                       # Модули на основном этапе
#     "ntsync"                                                              # Модуль для улучшения синхронизации в Wine/Proton (игры) # Встроен в ядро с версии 6.14, явная загрузка не требуется
      "nvidia_uvm"                                                          # Unified Virtual Memory для NVIDIA (CUDA, OpenCL, AI) НЕ УБИРАТЬ. Автоподгрузка иногда может лагать
      "intel_rapl_msr"                                                      # Модуль для чтения энергопотребления процессора (RAPL). Нужен для btop, powertop и других утилит
      "kvm-intel"                                                           # Модуль аппаратной виртуализации KVM для процессоров Intel
      "snd-seq"                                                             # ALSA Sequencer — ядро MIDI-подсистемы Linux (нужен для MIDI в REAPER)
      "snd-rawmidi"                                                         # Raw MIDI — низкоуровневый драйвер для доступа к MIDI-устройствам (Axiom Pro 25, NUX NPK-20)
    ];

    extraModprobeConfig = ''
      # Отключить авто-отключение питания Bluetooth-адаптера (чтобы не терял связь)
      options btusb enable_autosuspend=0
      # ---------- USB-аудио: тюнинг под MOTU M4 ----------
      # implicit_fb=1 — неявная обратная связь по синхронизации (implicit feedback)
      # Параметр ГЛОБАЛЬНЫЙ для snd-usb-audio: применяется ко всем USB-интерфейсам, включая второй, если он подключён
      # nrpacks=1 УБРАН: параметр выпилен из драйвера snd-usb-audio много лет назад
      options snd_usb_audio implicit_fb=1
    '';

    kernelParams = [                                                        # Параметры, передаваемые ядру при загрузке (через командную строку)
      "irqaffinity=0-3"                                                     # Перенаправить все аппаратные прерывания на CPU0 и CPU1 (P-ядра)
      "initcall_blacklist=simpledrm_platform_driver_init"                   # Запретить загрузку simpledrm (убирает конфликт с simpledrm для работы TTY)
      "fbcon=font:TER16x32"                                                 # Установить шрифт консоли: TER16x32 (высокое разрешение, 16x32 пикселя)
      "quiet"                                                               # Убрать сообщения консоли на стадии загрузки
      "splash"                                                              # Показать заставку
      "transparent_hugepage=madvise"                                        # Использовать прозрачные огромные страницы только по запросу madvise
      "rcupdate.rcu_cpu_stall_timeout=60"                                   # Таймаут ожидания RCU (60 сек) – диагностика зависаний
      "usbcore.autosuspend=-1"                                              # Отключить автоматическую приостановку USB-устройств
      "clocksource=tsc"                                                     # Использовать TSC (Time Stamp Counter) как источник времени
      "tsc=reliable"                                                        # Считать TSC надёжным (не сбрасывается при состояниях сна)
      "nowatchdog"                                                          # Отключить сторожевые таймеры (watchdog)
      "rd.systemd.show_status=auto"                                         # Управляет выводом статуса systemd в initrd: показывает только ошибки и важные события. Значение auto — systemd сам решает, когда показывать статус
      "rd.udev.log_priority=3"                                              # Устанавливает уровень логирования для udev в initrd (3 = ошибки). Уменьшает шум от udev
    ];

    kernel.sysctl = {                                                       # Тонкая настройка ядра (sysctl)
      "kernel.sched_autogroup_enabled" = 0;                                 # Отключить автогруппировку процессов (автоматическое объединение задач в группы)
      "vm.swappiness" = 100;                                                # При zram (priority 100) высокое значение (100) позволяет ядру активно вытеснять холодные анонимные страницы в сжатый zram
      "vm.vfs_cache_pressure" = 50;                                         # Давление на кэш VFS (50 – уменьшает вытеснение inode/dentry из памяти, повышает производительность)
      "vm.dirty_bytes" = 536870912;                                         # Максимальное количество грязных данных (кэш записи) в байтах (512 MiB)
      "vm.dirty_background_bytes" = 134217728;                              # Порог для фоновой записи грязных данных (128 MiB) – когда начинается сброс на диск
      "vm.stat_interval" = 10;                                              # Интервал статистики VM (10 секунд)
      "vm.dirty_writeback_centisecs" = 500;                                 # Интервал сброса грязных данных (500 сотых секунды = 5 секунд)
      "vm.dirty_expire_centisecs" = 3000;                                   # Время жизни грязных данных (3000 сотых секунды = 30 секунд) – по истечении принудительный сброс
      "vm.max_map_count" = 1048576;                                         # Максимальное количество отображений памяти (memory maps) для процесса (полезно для игр и больших приложений)
      "net.core.default_qdisc" = "fq";                                      # Установить глобальный планировщик очередей для сетевых интерфейсов: fq (Fair Queue)
      "net.ipv4.tcp_congestion_control" = "bbr";                            # Использовать алгоритм управления перегрузкой TCP BBR (Bottleneck Bandwidth and RTT). Даёт значительный прирост скорости передачи данных
    };

    # ========== НАСТРОЙКИ INITRD (начальный загрузочный образ) ==========
    initrd = {                                                              # Временная корневая ФС, которая загружается ядром до монтирования реальной корневой ФС
      systemd = {
        services.plymouth-start = {                                         # Настройки Plymouth (анимированная заставка при загрузке)
          after = [ "systemd-modules-load.service" ];                       # Plymouth стартует ПОСЛЕ загрузки модулей из initrd (nvidia, nvidia_modeset, nvidia_drm)
          requires = [ "systemd-modules-load.service" ];                    # Жёсткая зависимость: если modules-load не отработает, Plymouth не запустится
        };
      };

      supportedFilesystems = [ "exfat" ];                                   # Поддержка exFAT для внешних USB-дисков
      kernelModules = [                                                     # Модули, загружаемые на раннем этапе (initrd)
        "nvidia"                                                            # Основной драйвер NVIDIA
        "nvidia_modeset"                                                    # Kernel Mode Setting. Задать разрешение, частоту обновления и формат вывода на уровне ядра, а не через пользовательские утилиты (необходимо для Wayland)
        "nvidia_drm"                                                        # Интеграция NVIDIA с DRM (Direct Rendering Manager)
      ];
      availableKernelModules = [                                            # Модули, которые могут быть загружены динамически при обнаружении оборудования
        "vmd"                                                               # Intel Volume Management Device (для NVMe и RAID)
        "xhci_pci"                                                          # USB 3.0/3.1 контроллеры
        "ahci"                                                              # SATA контроллеры (AHCI)
        "nvme"                                                              # NVMe SSD
        "usbhid"                                                            # USB HID-устройства (клавиатуры, мыши)
        "usb_storage"                                                       # USB Mass Storage (флешки, внешние диски)
        "sd_mod"                                                            # SCSI диск (SD-карты, некоторые HDD/SSD)
      ];
    };

    consoleLogLevel = 3;                                                    # Установить минимальный уровень важности сообщений ядра, выводимых на консоль. Будут показаны только ошибки и критические сообщения
    plymouth.enable = true;                                                 # Включить Plymouth — графическую заставку при загрузке (логотип вместо текстового вывода ядра). Требует kernelParams "quiet" и "splash"
    tmp.cleanOnBoot = true;                                                 # Автоматически очищать каталог /tmp при каждой загрузке системы. Повышает безопасность (удаляет временные файлы, созданные другими пользователями)
  };

  # ========== Services (общий блок) ==========
  services = {
    xserver.videoDrivers = [ "nvidia" ];                                    # Использовать проприетарный драйвер NVIDIA (NVIDIA RTX 3070)
    fwupd.enable = true;                                                    # Включить демон fwupd для автоматического обновления прошивок устройств (UEFI, USB, диски и др.)
    upower.enable = true;                                                   # Включить UPower (нужно для WirePlumber, чтобы показывать заряд Bluetooth-наушников)
    usbmuxd = {                                                             # usbmuxd (USB Multiplexing Daemon) — демон, который обеспечивает связь с iPhone/iPad по USB
      enable = true;                                                        # Включить
      package = pkgs.usbmuxd2;                                              # Использовать альтернативную реализацию usbmuxd2 (лучше совместима с новыми версиями iOS, чем стандартный usbmuxd)
    };
    udev.extraRules = ''
      # --- Read-Ahead ---
      # Использовать RUN+= для записи в актуальный путь /sys/class/bdi/, так как ATTR{bdi/...} может не срабатывать при "change"
      # Игровой NVMe: 512 KB — быстрая загрузка уровней и текстур
      ACTION=="add|change", KERNEL=="nvme[0-9]n[0-9]", RUN+="/bin/sh -c 'echo 512 > /sys/class/bdi/%M:%m/read_ahead_kb'"
      # HDD (музыка, архивы): 1024 KB — большие последовательные чтения
      ACTION=="add|change", ATTR{queue/rotational}=="1", RUN+="/bin/sh -c 'echo 1024 > /sys/class/bdi/%M:%m/read_ahead_kb'"

      # --- Устройства реального времени для аудио ---
      KERNEL=="rtc0", GROUP="audio"
      KERNEL=="hpet", GROUP="audio"
      # Разрешить группе audio управлять C-states CPU (для отключения глубокого сна в DAW)
      DEVPATH=="/devices/virtual/misc/cpu_dma_latency", OWNER="root", GROUP="audio", MODE="0660"

      # ДОБАВИТЬ: Доступ к iPhone/iPad для группы idevice
      SUBSYSTEM=="usb", ATTR{idVendor}=="05ac", MODE="0660", GROUP="idevice"

      # Hotone Ampero II Stomp — USB-проброс в QEMU/KVM для прошивки через Windows-утилиту в виртуалке
      SUBSYSTEM=="usb", ATTRS{idVendor}=="84ef", MODE="0660", GROUP="libvirtd"

      # Доступ к RAPL для группы powercap (btop, powertop)
      SUBSYSTEM=="powercap", ACTION=="add|change", RUN+="/bin/sh -c 'test -e /sys%p/energy_uj && chgrp powercap /sys%p/energy_uj && chmod 0640 /sys%p/energy_uj'"
    '';
  };

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";                      # Архитектура системы (x86_64). mkDefault позволяет переопределить извне, если потребуется
}
