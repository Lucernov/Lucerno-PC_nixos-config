# modules/nx_network.nix
#
# ЕДИНСТВЕННЫЙ ИСТОЧНИК ПРАВДЫ ДЛЯ НАСТРОЕК СЕТИ
#
# Этот модуль:
#   1. Объявляет опции config.networking.lan.* (подсеть, шлюз, MAC и т.д.)
#      — используются в nx_samba.nix, nx_fail2ban.nix
#   2. Создаёт декларативный Wi-Fi-профиль через NetworkManager.ensureProfiles
#      — пароль инжектится из agenix-секрета "wifi-password" на этапе загрузки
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
  # Первые три октета подсети /24. Узнать: ip -br -4 addr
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
    # 1. Применяем значения (производные от lanBase)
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

    # 2. Включаем NetworkManager
    networking.networkmanager.enable = true;

    # 3. Декларативный Wi-Fi-профиль (значения берутся из опций выше)
    #
    # ensureProfiles создаёт файл:
    #   /etc/NetworkManager/system-connections/Pautinko-Lucerno.nmconnection
    #
    # Пароль на этапе сборки НЕ читается (pure evaluation) — вместо него
    # заглушка, которую заменяет реальный пароль скрипт из п.4.
    #
    # ⚠️  После первого успешного применения УДАЛИТЬ старый GUI-профиль,
    #     иначе NM увидит два профиля с одинаковым SSID:
    #       nmcli connection show
    #       sudo nmcli connection delete "7e2cff39-9f59-4821-8c42-6342db9189b3"
    networking.networkmanager.ensureProfiles.profiles = {
      "${config.networking.lan.ssid}" = {
        connection = {
          id                   = config.networking.lan.ssid;
          type                 = "802-11-wireless";   # ← ВНИМАНИЕ: не "wifi", NM отвергнет профиль
          interface-name       = config.networking.lan.iface;
          autoconnect          = true;
          autoconnect-priority = 10;                  # выше дефолтного, чтобы перебить старый GUI-профиль
        };
        wifi = {
          mode = "infrastructure";
          ssid = config.networking.lan.ssid;
          # band = "a";   # 5 GHz принудительно (у тебя 866/866 на 5G — можно раскомментировать)
        };
        wifi-security = {
          key-mgmt = "wpa-psk";
          # Строка-заглушка. Заменяется реальным паролем скриптом из п.4.
          psk = "__AGENIX_PLACEHOLDER__";
        };
        ipv4 = {
          # DHCP + резервация .101 на роутере по MAC = стабильный адрес
          # без риска конфликта с DHCP-пулом. Профиль при этом декларативен.
          method = "auto";

          # Альтернатива — жёсткая статика (IP ДОЛЖЕН быть вне DHCP-пула роутера!):
          # method   = "manual";
          # address1 = "${config.networking.lan.hostIp}/24,${config.networking.lan.gateway}";
          # dns      = "1.1.1.1;9.9.9.9;";
        };
        ipv6.method = "auto";
      };
    };

    # 4. Инъекция реального пароля из agenix
    #
    # ВАЖНЫЕ ФАКТЫ:
    #   - В этой версии agenix НЕТ отдельного юнита "agenix.service"
    #     (секреты расшифровываются activation-скриптами до старта сервисов),
    #     поэтому requires/after на него вешать НЕЛЬЗЯ — сервис не запустится.
    #   - Оригинальный скрипт ensure-profiles выполняется ДО NetworkManager,
    #     поэтому nmcli здесь не работает (демон ещё не поднят).
    #     Правим сгенерированный .nmconnection напрямую через sed.
    #   - lib.mkAfter добавляет наш код в КОНЕЦ оригинального скрипта,
    #     т.е. файл профиля уже создан и мы можем его редактировать.
    systemd.services.NetworkManager-ensure-profiles = {
      script = lib.mkAfter ''
        # ... (цикл ожидания без изменений) ...

        NM_FILE="/etc/NetworkManager/system-connections/${config.networking.lan.ssid}.nmconnection"

        if [ -f /run/agenix/wifi-password ] && [ -f "$NM_FILE" ]; then
          PASSWORD=$(tr -d '\n' < /run/agenix/wifi-password)

          # Экранируем спецсимволы sed: & | \ (иначе sed сломает подстановку)
          ESCAPED=$(printf '%s' "$PASSWORD" | sed -e 's/[&|\\]/\\&/g')

          # Заменяем заглушку на реальный пароль в [wifi-security]
          #   ↓↓↓ ВАЖНО: ''${ESCAPED} — это экранирование для Nix,
          #        чтобы в bash ушло именно ${ESCAPED}, а не Nix-интерполяция
          sed -i "s|__AGENIX_PLACEHOLDER__|''${ESCAPED}|" "$NM_FILE"
        else
          echo "WARNING: wifi-password или nmconnection-файл не найдены — пароль не инжектнут"
        fi
      '';
    };
  };
}
