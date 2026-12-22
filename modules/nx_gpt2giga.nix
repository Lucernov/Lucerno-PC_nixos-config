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
    description = "gpt2giga — OpenAI-compatible proxy for GigaChat"; # Описание user-сервиса
    after = [ "network-online.target" ];                             # Запускать после появления сети
    wants = [ "network-online.target" ];                             # Запрашивать сеть перед стартом
    wantedBy = [ "default.target" ];                                 # автозапуск при входе в пользовательскую сессию

    serviceConfig = {
      Type = "simple";                                               # Обычный foreground-процесс
      ExecStart = "${home}/.local/bin/gpt2giga --env-path ${home}/.config/gpt2giga/.env"; # Запуск прокси с путём к .env (ключ/scope)
      WorkingDirectory = "${home}/.config/gpt2giga";                 # Рабочая директория сервиса
      Restart = "on-failure";                                        # Перезапускать при падении
      RestartSec = 5;                                                # Пауза перед перезапуском (сек)
    };
  };
}

# systemctl --user start gpt2giga      # запустить
# systemctl --user stop gpt2giga       # остановить
# systemctl --user restart gpt2giga    # перезапустить
# systemctl --user status gpt2giga     # статус
# journalctl --user -u gpt2giga -n 50  # последние логи
