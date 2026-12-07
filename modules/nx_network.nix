# modules/nx_network.nix
#
# ═══════════════════════════════════════════════════════════════════════════════
# ЕДИНСТВЕННЫЙ ИСТОЧНИК ПРАВДЫ ДЛЯ НАСТРОЕК СЕТИ
# ═══════════════════════════════════════════════════════════════════════════════
#
# Что объявляется здесь:
#   1. networking.hostName       — имя ПК, берётся из mylib.hostName (mylib.nix)
#   2. networking.networkmanager.enable — включение NetworkManager
#   3. Опции config.my.lan.* (подсеть, шлюз, MAC и т.д.) Потребители: nx_samba.nix, nx_fail2ban.nix, этот же файл (Wi-Fi)
#   4. Опция config.my.libvirtSubnet.subnet (подсеть virbr0) Потребители: nx_fail2ban.nix, nx_qemu.nix
#   5. Декларативный Wi-Fi-профиль через NetworkManager.ensureProfiles
#
# ⚠️  ПРИ СМЕНЕ ИМЕНИ ПК — ПРАВИТЬ mylib.nix → hostName
#     Здесь только ссылка на mylib.hostName, литерала нет
#
# ⚠️  ПРИ СМЕНЕ РОУТЕРА / ПОДСЕТИ — ПРАВИТЬ ТОЛЬКО my.lan.base
#     Все производные значения (subnet, gateway, hostIp, sambaAllow) вычисляются из base автоматически
#
# ⚠️  ПРИ СМЕНЕ SSID ИЛИ ПАРОЛЯ WI-FI:
#     cd ~/nixos-config/secrets
#     age -d -i ~/.config/agenix/keys-pq.txt wifi-password.age > /tmp/wifi-secret.txt
#     $EDITOR /tmp/wifi-secret.txt
#     # файл ОБЯЗАТЕЛЬНО в формате KEY=VALUE, обе переменные нужны:
#     #     WIFI_SSID=Имя_сети
#     #     WIFI_PASSWORD=новый_пароль
#     age -e -r "$PQ_KEY" -o wifi-password.age < /tmp/wifi-secret.txt
#     shred -u /tmp/wifi-secret.txt
#     local-up
#
# 📌 agenix-секрет "wifi-password" обязан быть в формате "KEY=VALUE", потому что он используется как EnvironmentFile для envsubst. Нужны ОБЕ переменные:
#      - WIFI_SSID     → подставляется в connection.id и wifi.ssid
#      - WIFI_PASSWORD → подставляется в wifi-security.psk
#    Если какой-то переменной нет — envsubst оставит литерал $WIFI_..., и Wi-Fi не подключится
{ config, lib, myLib, ... }:
let
  # ─────────────────────────────────────────────────────────────
  # 🌐 ЛОКАЛЬНАЯ СЕТЬ — МЕНЯТЬ ТОЛЬКО ЗДЕСЬ
  # Первые три октета подсети /24. Узнать: ip -br -4 addr
  # ─────────────────────────────────────────────────────────────
  baseDefault = "192.168.0";

  # Псевдоним для config.my.lan — используется в дефолтах опций
  # Благодаря ленивой вычисляемости, если пользователь переопределит my.lan.base, все производные пересчитаются автоматически
  cfg = config.my.lan;
