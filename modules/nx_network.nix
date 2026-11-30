# modules/nx_network.nix
#
# ЕДИНСТВЕННЫЙ ИСТОЧНИК ПРАВДЫ ДЛЯ НАСТРОЕК СЕТИ
#
# Этот модуль:
#   1. Объявляет опции config.networking.lan.* (подсеть, шлюз, MAC и т.д.)
#      — используются в nx_samba.nix, nx_fail2ban.nix
#   2. Создаёт декларативный Wi-Fi-профиль через NetworkManager.ensureProfiles
#      — пароль читается из agenix-секрета "wifi-password"
#
# ⚠️  ПРИ СМЕНЕ РОУТЕРА / ПОДСЕТИ — ПРАВИТЬ ТОЛЬКО lanBase НИЖЕ.
#     Все производные значения вычисляются автоматически.
#
# ⚠️  ПРИ СМЕНЕ ПАРОЛЯ WI-FI:
#     cd ~/nixos-config/secrets
#     ragenix -e wifi-password.age -i ~/.config/agenix/keys.txt
#     # вписать новый пароль, сохранить
#     local-up
#
# Как узнать свои значения:
#   ip -br -4 addr              → первые 3 октета → lanBase
#   ip route | grep default     → шлюз (обычно .1)
#   ip -br link                 → имя интерфейса (wlp2s0 / enp4s0)
#   ip link show wlp2s0         → MAC-адрес
#   nmcli -t -f NAME,TYPE,DEVICE connection show --active | grep 802-11-wireless
#                               → имя текущего Wi-Fi-профиля (SSID)
{ config, lib, ... }:
let
  # ─────────────────────────────────────────────────────────────
  # 🌐 ЛОКАЛЬНАЯ СЕТЬ — МЕНЯТЬ ТОЛЬКО ЗДЕСЬ
  # ─────────────────────────────────────────────────────────────
  lanBase = "192.168.0";
in
{
  # ========== Опции: networking.lan ==========
  options.networking.lan = with lib; {
    base = mkOption {
      type = types.str;
      default = lanBase;
      description = "Первые три октета подсети (например, 192.168.0)";
    };
    subnet = mkOption {
      type = types.str;
      default = "${lanBase}.0/24";
      description = "Подсеть в CIDR-нотации. Используется в fail2ban ignoreIP и nftables";
    };
    sambaAllow = mkOption {
      type = types.str;
      default = "${lanBase}.";
      description = "Префикс для Samba hosts allow (с точкой на конце). Форма Samba: '192.168.0.'";
    };
    gateway = mkOption {
      type = types.str;
      default = "${lanBase}.1";
      description = "IP роутера (шлюз по умолчанию). Обычно .1";
    };
    hostIp = mkOption {
      type = types.str;
      default = "${lanBase}.101";
      description = "Желаемый статический IP этого ПК. Должен быть зарезервирован на роутере по MAC";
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

  # ========== Опции: networking.libvirtSubnet ==========
  options.networking.libvirtSubnet = with lib; {
    subnet = mkOption {
      type = types.str;
      default = "192.168.122.0/24";
      description = "Подсеть виртуальных машин libvirt (virbr0). Настраивается в nx_qemu.nix";
    };
  };

  # ========== Значения ==========
  config = {
    networking.lan = {
      subnet       = "${lanBase}.0/24";
      sambaAllow   = "${lanBase}.";
      gateway      = "${lanBase}.1";
      hostIp       = "${lanBase}.101";
      iface        = "wlp2s0";
      mac          = "30:05:05:49:21:09";
      ssid         = "Pautinko-Lucerno";
    };

    networking.libvirtSubnet.subnet = "192.168.122.0/24";

    # ========== ДЕКЛАРАТИВНЫЙ WI-FI-ПРОФИЛЬ ==========
    #
    # NetworkManager.ensureProfiles создаёт файл
    # /etc/NetworkManager/system-connections/Pautinko-Lucerno.nmconnection
    #
    # Пароль читается из /run/agenix/wifi-password (tmpfs, owner=root, mode=0400)
    # builtins.readFile выполняется на этапе оценки Nix — пароль попадает в
    # store как часть nmconnection-файла, но сам store-путь доступен только root
    #
    # ⚠️  После первого rebuild удалить старый GUI-профиль (иначе NM увидит
    #     два профиля с одинаковым SSID):
    #       nmcli connection show
    #       # найти профиль с SSID "Pautinko-Lucerno", у которого UUID ≠ имя файла
    #       sudo nmcli connection delete "<UUID или имя>"
    #
    networking.networkmanager.ensureProfiles.profiles = {
      "Pautinko-Lucerno" = {
        connection = {
          id             = "Pautinko-Lucerno";
          type           = "802-11-wireless";
          interface-name = config.networking.lan.iface;   # wlp2s0 — только на этом интерфейсе
          autoconnect    = true;
          # Приоритет выше дефолтного (0), чтобы NM выбирал этот профиль,
          # если вдруг останется старый GUI-профиль с тем же SSID
          autoconnect-priority = 10;
        };
        wifi = {
          mode  = "infrastructure";
          ssid  = config.networking.lan.ssid;
          band  = "a";   # 5 GHz (меньше помех, выше скорость); "bg" = 2.4 GHz;
        };
        wifi-security = {
          key-mgmt = "wpa-psk";
          # Читаем пароль из agenix-секрета. builtins.readFile работает на этапе
          # оценки Nix — пароль попадает в nmconnection-файл как обычный текст,
          # но файл доступен только root (0600 от ensureProfiles).
          psk = builtins.readFile config.age.secrets."wifi-password".path;
        };
        ipv4 = {
          # DHCP + резервация на роутере по MAC = стабильный IP без статики.
          # Если когда-нибудь понадобится жёсткая статика — раскомментировать:
          # method   = "manual";
          # address1 = "${config.networking.lan.hostIp}/24,${config.networking.lan.gateway}";
          method = "auto";
        };
        ipv6.method = "auto";
      };
    };
  };
}
