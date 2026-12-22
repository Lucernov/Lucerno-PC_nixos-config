# modules/nx_qemu.nix
#
# Виртуализация QEMU/KVM + libvirt
# NAT-сеть "default" (virbr0) конфигурируется декларативно через XML
#
# Подсеть берётся из config.my.libvirtSubnet.subnet (nx_network.nix), чтобы fail2ban и libvirt смотрели на ОДНУ И ТУ ЖЕ подсеть
#
# ⚠️  Поддерживается только /24 (стандарт libvirt). При смене на /16 нужно вручную поправить netmask и range ниже
{ config, lib, pkgs, ... }:

let
  # ─── Парсим CIDR из nx_network.nix ────────────────────────────────────────
  # "192.168.122.0/24" → prefix = "192.168.122"
  subnetCidr = config.my.libvirtSubnet.subnet;
  baseIp     = lib.head (lib.splitString "/" subnetCidr);          # "192.168.122.0"
  octets     = lib.splitString "." baseIp;                         # ["192" "168" "122" "0"]
  prefix     = lib.concatStringsSep "." (lib.take 3 octets);       # "192.168.122"

  # ─── XML NAT-сети для virbr0 ──────────────────────────────────────────────
  networkXML = ''
    <network>
      <name>default</name>
      <forward mode='nat'>
        <nat>
          <port start='1024' end='65535'/>
        </nat>
      </forward>
      <bridge name='virbr0' stp='on' delay='0'/>
      <domain name='default'/>
      <ip address='${prefix}.1' netmask='255.255.255.0'>
        <dhcp>
          <range start='${prefix}.2' end='${prefix}.254'/>
        </dhcp>
      </ip>
    </network>
  '';
in
{
  virtualisation = {
    libvirtd.enable = true;                                       # демон QEMU/KVM
    spiceUSBRedirection.enable = true;                            # USB через SPICE
  };

  # Декларативный XML-файл сети default
  environment.etc."libvirt/qemu/networks/default.xml".text = networkXML;

  # ─────────────────────────────────────────────────────────────────────────
  # Oneshot-сервис создаёт и поднимает NAT-сеть default
  # Стартует после libvirtd.service (virsh работает только через его сокет)
  # Все шаги идемпотентны: net-define — только если сети нет, net-start — только если не активна, net-autostart — всегда (повтор не ломает)
  # Ошибки НЕ глушатся через `|| true` — причина видна в `systemctl status libvirt-default-network`
  # ─────────────────────────────────────────────────────────────────────────
  systemd.services.libvirt-default-network = {
    description = "Define and start libvirt default NAT network";
    after       = [ "libvirtd.service" ];                      # Запускать после libvirtd
    requires    = [ "libvirtd.service" ];                      # Жёсткая зависимость от libvirtd
    wantedBy    = [ "multi-user.target" ];                     # Включать при обычной загрузке системы

    serviceConfig = {
      Type            = "oneshot";                             # Одноразовый запуск (скрипт отрабатывает и завершается)
      RemainAfterExit = true;                                  # Считать сервис активным после успешного завершения
    };

    script = ''
      set -e

      # Определить сеть, только если её ещё нет (идемпотентно).
      ${pkgs.libvirt}/bin/virsh net-info default >/dev/null 2>&1 \
        || ${pkgs.libvirt}/bin/virsh net-define /etc/libvirt/qemu/networks/default.xml

      # Запустить, если не активна. Проверка через net-info, а не `|| true`,
      # чтобы не глушить реальные ошибки (например, конфликт имени virbr0).
      if ! ${pkgs.libvirt}/bin/virsh net-info default \
             | ${pkgs.gnugrep}/bin/grep -q "Active:.*yes"; then
        ${pkgs.libvirt}/bin/virsh net-start default
      fi

      # Автозапуск (идемпотентно).
      ${pkgs.libvirt}/bin/virsh net-autostart default
    '';
  };

  assertions = [
    {
      assertion = lib.hasSuffix "/24" config.my.libvirtSubnet.subnet; # Поддерживается только подсеть с маской /24
      message = "nx_qemu.nix поддерживает только /24 для libvirt-сети. Правьте netmask/range вручную.";
    }
  ];
}

# Полезные команды:
#   sudo virsh net-list --all                    # статус сетей
#   sudo virsh net-start default                 # запуск вручную
#   sudo virsh net-destroy default               # остановка
#   sudo qemu-img create -f qcow2 /mnt/sys_archiv/windows/win11.qcow2 60G
