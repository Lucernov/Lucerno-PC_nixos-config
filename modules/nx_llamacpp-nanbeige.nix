# modules/nx_llamacpp_nanbeige.nix
#
# llama-server для Nanbeige4.3-3B (Q8_0).

{ pkgs-unstable, ... }:

let
  modelDir = "/mnt/ai/Nanbeige4.3-3B-GGUF";
in
{
  systemd.user.services.llamacpp-nanbeige = {
    description = "llama-server — Nanbeige 4.3 3B Q8_0 (20K ctx, 100% GPU)";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ ];  # запускать вручную: systemctl --user start llamacpp-nanbeige

    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs-unstable.llama-cpp-cuda}/bin/llama-server " + builtins.concatStringsSep " " [
        "-m ${modelDir}/Nanbeige4.3-3B-Q8_0.gguf"
        "--alias nanbeige-3b"
        "-ngl 99"
        "-fa on"
        "-c 20480"
        "-ctk q8_0 -ctv q8_0"
        "-np 1"
        "--host 127.0.0.1 --port 8082"
        "--jinja"
      ];
      Restart = "on-failure";
      RestartSec = 10;
      StandardOutput = "journal";
      StandardError = "journal";
    };
  };
}
