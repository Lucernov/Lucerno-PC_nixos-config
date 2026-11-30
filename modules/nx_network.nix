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

{ config, pkgs, lib, ... }:

let
  # ─────────────────────────────────────────────────────────────
  # 🌐 ЛОКАЛЬНАЯ СЕТЬ — МЕНЯТЬ ТОЛЬКО ЗДЕСЬ
  # ─────────────────────────────────────────────────────────────
  # ВНИМАНИЕ: в твоём фрагменте было "192.168.0".
  # Если твой роутер на самом деле 192.168.1.1, поменяй на "192.168.1"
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
    # 1. Применяем значения по умолчанию (или переопределения из hardware-configuration.nix)
    networking.lan = {
      subnet       = "${lanBase}.0/24";
      sambaAllow   = "${lanBase}.";
      gateway      = "${lanBase}.1";
      hostIp       = "${lanBase}.101";
      iface        = "wlp2s0";
      mac          = "30:05:05:49:21:09";
      ssid         = "Pautinko-Lucerno";
    };

    # 2. Включаем NetworkManager
    networking.networkmanager.enable = true;

    # 3. Декларативное создание профиля подключения (использует опции выше!)
    networking.networkmanager.ensureProfiles.profiles = {
      "${config.networking.lan.ssid}" = {
        connection = {
          id = config.networking.lan.ssid;
          type = "wifi";
          interface-name = config.networking.lan.iface;
          autoconnect = true;
          autoconnect-priority = 10;
        };
        wifi = {
          mode = "infrastructure";
          ssid = config.networking.lan.ssid;
        };
        wifi-security = {
          key-mgmt = "wpa-psk";
          # ВАЖНО: Строка-заглушка. Nix не будет пытаться читать /run/agenix во время сборки
          psk = "__AGENIX_PLACEHOLDER__";
        };
        ipv4 = {
          method = "manual";
          addresses = "${config.networking.lan.hostIp}/24";
          gateway = config.networking.lan.gateway;
          dns = "${config.networking.lan.gateway},1.1.1.1";
        };
      };
    };

    # 4. Инъекция реального пароля из agenix после создания файла профиля
    systemd.services.NetworkManager-ensure-profiles = {
      requires = [ "agenix.service" ];
      after = [ "agenix.service" ];

      # lib.mkAfter добавляет этот код в конец оригинального скрипта генерации профилей
      script = lib.mkAfter ''
        if [ -f /run/agenix/wifi-password ]; then
          # Читаем пароль, удаляя возможные скрытые переносы строк
          PASSWORD=$(tr -d '\n' < /run/agenix/wifi-password)

          # nmcli корректно экранирует любые спецсимволы в пароле
          ${pkgs.networkmanager}/bin/nmcli connection modify "${config.networking.lan.ssid}" wifi-sec.psk "$PASSWORD"

          # Перезагружаем профили и инициируем подключение
          ${pkgs.networkmanager}/bin/nmcli connection reload
          ${pkgs.networkmanager}/bin/nmcli connection up "${config.networking.lan.ssid}" || true
        fi
      '';
    };
  };
}
