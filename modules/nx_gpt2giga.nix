# modules/nx_gpt2giga.nix
#
# Прокси gpt2giga: принимает OpenAI-совместимые запросы на :8090
# и переводит их в GigaChat API. Ключ и scope — в ~/.config/gpt2giga/.env
# (создаётся вручную, chmod 600, в git не хранится).

{ myLib, ... }:

let
  inherit (myLib) home;
in
{
  systemd.user.services.gpt2giga = {
    description = "gpt2giga — OpenAI-compatible proxy for GigaChat";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "default.target" ];  # автозапуск при входе

    serviceConfig = {
      Type = "simple";
      ExecStart = "${home}/.local/bin/gpt2giga --env-path ${home}/.config/gpt2giga/.env";
      WorkingDirectory = "${home}/.config/gpt2giga";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}

# systemctl --user start gpt2giga      # запустить
# systemctl --user stop gpt2giga       # остановить
# systemctl --user restart gpt2giga    # перезапустить
# systemctl --user status gpt2giga     # статус
# journalctl --user -u gpt2giga -n 50  # последние логи
