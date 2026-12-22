# modules/nx_samba.nix
#
# Samba-сервер с автобнаружением в локальной сети (macOS / Windows).
# Префикс локальной подсети берётся из config.my.lan.sambaAllow
# (nx_network.nix), чтобы не дублировать "192.168.0." в двух местах.
{ lib, config, myLib, ... }:

{
  # ========== Общая папка (systemd-tmpfiles) ==========
  systemd.tmpfiles.rules = lib.mkAfter [
    "d /mnt/archiv/FTP/ 0775 ${myLib.userName} ${myLib.userName} - -"
  ];



  services = {
    # ========== Samba (SMB) ==========
    samba = {
      enable          = true;                                     # Включить сервер Samba
      openFirewall    = true;                                     # Открыть порты 139, 445 в файерволе
      nmbd.enable     = false;                                    # Отключить демон NetBIOS (nmbd)
      winbindd.enable = false;                                    # Отключить интеграцию в AD Windows
      settings = {
        global = {
          "disable netbios" = "yes";                              # Отключить старый NetBIOS (Windows до Win10)
          "workgroup"       = "pautinko";                         # Рабочая группа (должна совпадать с клиентами)
          "server string"   = myLib.hostName;                     # Описание сервера в сети
          "netbios name"    = myLib.hostName;                     # Имя сервера в NetBIOS
          "security"        = "user";                             # Аутентификация через системных пользователей
          # ⚠️ Samba 139/445 НИКОГДА не выставлять в интернет.
          # Домашняя сеть — единственное допустимое место.
          "hosts allow"     = "127.0.0.1 localhost ${config.my.lan.sambaAllow}"; # Разрешить только локальную сеть
          "guest account"   = "nobody";                           # Системный аккаунт для гостей
          "map to guest"    = "bad user";                         # Неопознанные пользователи → гости
        };
        "shared" = {                                              # Имя шары (общей папки)
          "path"           = "/mnt/archiv/FTP/";                  # Путь к папке на диске
          "browseable"     = "yes";                               # Видна в списке сетевых ресурсов
          "read only"      = "no";                                # Разрешить запись
          "guest ok"       = "yes";                               # Доступ гостям без пароля
          "create mask"    = "0644";                              # Права на создаваемые файлы
          "directory mask" = "0755";                              # Права на создаваемые папки
          "force user"     = myLib.userName;                      # Все операции от имени пользователя
          "force group"    = myLib.userName;                      # Группа для создаваемых файлов
        };
      };
    };

    # ========== WSDD — обнаружение в сети Windows ==========
    samba-wsdd = {
      enable       = true;                                        # Включить службу WSDD
      openFirewall = true;                                        # Открыть порт 3702 (UDP)
    };

    # ========== Avahi — обнаружение в macOS / Linux (Bonjour) ==========
    avahi = {
      enable   = true;                                            # Включить сервис Avahi (Zeroconf)
      nssmdns4 = true;                                            # Поддержка .local доменов в NSS
      settings.publish = {
        disable-publishing = false;                               # Публиковать службы
        disable-user-service-publishing = false;                  # Публиковать пользовательские .service файлы
        publish-addresses = true;                                 # побочный эффект userServices = true (анонс IP-адресов)
      };
    };

    resolved = {
      enable = true;                                              # Включить systemd-resolved (DNS-резолвер)
      settings.Resolve = {
        MulticastDNS = "no";                                      # Отключить mDNS в resolved (его отдаём Avahi)
        LLMNR = "no";                                             # Отключить LLMNR
      };
    };
  };
}
