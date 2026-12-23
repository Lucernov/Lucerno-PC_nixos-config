# modules/nx_llamacpp.nix
#
# Локальные llama.cpp серверы (llama-server) + ярлыки Start/Stop/Status.

{ pkgs, pkgs-unstable, myLib, ... }:

let
  inherit (myLib) home;

  nanbeigeModelDir = "/mnt/ai/Nanbeige4.3-3B-GGUF";                                           # Каталог с GGUF-моделью Nanbeige4.3-3B
  qwenModelDir = "/mnt/ai/Qwen4-35B-A3B-GGUF";                                                # Каталог с GGUF-моделью Qwen4-35B-A3B

  mkLlamaDesktop = { name, service, label }:                                                  # Хелпер: скрипты + .desktop для одного llama-server
    let
      startScript = pkgs.writeShellScript "start-${name}" ''                                  # Запуск user-сервиса
        systemctl --user start ${service}
      '';
      stopScript = pkgs.writeShellScript "stop-${name}" ''                                    # Остановка user-сервиса
        systemctl --user stop ${service}
      '';
      statusScript = pkgs.writeShellScript "status-${name}" ''                                # Статус сервиса в терминале
        kitty --title "${label} Status" bash -c "systemctl --user status ${service}; echo 'Press any key to close...'; read -n 1"
      '';

      startDesktop = pkgs.writeTextFile {                                                     # Ярлык "Start ..."
        name = "${name}-start.desktop";
        destination = "/share/applications/${name}-start.desktop";
        text = ''
          [Desktop Entry]
          Version=1.0
          Type=Application
          Name=Start ${label}
          Comment=Start ${label} (llama-server)
          Exec=${startScript}
          Icon=applications-development
          Categories=Development;
          Terminal=false
          StartupNotify=false
        '';
      };

      stopDesktop = pkgs.writeTextFile {                                                      # Ярлык "Stop ..."
        name = "${name}-stop.desktop";
        destination = "/share/applications/${name}-stop.desktop";
        text = ''
          [Desktop Entry]
          Version=1.0
          Type=Application
          Name=Stop ${label}
          Comment=Stop ${label} (llama-server)
          Exec=${stopScript}
          Icon=applications-development
          Categories=Development;
          Terminal=false
          StartupNotify=false
        '';
      };

      statusDesktop = pkgs.writeTextFile {                                                    # Ярлык "Status ..." (открывает терминал)
        name = "${name}-status.desktop";
        destination = "/share/applications/${name}-status.desktop";
        text = ''
          [Desktop Entry]
          Version=1.0
          Type=Application
          Name=${label} Status
          Comment=Show ${label} status
          Exec=${statusScript}
          Icon=applications-development
          Categories=Development;
          Terminal=true
          StartupNotify=false
        '';
      };
    in [                                                                                      # Линки .desktop в ~/.local/share/applications
      (myLib.mkLink "${home}/.local/share/applications/${name}-start.desktop" "${startDesktop}/share/applications/${name}-start.desktop")
      (myLib.mkLink "${home}/.local/share/applications/${name}-stop.desktop" "${stopDesktop}/share/applications/${name}-stop.desktop")
      (myLib.mkLink "${home}/.local/share/applications/${name}-status.desktop" "${statusDesktop}/share/applications/${name}-status.desktop")
    ];

  nanbeigeDesktop = mkLlamaDesktop {                                                          # Ярлыки для Nanbeige
    name = "llamacpp-nanbeige";
    service = "llamacpp-nanbeige";
    label = "Nanbeige 3B";
  };

  qwenDesktop = mkLlamaDesktop {                                                              # Ярлыки для Qwen
    name = "llamacpp-qwen";
    service = "llamacpp-qwen";
    label = "Qwen4 35B";
  };