in
{
  # ========== Опции: my (собственный namespace) ==========
  # lan.* и libvirtSubnet.* объявлены под деревом my
  # networking.* — пространство имён принадлежит NixOS и при появлении upstream-опции с тем же именем получился бы конфликт
  # Один блок options.my = { lan, libvirtSubnet } эквивалентен двум раздельным options.my.lan / options.my.libvirtSubnet — модульная система сливает одинаково
  options.my = with lib; {
    # ─────────────────────────────────────────────────────────────
    # Локальная сеть /24
    # ─────────────────────────────────────────────────────────────
    lan = {
      base = mkOption {
        type = types.str;
        default = baseDefault;
        description = ''
          Первые три октета подсети (например, "192.168.0")
          ЕДИНСТВЕННОЕ значение, которое нужно менять при смене роутера
        '';
      };
      subnet = mkOption {
        type = types.str;
        default = "${cfg.base}.0/24";
        description = "Подсеть в CIDR-нотации. Потребитель: fail2ban ignoreIP";
      };
      sambaAllow = mkOption {
        type = types.str;
        default = "${cfg.base}.";
        description = ''
          Префикс для Samba hosts allow (с точкой на конце)
          Форма Samba требует точку: "192.168.0."
        '';
      };
      gateway = mkOption {
        type = types.str;
        default = "${cfg.base}.1";
        description = "IP роутера (шлюз по умолчанию). Обычно .1";
      };
      hostIp = mkOption {
        type = types.str;
        default = "${cfg.base}.101";
        description = "IP этого ПК. Зарезервирован на роутере по MAC (DHCP Reservation)";
      };
      iface = mkOption {
        type = types.str;
        default = "wlp2s0";
        description = "Имя сетевого интерфейса. Wi-Fi = wlp2s0, Ethernet = enp4s0. Узнать: ip -br link";
      };
      mac = mkOption {
        type = types.str;
        default = "30:05:05:49:21:09";
        description = "MAC-адрес интерфейса. Используется для резервации IP на роутере";
      };
      profileName = mkOption {
        type = types.str;
        default = "home-wifi";
        description = "Имя файла профиля NetworkManager (.nmconnection)";
      };
    };

    # ─────────────────────────────────────────────────────────────
    # Подсеть libvirt (virbr0)
    # ─────────────────────────────────────────────────────────────
    libvirtSubnet = {
      subnet = mkOption {
        type = types.str;
        default = "192.168.122.0/24";
        description = ''
          Подсеть виртуальных машин libvirt (virbr0)
          Потребители: nx_qemu.nix (XML-конфиг сети), nx_fail2ban.nix (ignoreIP)
          ⚠️  nx_qemu.nix поддерживает только /24 (стандарт libvirt)
          Если меняете на /16 и т.п. — правьте netmask и range в nx_qemu.nix вручную
        '';
      };
    };
  };

  # ========== Значения ==========
  # Единый явный config: networking + systemd-override
  config = {
    networking = {
      # ─────────────────────────────────────────────────────────────
      # 1. Имя хоста и NetworkManager
      # ─────────────────────────────────────────────────────────────
      hostName = myLib.hostName;   # Источник: mylib.nix → hostName
      networkmanager.enable = true;

      # ─────────────────────────────────────────────────────────────
      # 2. Декларативный Wi-Fi-профиль через environmentFiles
      #
      #    Механика:
      #      a) NixOS генерирует шаблон профиля с плейсхолдерами connection.id=$WIFI_SSID, wifi.ssid=$WIFI_SSID, wifi-security.psk=$WIFI_PASSWORD
      #      b) ensure-profiles.service прогоняет шаблон через envsubst, подставляя значения из EnvironmentFile
      #      c) EnvironmentFile — это agenix-секрет "wifi-password" (поэтому он обязан быть в формате KEY=VALUE с обеими переменными:
      #          WIFI_SSID=... и WIFI_PASSWORD=...)
      #      d) Готовый профиль пишется в /run/NetworkManager/system-connections/ под именем <profileName>.nmconnection
      #
      #    /run — tmpfs, при загрузке создаётся заново из Nix + agenix
      #    /etc/NetworkManager/system-connections/ (persistent) имеет ПРИОРИТЕТ над /run. Поэтому старый GUI-профиль с тем же SSID нужно один раз удалить при миграции:
      #      sudo nmcli connection delete "<UUID старого профиля>"
      # ─────────────────────────────────────────────────────────────
      networkmanager.ensureProfiles = {
        # Секрет как EnvironmentFile: envsubst возьмёт из него WIFI_SSID и WIFI_PASSWORD
        environmentFiles = [ config.age.secrets."wifi-password".path ];

        # profileName ("home-wifi") — ТОЛЬКО имя файла .nmconnection. Больше нигде это значение не используется
        profiles."${cfg.profileName}" = {
          connection = {
            id                   = "$WIFI_SSID";       # Отображаемое имя профиля в nmcli/GUI = реальный SSID из секрета
            type                 = "802-11-wireless";  # ⚠️ не "wifi" — NM отвергнет
            interface-name       = cfg.iface;
            autoconnect          = true;
            autoconnect-priority = 10;                 # перебивает старые GUI-профили
          };
          wifi = {
            mode = "infrastructure";
            # SSID — из agenix-секрета, подставит envsubst
            ssid = "$WIFI_SSID";
            # band = "a";   # 5 GHz принудительно; раскомментировать при association timeout
          };
          wifi-security = {
            key-mgmt = "wpa-psk";
            # $WIFI_PASSWORD развернёт envsubst из /run/agenix/wifi-password
            # В результирующем файле будет psk=<реальный_пароль> без psk-flags
            psk = "$WIFI_PASSWORD";
          };
          ipv4 = {
            # DHCP + резервация .101 на роутере по MAC = стабильный адрес
            # Альтернатива — жёсткая статика (IP должен быть вне DHCP-пула):
            #   method   = "manual";
            #   address1 = "${cfg.hostIp}/24,${cfg.gateway}";
            method = "auto";
          # ignore-auto-dns = true;
          # dns = "1.1.1.1;8.8.8.8;";
          };
          ipv6.method = "auto";
        };
      };
    };
  };
}
