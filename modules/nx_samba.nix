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
      openFirewall    = false;                                    # Порты 139/445 открываются точечно в nx_nftables.nix (wlp2s0, virbr0)
      nmbd.enable     = false;                                    # Отключить демон NetBIOS (nmbd)
      winbindd.enable = false;                                    # Отключить интеграцию в AD Windows
      settings = {
        global = {
          "disable netbios" = "yes";                              # Отключить старый NetBIOS (Windows до Win10)
          "workgroup"       = "pautinko";                         # Рабочая группа (должна совпадать с клиентами)
          "server string"   = myLib.hostName;                     # Описание сервера в сети
          "netbios name"    = myLib.hostName;                     # Имя сервера в NetBIOS
          "security"        = "user";                             # Аутентификация через системных пользователей
          # ⚠️ Samba 445 НИКОГДА не выставлять в интернет. Домашняя сеть — единственное допустимое место
          "hosts allow"     = "127.0.0.1 localhost ${config.my.lan.sambaAllow} 192.168.122."; # Разрешить домашнюю LAN и сеть VM (virbr0)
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
      openFirewall = false;                                       # Порты 3702/5357 открываются точечно в nx_nftables.nix (wlp2s0, virbr0)
      extraOptions = [                                            # Ограничить WSDD интерфейсами LAN/VM; --shortlog сохраняем
        "--shortlog"
        "--interface" "wlp2s0"
        "--interface" "virbr0"
      ];
    };

    # ========== Avahi — обнаружение в macOS / Linux (Bonjour) ==========
    avahi = {
      enable = true;                                              # Включить сервис Avahi (Zeroconf)
      openFirewall = false;                                       # Порт 5353 открывается точечно в nx_nftables.nix
      nssmdns4 = true;                                            # Поддержка .local доменов в NSS
      settings = {
        server.allow-interfaces = [ "wlp2s0" "virbr0" ];          # Только LAN и VM
        publish = {
          disable-publishing = false;                             # Публиковать службы
          disable-user-service-publishing = false;                # Публиковать пользовательские .service файлы
          publish-addresses = true;                               # Публиковать IP-адреса
        };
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