in
{
  systemd = {
    user.services = {
      llamacpp-nanbeige = {
        description = "llama-server — Nanbeige 4.3 3B Q8_0 (20K ctx, 100% GPU)";
        after = [ "network-online.target" ];                                                  # Стартовать после появления сети
        wants = [ "network-online.target" ];                                                  # Запрашивать сеть перед стартом
        wantedBy = [ ];                                                                       # запускать вручную: systemctl --user start llamacpp-nanbeige

        serviceConfig = {
          Type = "simple";                                                                    # Обычный foreground-процесс
          ExecStart = "${pkgs-unstable.llama-cpp-cuda}/bin/llama-server " + builtins.concatStringsSep " " [
            "-m ${nanbeigeModelDir}/Nanbeige4.3-3B-Q8_0.gguf"                                 # Путь к модели (GGUF)
            "--alias nanbeige-3b"                                                             # Имя модели в API
            "-ngl 99"                                                                         # Выгружать слои на GPU (максимально)
            "-fa on"                                                                          # Flash Attention
            "-c 20480"                                                                        # Размер контекста (токены)
            "-ctk q8_0 -ctv q8_0"                                                             # Квантование KV-кэша (K/V)
            "-np 1"                                                                           # Число параллельных слотов
            "--host 127.0.0.1 --port 8082"                                                    # Слушать локально на порту 8082
            "--jinja"                                                                         # Включить Jinja-шаблоны чата
          ];
          Restart = "on-failure";                                                             # Перезапускать при падении
          RestartSec = 10;                                                                    # Пауза перед перезапуском (сек)
          StandardOutput = "journal";                                                         # Логи stdout в journald
          StandardError = "journal";                                                          # Логи stderr в journald
        };
      };

      llamacpp-qwen = {
        description = "llama-server — Qwen4 35B MoE (8GB VRAM + RAM)";
        after = [ "network-online.target" ];                                                  # Стартовать после появления сети
        wants = [ "network-online.target" ];                                                  # Запрашивать сеть перед стартом
        wantedBy = [ ];                                                                       # запускать вручную: systemctl --user start llamacpp-qwen

        serviceConfig = {
          Type = "simple";                                                                    # Обычный foreground-процесс
          ExecStart = "${pkgs-unstable.llama-cpp-cuda}/bin/llama-server " + builtins.concatStringsSep " " [
            "-m ${qwenModelDir}/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf"      # Путь к модели (GGUF, multi-part)
            "--ple ${qwenModelDir}/engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file"              # Engram/PLE-файл (на NVMe)
            "--alias qwen4-35b-a3b"                                                           # Имя модели в API
            "-ngl 99"                                                                         # Выгружать слои на GPU (максимально)
            "-ot ${pkgs.lib.escapeShellArg "blk\\.(1[0-9]|2[0-9]|3[0-9])\\.ffn_.*_exps\\.=CPU"}" # MoE-эксперты слоёв 10-39 оставить в RAM
            "--lazy-mode auto"                                                                # Ленивая загрузка (auto)
            "--load-mode none"                                                                # Режим загрузки
            "-fa on"                                                                          # Flash Attention
            "-c 32768"                                                                        # Размер контекста (токены)
            "-ctk q8_0 -ctv q8_0"                                                             # Квантование KV-кэша (K/V)
            "--no-reasoning-preserve"                                                         # Не сохранять reasoning-блоки
            "--host 127.0.0.1 --port 8080"                                                    # Слушать локально на порту 8080
            "--jinja"                                                                         # Включить Jinja-шаблоны чата
          ];
          Restart = "on-failure";                                                             # Перезапускать при падении
          RestartSec = 10;                                                                    # Пауза перед перезапуском (сек)
          StandardOutput = "journal";                                                         # Логи stdout в journald
          StandardError = "journal";                                                          # Логи stderr в journald
        };
      };
    };

    tmpfiles.rules = nanbeigeDesktop ++ qwenDesktop;                                          # Установить .desktop ярлыки в меню
  };
}
