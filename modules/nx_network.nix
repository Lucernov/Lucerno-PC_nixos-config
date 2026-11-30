# modules/nx_network.nix
#
# ЕДИНСТВЕННЫЙ ИСТОЧНИК ПРАВДЫ ДЛЯ НАСТРОЕК СЕТИ
#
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
    base = mkOption { type = types.str; default = lanBase; };
    subnet = mkOption { type = types.str; default = "${lanBase}.0/24"; };
    sambaAllow = mkOption { type = types.str; default = "${lanBase}."; };
    gateway = mkOption { type = types.str; default = "${lanBase}.1"; };
    hostIp = mkOption { type = types.str; default = "${lanBase}.101"; };
    iface = mkOption { type = types.str; default = "wlp2s0"; };
    mac = mkOption { type = types.str; default = "30:05:05:49:21:09"; };
    ssid = mkOption { type = types.str; default = "Pautinko-Lucerno"; };
  };

  options.networking.libvirtSubnet = with lib; {
    subnet = mkOption { type = types.str; default = "192.168.122.0/24"; };
  };

  # ========== Значения ==========
  config = {
    networking.lan = {
      subnet     = "${lanBase}.0/24";
      sambaAllow = "${lanBase}.";
      gateway    = "${lanBase}.1";
      hostIp     = "${lanBase}.101";
      iface      = "wlp2s0";
      mac        = "30:05:05:49:21:09";
      ssid       = "Pautinko-Lucerno";
    };

    networking.libvirtSubnet.subnet = "192.168.122.0/24";

    networking.networkmanager.enable = true;

    # 3. Декларативный Wi-Fi-профиль с использованием environmentFiles
    networking.networkmanager.ensureProfiles = {
      # Указываем agenix-секрет как файл с переменными окружения.
      # Имя секрета в вашей конфигурации agenix — "wifi-password".
      environmentFiles = [ config.age.secrets."wifi-password".path ];

      profiles = {
        "${config.networking.lan.ssid}" = {
          connection = {
            id                   = config.networking.lan.ssid;
            type                 = "802-11-wireless";
            interface-name       = config.networking.lan.iface;
            autoconnect          = true;
            autoconnect-priority = 10;
          };
          wifi = {
            mode = "infrastructure";
            ssid = config.networking.lan.ssid;
          };
          wifi-security = {
            key-mgmt = "wpa-psk";
            # Используем переменную, которая будет подставлена из environmentFiles
            psk = "$WIFI_PASSWORD";
          };
          ipv4 = {
            method = "auto";
          };
          ipv6.method = "auto";
        };
      };
    };
  };
}
