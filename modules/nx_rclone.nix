# Модуль для автоматического монтирования облачных дисков (Google Drive, OneDrive) через rclone
{ config, pkgs, myLib, ... }:

let
  inherit (myLib) home;
in

{
  # ========== Настройки FUSE для rclone ==========
  programs.fuse = {
    enable = true;                                                                  # Включить поддержку FUSE в системе
    userAllowOther = true;                                                          # Разрешить опцию allow_other для обычных пользователей
    mountMax = 1000;                                                                # Максимальное количество FUSE-монтирований на пользователя
  };

  # ========== Правила tmpfiles для папок монтирования ==========
  systemd.tmpfiles.rules = [
    (myLib.mkDir "/mnt/www-GoogleDrive")
    (myLib.mkDir "/mnt/www-OneDrive")
    (myLib.mkDir "/mnt/www-YandexDisk")
    (myLib.mkDir "${home}/.config/rclone")
    (myLib.mkLink "${home}/.config/rclone/exclude.txt" (pkgs.writeText "rclone-exclude.txt" ''
      *.gdoc
      *.gsheet
      *.gslides
    ''))
    # --- KIO настройки для ускорения корзины ---
    (myLib.mkLink "${home}/.config/kiorc" (pkgs.writeText "kiorc" ''
      [Trash]
      CheckMounts=false
    ''))
    # --- Исключение сетевых папок из индексации Baloo ---
    (myLib.mkLink "${home}/.config/baloofilerc" (pkgs.writeText "baloofilerc" ''
      [General]
      exclude filters=/mnt/www-GoogleDrive/,/mnt/www-OneDrive/,/mnt/www-YandexDisk/
    ''))
    # --- VFS-кэш rclone на HDD (не на системном SSD) ---
    (myLib.mkDir "/mnt/archiv/SYS")
    (myLib.mkDir "/mnt/archiv/SYS/rclone-cache")
  ];

  systemd.services = {
    # ========== Сервис подготовки конфигурации rclone ==========
    # Вынесен в отдельный oneshot-сервис, чтобы три сервиса монтирования
    # не соревновались за один и тот же файл rclone.conf при старте.
    rclone-config-setup = {
      description = "Setup rclone configuration from agenix";
      wantedBy = [ "multi-user.target" ];                                           # Запускать при загрузке системы
      before = [ "rclone-gdrive.service" "rclone-onedrive.service" "rclone-yandex.service" ]; # Гарантируем запуск до монтирований
      serviceConfig = {
        Type = "oneshot";                                                           # Одноразовый сервис (выполнился и завершился)
        User = myLib.userName;                                                      # Запускаем от имени пользователя (чтобы права на файл были правильные)
        Group = myLib.userName;                                                     # Группа пользователя
        ExecStart = [
          "${pkgs.coreutils}/bin/rm -f ${home}/.config/rclone/rclone.conf"          # Удаляем старый конфиг
          "${pkgs.coreutils}/bin/install -m 600 ${config.age.secrets."rclone-conf".path} ${home}/.config/rclone/rclone.conf" # Раскладываем новый
        ];
      };
    };

    # ========== Сервис монтирования Google Drive ==========
    rclone-gdrive = {
      description = "RClone Mount for Google Drive";                                # Описание сервиса
      after = [ "network-online.target" "rclone-config-setup.service" ];            # Ждём сеть и готовый конфиг
      wants = [ "network-online.target" ];                                          # Желательно дождаться готовности сети
      requires = [ "rclone-config-setup.service" ];                                 # Жёсткая зависимость: если конфиг не создастся, монтирование не запустится
      wantedBy = [ "multi-user.target" ];                                           # Автоматически запускать при загрузке системы
      serviceConfig = {
        User = myLib.userName;                                                      # Запустить от имени пользователя
        Group = myLib.userName;                                                     # Группа пользователя
        Type = "simple";                                                            # Простой процесс (не разветвляется)
        # ---------- Отключение ограничений systemd для работы с FUSE ----------
        PrivateDevices = false;                                                     # Разрешить доступ к устройствам (/dev/fuse)
        ProtectSystem = "off";                                                      # Отключить защиту системных каталогов (необходимо для монтирования)
        ProtectHome = false;                                                        # Разрешить доступ к домашней папке (нужен конфиг rclone)
        NoNewPrivileges = false;                                                    # Разрешить процессу получать новые привилегии (CAP_SYS_ADMIN)
        PrivateMounts = false;                                                      # Не изолировать точки монтирования (нужно для FUSE)
        MountFlags = "shared";                                                      # Сделать монтирования разделяемыми (необходимо для FUSE)
        SupplementaryGroups = [ "fuse" ];                                           # Добавить группу fuse для доступа к /dev/fuse
        DeviceAllow = [ "/dev/fuse" ];                                              # Явно разрешить доступ к устройству FUSE
        AmbientCapabilities = [ "CAP_SYS_ADMIN" ];                                  # Дать процессу возможность монтировать (нужно для FUSE)
        # ---------- Команда запуска rclone ----------
        ExecStart = ''${pkgs.rclone}/bin/rclone mount gdrive: /mnt/www-GoogleDrive \
          --config=${home}/.config/rclone/rclone.conf \
          --cache-dir /mnt/archiv/SYS/rclone-cache \
          --vfs-cache-mode full \
          --allow-other \
          --allow-non-empty \
          --transfers=2 \
          --checkers=4 \
          --dir-cache-time 24h \
          --attr-timeout 24h \
          --vfs-cache-max-age 24h \
          --vfs-cache-max-size 10G \
          --buffer-size 32M \
          --async-read=true \
          --drive-use-trash=false'';
        ExecStop = "/run/current-system/sw/bin/fusermount3 -u /mnt/www-GoogleDrive"; # Команда размонтирования
        Restart = "on-failure";                                                     # Перезапускать при сбое
        RestartSec = 5;                                                             # Задержка перед перезапуском (5 секунд)
      };
    };

    # ========== Сервис монтирования OneDrive ==========
    rclone-onedrive = {
      description = "RClone Mount for OneDrive";                                    # Описание сервиса
      after = [ "network-online.target" "rclone-config-setup.service" ];            # Ждём сеть и готовый конфиг
      wants = [ "network-online.target" ];                                          # Желательно дождаться сети
      requires = [ "rclone-config-setup.service" ];                                 # Жёсткая зависимость
      wantedBy = [ "multi-user.target" ];                                           # Автозапуск при загрузке
      serviceConfig = {
        User = myLib.userName;                                                      # Запускать от пользователя
        Group = myLib.userName;                                                     # Группа пользователя
        Type = "simple";                                                            # Простой процесс
        # ---------- Отключение ограничений systemd для работы с FUSE ----------
        PrivateDevices = false;                                                     # Разрешить доступ к устройствам (/dev/fuse)
        ProtectSystem = "off";                                                      # Отключить защиту системных каталогов (необходимо для монтирования)
        ProtectHome = false;                                                        # Разрешить доступ к домашней папке (нужен конфиг rclone)
        NoNewPrivileges = false;                                                    # Разрешить процессу получать новые привилегии (CAP_SYS_ADMIN)
        PrivateMounts = false;                                                      # Не изолировать точки монтирования (нужно для FUSE)
        MountFlags = "shared";                                                      # Сделать монтирования разделяемыми (необходимо для FUSE)
        SupplementaryGroups = [ "fuse" ];                                           # Добавить группу fuse для доступа к /dev/fuse
        DeviceAllow = [ "/dev/fuse" ];                                              # Явно разрешить доступ к устройству FUSE
        AmbientCapabilities = [ "CAP_SYS_ADMIN" ];                                  # Дать процессу возможность монтировать (нужно для FUSE)
        # ---------- Команда запуска rclone ----------
        ExecStart = ''${pkgs.rclone}/bin/rclone mount onedrive: /mnt/www-OneDrive \
          --config=${home}/.config/rclone/rclone.conf \
          --cache-dir /mnt/archiv/SYS/rclone-cache \
          --vfs-cache-mode full \
          --allow-other \
          --allow-non-empty \
          --transfers=2 \
          --checkers=4 \
          --dir-cache-time 24h \
          --attr-timeout 24h \
          --vfs-cache-max-age 24h \
          --vfs-cache-max-size 10G \
          --buffer-size 32M \
          --async-read=true'';
        ExecStop = "/run/current-system/sw/bin/fusermount3 -u /mnt/www-OneDrive";  # Команда размонтирования
        Restart = "on-failure";                                                    # Перезапускать при сбое
        RestartSec = 5;                                                            # Задержка перед перезапуском (5 секунд)
      };
    };

    # =========================================================================
    # ВАЖНО: Особенности настройки Яндекс.Диска (Yandex Disk)
    # =========================================================================
    # Стандартное приложение rclone больше не имеет прав на запись в Яндекс.Диск
    # Если вылазит ошибка "410 Gone" или "insufficient permissions":
    #
    # 1. Перейти на Яндекс Полигон (отладочная площадка API):
    #    https://yandex.ru/dev/disk/poligon
    #
    # 2. Войти в свой аккаунт и нажать "Получить OAuth-токен"
    #
    # 3. Открыть ~/.config/rclone/rclone.conf и в секции [yandex]
    #    вставить токен в следующем формате (ВНИМАНИЕ на refresh_token и expiry):
    #
    #    [yandex]
    #    type = yandex
    #    token = {"access_token":"ТОКЕН_ИЗ_ПОЛИГОНА","token_type":"OAuth","refresh_token":"unused","expiry":"2099-01-01T00:00:00Z"}
    #
    # 4. Перезапустить сервис: sudo systemctl restart rclone-yandex
    #
    # 5. Обновить секрет agenix (PQ-ключ, ragenix не умеет):
    #    cd ~/nixos-config/secrets
    #    age -d -i ~/.config/agenix/keys-pq.txt rclone-conf.age > /tmp/rc
    #    $EDITOR /tmp/rc
    #    age -e -r "$PQ_KEY" -o rclone-conf.age < /tmp/rc && shred -u /tmp/rc
    #
    # Токен Полигона действует около года. После истечения срока процедуру нужно повторить
    # =========================================================================
    rclone-yandex = {
      description = "RClone Mount for Yandex Disk";                                 # Описание сервиса
      after = [ "network-online.target" "rclone-config-setup.service" ];            # Ждём сеть и готовый конфиг
      wants = [ "network-online.target" ];                                          # Желательно дождаться сети
      requires = [ "rclone-config-setup.service" ];                                 # Жёсткая зависимость
      wantedBy = [ "multi-user.target" ];                                           # Автозапуск при загрузке
      serviceConfig = {
        User = myLib.userName;                                                      # Запускать от пользователя
        Group = myLib.userName;                                                     # Группа пользователя
        Type = "simple";                                                            # Простой процесс
        # ---------- Отключение ограничений systemd для работы с FUSE ----------
        PrivateDevices = false;                                                     # Разрешить доступ к устройствам (/dev/fuse)
        ProtectSystem = "off";                                                      # Отключить защиту системных каталогов (необходимо для монтирования)
        ProtectHome = false;                                                        # Разрешить доступ к домашней папке (нужен конфиг rclone)
        NoNewPrivileges = false;                                                    # Разрешить процессу получать новые привилегии (CAP_SYS_ADMIN)
        PrivateMounts = false;                                                      # Не изолировать точки монтирования (нужно для FUSE)
        MountFlags = "shared";                                                      # Сделать монтирования разделяемыми (необходимо для FUSE)
        SupplementaryGroups = [ "fuse" ];                                           # Добавить группу fuse для доступа к /dev/fuse
        DeviceAllow = [ "/dev/fuse" ];                                              # Явно разрешить доступ к устройству FUSE
        AmbientCapabilities = [ "CAP_SYS_ADMIN" ];                                  # Дать процессу возможность монтировать (нужно для FUSE)
        # ---------- Команда запуска rclone ----------
        ExecStart = ''${pkgs.rclone}/bin/rclone mount yandex: /mnt/www-YandexDisk \
          --config=${home}/.config/rclone/rclone.conf \
          --cache-dir /mnt/archiv/SYS/rclone-cache \
          --vfs-cache-mode full \
          --allow-other \
          --allow-non-empty \
          --transfers=2 \
          --checkers=4 \
          --dir-cache-time 24h \
          --attr-timeout 24h \
          --vfs-cache-max-age 24h \
          --vfs-cache-max-size 10G \
          --buffer-size 32M \
          --async-read=true'';
        ExecStop = "/run/current-system/sw/bin/fusermount3 -u /mnt/www-YandexDisk";# Команда размонтирования
        Restart = "on-failure";                                                    # Перезапускать при сбое
        RestartSec = 5;                                                            # Задержка перед перезапуском (5 секунд)
      };
    };
  };
}

