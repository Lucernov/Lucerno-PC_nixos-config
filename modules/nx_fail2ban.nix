# modules/nx_fail2ban.nix
#
# fail2ban включён в конфиге, но джейлов пока нет (порты закрыты).
# Инфраструктура готова: добавление джейла = раскомментировать блок.
#
# Зависимости из nx_network.nix:
#   config.my.lan.subnet              → ignoreIP (домашняя сеть)
#   config.my.libvirtSubnet.subnet    → ignoreIP (виртуалки libvirt)
#
# Зависимости из nx_nftables.nix:
#   набор inet f2b-table addr-set-banned — сюда падают баны через action nftables-set.
{ config, ... }:

{
  services.fail2ban = {
    enable = false;                                             # Выключено: джейлов/открытых портов пока нет (см. шапку файла)
    daemonSettings = {
      DEFAULT.loglevel = "INFO";                                # Уровень логов демона fail2ban
    };
    ignoreIP = [                                                # IP/подсети, которые никогда не банятся
      "127.0.0.1/8"                                             # localhost (IPv4)
      "::1"                                                     # localhost (IPv6)
      config.my.lan.subnet                                      # Домашняя LAN из nx_network.nix
      config.my.libvirtSubnet.subnet                            # Сеть libvirt из nx_network.nix
    ];

    # ========== Джейлы (jails) ==========
    # Пусто. Шаблон джейла:
    #
    #   <имя> = ''
    #     enabled      = true
    #     port         = <порт>
    #     filter       = <из filter.d>
    #     journalmatch = <что смотреть в journald>
    #     maxretry     = <попыток до бана>
    #     bantime      = <длительность>
    #     findtime     = <окно>
    #     action       = nftables-set
    #   '';
    #
    # Пример SSH (раскомментировать вместе с services.openssh.enable):
    #
    #   sshd = ''
    #     enabled      = true
    #     port         = ssh
    #     filter       = sshd
    #     journalmatch = _SYSTEMD_UNIT=sshd.service + _COMM=sshd
    #     maxretry     = 3
    #     bantime      = 1d
    #     findtime     = 10m
    #     action       = nftables-set
    #   '';
    jails = { };                                                # Активные джейлы (пока пусто, см. шаблон выше)
  };

  # ========== Кастомное действие для nftables ==========
  # Вместо стандартных ipset/iptables/mail — добавляем/удаляем IP
  # из nftables-набора addr-set-banned (см. nx_nftables.nix).
  environment.etc."fail2ban/action.d/nftables-set.conf".text = ''
    [Definition]
    actionban   = /run/current-system/sw/bin/nft add    element inet f2b-table addr-set-banned { <ip> }   # Добавить IP в набор бана nftables
    actionunban = /run/current-system/sw/bin/nft delete element inet f2b-table addr-set-banned { <ip> }   # Убрать IP из набора бана nftables
  '';
}
