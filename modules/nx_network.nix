# modules/nx_network.nix
#
# ═══════════════════════════════════════════════════════════════════════════════
# ЕДИНСТВЕННЫЙ ИСТОЧНИК ПРАВДЫ ДЛЯ НАСТРОЕК СЕТИ
# ═══════════════════════════════════════════════════════════════════════════════
#
# Что объявляется здесь:
#   1. networking.hostName       — имя ПК, берётся из mylib.hostName (mylib.nix)
#   2. networking.networkmanager.enable — включение NetworkManager
#   3. Опции config.networking.lan.* (подсеть, шлюз, MAC и т.д.) Потребители: nx_samba.nix, nx_fail2ban.nix, этот же файл (Wi-Fi)
#   4. Опция config.networking.libvirtSubnet.subnet (подсеть virbr0) Потребители: nx_fail2ban.nix, nx_qemu.nix
#   5. Декларативный Wi-Fi-профиль через NetworkManager.ensureProfiles Пароль подставляется из agenix-секрета "wifi-password"
#
# ⚠️  ПРИ СМЕНЕ ИМЕНИ ПК — ПРАВИТЬ mylib.nix → hostName
#     Здесь только ссылка на mylib.hostName, литерала нет
#
# ⚠️  ПРИ СМЕНЕ РОУТЕРА / ПОДСЕТИ — ПРАВИТЬ ТОЛЬКО networking.lan.base
#     Все производные значения (subnet, gateway, hostIp, sambaAllow) вычисляются из base автоматически
#
# ⚠️  ПРИ СМЕНЕ ПАРОЛЯ WI-FI:
#     cd ~/nixos-config/secrets
#     ragenix -e wifi-password.age -i ~/.config/agenix/keys.txt
#     # содержимое ОБЯЗАТЕЛЬНО в формате KEY=VALUE:
#     #     WIFI_PASSWORD=новый_пароль
#     local-up
#
# 📌 agenix-секрет "wifi-password" обязан быть в формате "KEY=VALUE", потому что он используется как EnvironmentFile для envsubst
#    Если положить просто "08071984" — в профиле получится psk=$WIFI_PASSWORD (пустая подстановка) и Wi-Fi НЕ подключится
#
# Как узнать свои значения:
#   ip -br -4 addr              → первые 3 октета → networking.lan.base
#   ip route | grep default     → шлюз (обычно .1)
#   ip -br link                 → имя интерфейса (wlp2s0 / enp4s0)
#   ip link show wlp2s0         → MAC-адрес
#   nmcli -t -f NAME,TYPE,DEVICE connection show --active | grep 802-11-wireless
#                               → имя текущего Wi-Fi-профиля (SSID)
{ config, lib, myLib, ... }:
let
  # ─────────────────────────────────────────────────────────────
  # 🌐 ЛОКАЛЬНАЯ СЕТЬ — МЕНЯТЬ ТОЛЬКО ЗДЕСЬ
  # Первые три октета подсети /24. Узнать: ip -br -4 addr
  # ─────────────────────────────────────────────────────────────
  baseDefault = "192.168.0";

  # Псевдоним для config.networking.lan — используется в дефолтах опций.
  # Благодаря ленивой вычисляемости, если пользователь переопределит
  # networking.lan.base, все производные пересчитаются автоматически.
  cfg = config.networking.lan;
in
{
  # ========== Опции: networking ==========
  # lan.* и libvirtSubnet.* объявлены под общим деревом networking — модульная
  # система сольёт их с системными опциями networking точно так же, как если
  # писать двумя раздельными блоками options.networking.lan / .libvirtSubnet
  options.networking = with lib; {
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
      ssid = mkOption {
        type = types.str;
        default = "Pautinko-Lucerno";
        description = "Имя Wi-Fi сети (SSID). Совпадает с именем профиля NetworkManager";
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
      #      a) NixOS генерирует шаблон профиля с плейсхолдером psk=$WIFI_PASSWORD
      #      b) ensure-profiles.service прогоняет шаблон через envsubst, подставляя значения из EnvironmentFile
      #      c) EnvironmentFile — это agenix-секрет "wifi-password" (поэтому он обязан быть в формате WIFI_PASSWORD=...)
      #      d) Готовый профиль пишется в /run/NetworkManager/system-connections/
      #
      #    /run — tmpfs, при загрузке создаётся заново из Nix + agenix.
      #    /etc/NetworkManager/system-connections/ (persistent) имеет ПРИОРИТЕТ над /run. Поэтому старый GUI-профиль с тем же SSID нужно один раз удалить при миграции:
      #    sudo nmcli connection delete "<UUID старого профиля>"
      # ─────────────────────────────────────────────────────────────
      networkmanager.ensureProfiles = {
        # Секрет как EnvironmentFile: envsubst возьмёт из него WIFI_PASSWORD
        environmentFiles = [ config.age.secrets."wifi-password".path ];

        profiles."${cfg.ssid}" = {
          connection = {
            id                   = cfg.ssid;
            type                 = "802-11-wireless";  # ⚠️ не "wifi" — NM отвергнет
            interface-name       = cfg.iface;
            autoconnect          = true;
            autoconnect-priority = 10;                 # перебивает старые GUI-профили
          };
          wifi = {
            mode = "infrastructure";
            ssid = cfg.ssid;
            # band = "a";   # 5 GHz принудительно; раскомментировать при association timeout
          };
          wifi-security = {
            key-mgmt = "wpa-psk";
            # $WIFI_PASSWORD развернёт envsubst из /run/agenix/wifi-password.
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
