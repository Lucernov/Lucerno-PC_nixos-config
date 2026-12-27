# modules/nx_nftables.nix
#
# Файервол nftables + инфраструктура для fail2ban
# С настройками из nx_network.nix НЕ связан (не читает my.lan.*), но разделяет с nx_fail2ban.nix таблицу inet f2b-table
_:

{
  networking = {
    nftables.enable = true;                                     # Использовать nftables как backend файервола
    firewall = {
      enable = true;                                            # Включить файервол NixOS
      allowedTCPPorts = [ ];                                    # Открытые TCP-порты (пока пусто)
      allowedUDPPorts = [
        10999                                                   # DST main game
        11000                                                   # DST caves shard
        8766                                                    # DST Steam query
        27016                                                   # UDP Steam master server
      ];
      interfaces = {                                            # Точечные разрешения для LAN/VM (не открывать эти порты глобально/на amn0)
        wlp2s0 = {                                              # Домашняя Wi-Fi сеть 192.168.0.0/24
          allowedTCPPorts = [
            445                                                 # Samba (SMB over TCP)
            5357                                                # WSDD (Web Services Discovery HTTP)
          ];
          allowedUDPPorts = [
            3702                                                # WSDD (WS-Discovery multicast/unicast)
            5353                                                # Avahi (mDNS)
          ];
        };
        virbr0 = {                                              # Локальная сеть виртуальных машин 192.168.122.0/24
          allowedTCPPorts = [
            445                                                 # Samba (SMB over TCP)
            5357                                                # WSDD (Web Services Discovery HTTP)
          ];
          allowedUDPPorts = [
            3702                                                # WSDD (WS-Discovery multicast/unicast)
            5353                                                # Avahi (mDNS)
          ];
        };
      };
      allowPing = false;                                        # Не разрешать стандартное правило ответа на ping
      logRefusedConnections = false;                            # Не логировать отклонённые соединения
      logRefusedPackets = false;                                # Не логировать отклонённые пакеты
      checkReversePath = false;                                 # Отключить проверку reverse path
    };

    # ========== Таблица для fail2ban ==========
    # Один общий набор addr-set-banned — все джейлы (SSH, nginx, ...) скидывают забаненные IP сюда. Цепочка reject'ит любой трафик с этих адресов, независимо от порта
    #
    # Включение SSH:
    #   1. Добавить 22 в allowedTCPPorts выше.
    #   2. services.openssh.enable = true; в packages.nix.
    #   3. Раскомментировать sshd-джейл в nx_fail2ban.nix.
    #
    # ⚠️  Имя набора addr-set-banned захардкожено в nx_fail2ban.nix (action nftables-set). При переименовании — правьте оба файла
    nftables.tables."f2b-table" = {                             # Отдельная таблица nftables для банов fail2ban
      family = "inet";                                          # Семейство inet (IPv4 + IPv6)
      content = ''
        set addr-set-banned {
          type ipv4_addr
        }

        # prio -1 — раньше основного firewall (prio 0)
        chain fail2ban-input {
          type filter hook input priority -1; policy accept;
          ip saddr @addr-set-banned reject with icmp port-unreachable
        }
      '';
    };
  };
}

# =============================================================================
# Полезные команды для мониторинга fail2ban и nftables
# =============================================================================

# 1. Статус fail2ban (список активных джейлов)
#    sudo fail2ban-client status
#
# 2. Статус конкретного джейла
#    sudo fail2ban-client status sshd
#
# 3. Все правила nftables с фильтром по fail2ban
#    sudo nft list ruleset | grep -A5 "fail2ban"
#
# 4. Вся таблица f2b-table
#    sudo nft list table inet f2b-table
#
# 5. Список забаненных IP
#    sudo nft list set inet f2b-table addr-set-banned
#
# 6. Логи fail2ban в реальном времени
#    sudo journalctl -u fail2ban -f

# -----------------------------------------------------------------------------
# Управление банами вручную (для отладки)
# -----------------------------------------------------------------------------

# Забанить:    sudo fail2ban-client set <jail> banip 192.168.1.216
# Разбанить:   sudo fail2ban-client set <jail> unbanip 192.168.1.216
#
# Напрямую через nftables (минуя fail2ban):
#   sudo nft add    element inet f2b-table addr-set-banned { 192.168.1.216 }
#   sudo nft delete element inet f2b-table addr-set-banned { 192.168.1.216 }
#
# Перезагрузить fail2ban после правки конфига:
#   sudo systemctl restart fail2ban