#                    --config=${myLib.home}/.config/rclone/rclone.conf \           # Путь к конфигурационному файлу rclone
#                    --vfs-cache-mode full \                                       # Полное кэширование файлов (улучшает производительность)
#                    --allow-other \                                               # Разрешить доступ к монтированию другим пользователям
#                    --allow-non-empty \                                           # Разрешить монтирование в непустую папку
#                    --transfers=1 \                                               # Один параллельный поток передачи (для стабильности)
#                    --checkers=1'';                                               # Один поток проверки (для стабильности)


# lucerno@Lucerno-PC:~$ rclone config reconnect gdrive:
# Already have a token - refresh?
# y) Yes (default)
# n) No
# y/n> y
#
# Use web browser to automatically authenticate rclone with remote?
#  * Say Y if the machine running rclone has a web browser you can use
#  * Say N if running rclone on a (remote) machine without web browser access
# If not sure try Y. If Y failed, try N.
#
# y) Yes (default)
# n) No
# y/n> y
#
# 2026/05/26 06:06:00 NOTICE: Make sure your Redirect URL is set to "http://127.0.0.1:53682/" in your custom config.
# 2026/05/26 06:06:00 NOTICE: If your browser doesn't open automatically go to the following link: http://127.0.0.1:53682/auth?state=7kynjk3W5FZgDSaLUVm7AA
# 2026/05/26 06:06:00 NOTICE: Log in and authorize rclone for access
# 2026/05/26 06:06:00 NOTICE: Waiting for code...
# 2026/05/26 06:06:17 NOTICE: Got code
# Configure this as a Shared Drive (Team Drive)?
#
# y) Yes
# n) No (default)
# y/n> n
#
# lucerno@Lucerno-PC:~$
