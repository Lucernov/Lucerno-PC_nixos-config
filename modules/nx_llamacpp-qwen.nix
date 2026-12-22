# modules/nx_llamacpp-qwen.nix
#
# llama-server для Qwen4-35B-A3B (IQ3_XXS + engram на NVMe).
# MoE-эксперты слоёв 10–39 выгружены в RAM, attention на GPU.

{ pkgs, pkgs-unstable, ... }:

let
  modelDir = "/mnt/ai/Qwen4-35B-A3B-GGUF";                # Каталог с GGUF-моделью
in
{
  systemd.user.services.llamacpp-qwen = {
    description = "llama-server — Qwen4 35B MoE (8GB VRAM + RAM)";
    after = [ "network-online.target" ];                   # Стартовать после появления сети
    wants = [ "network-online.target" ];                   # Запрашивать сеть перед стартом
    wantedBy = [ ];                                        # запускать вручную: systemctl --user start llamacpp-qwen

    serviceConfig = {
      Type = "simple";                                     # Обычный foreground-процесс
      ExecStart = "${pkgs-unstable.llama-cpp-cuda}/bin/llama-server " + builtins.concatStringsSep " " [
        "-m ${modelDir}/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf" # Путь к модели (GGUF, multi-part)
        "--ple ${modelDir}/engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file"          # Engram/PLE-файл (на NVMe)
        "--alias qwen4-35b-a3b"                            # Имя модели в API
        "-ngl 99"                                          # Выгружать слои на GPU (максимально)
        "-ot ${pkgs.lib.escapeShellArg "blk\\.(1[0-9]|2[0-9]|3[0-9])\\.ffn_.*_exps\\.=CPU"}" # MoE-эксперты слоёв 10-39 оставить в RAM
        "--lazy-mode auto"                                 # Ленивая загрузка (auto)
        "--load-mode none"                                 # Режим загрузки
        "-fa on"                                           # Flash Attention
        "-c 32768"                                         # Размер контекста (токены)
        "-ctk q8_0 -ctv q8_0"                              # Квантование KV-кэша (K/V)
        "--no-reasoning-preserve"                          # Не сохранять reasoning-блоки
        "--host 127.0.0.1 --port 8080"                     # Слушать локально на порту 8080
        "--jinja"                                          # Включить Jinja-шаблоны чата
      ];
      Restart = "on-failure";                              # Перезапускать при падении
      RestartSec = 10;                                     # Пауза перед перезапуском (сек)
      StandardOutput = "journal";                          # Логи stdout в journald
      StandardError = "journal";                           # Логи stderr в journald
    };
  };
}
