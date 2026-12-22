# modules/nx_llamacpp_nanbeige.nix
#
# llama-server для Nanbeige4.3-3B (Q8_0).

{ pkgs-unstable, ... }:

let
  modelDir = "/mnt/ai/Nanbeige4.3-3B-GGUF";                # Каталог с GGUF-моделью
in
{
  systemd.user.services.llamacpp-nanbeige = {
    description = "llama-server — Nanbeige 4.3 3B Q8_0 (20K ctx, 100% GPU)";
    after = [ "network-online.target" ];                   # Стартовать после появления сети
    wants = [ "network-online.target" ];                   # Запрашивать сеть перед стартом
    wantedBy = [ ];                                        # запускать вручную: systemctl --user start llamacpp-nanbeige

    serviceConfig = {
      Type = "simple";                                     # Обычный foreground-процесс
      ExecStart = "${pkgs-unstable.llama-cpp-cuda}/bin/llama-server " + builtins.concatStringsSep " " [
        "-m ${modelDir}/Nanbeige4.3-3B-Q8_0.gguf"          # Путь к модели (GGUF)
        "--alias nanbeige-3b"                              # Имя модели в API
        "-ngl 99"                                          # Выгружать слои на GPU (максимально)
        "-fa on"                                           # Flash Attention
        "-c 20480"                                         # Размер контекста (токены)
        "-ctk q8_0 -ctv q8_0"                              # Квантование KV-кэша (K/V)
        "-np 1"                                            # Число параллельных слотов
        "--host 127.0.0.1 --port 8082"                     # Слушать локально на порту 8082
        "--jinja"                                          # Включить Jinja-шаблоны чата
      ];
      Restart = "on-failure";                              # Перезапускать при падении
      RestartSec = 10;                                     # Пауза перед перезапуском (сек)
      StandardOutput = "journal";                          # Логи stdout в journald
      StandardError = "journal";                           # Логи stderr в journald
    };
  };
}
