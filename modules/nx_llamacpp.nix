# modules/nx_llamacpp.nix
#
# llama-server для Qwen4-35B-A3B (IQ3_XXS + engram на NVMe).
# MoE-эксперты слоёв 10–39 выгружены в RAM, attention на GPU.
# Запускается вручную (wantedBy = []), как и ollama — VRAM 8 GB делят с Ollama-моделями.

{ pkgs, pkgs-unstable, ... }:

let
  modelDir = "/mnt/ai/Qwen4-35B-A3B-GGUF";
in
{
  systemd.user.services.llamacpp = {
    description = "llama-server — Qwen4 35B MoE (8GB VRAM + RAM)";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ ];  # запускать вручную: systemctl --user start llamacpp

    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs-unstable.llama-cpp-cuda}/bin/llama-server " + builtins.concatStringsSep " " [
        "-m ${modelDir}/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf"
        "--ple ${modelDir}/engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file"
        "--alias qwen4-35b-a3b"
        "-ngl 99"
        "-ot ${pkgs.lib.escapeShellArg "blk\\.(1[0-9]|2[0-9]|3[0-9])\\.ffn_.*_exps\\.=CPU"}"
        "--lazy-mode auto"
        "--load-mode none"
        "-fa on"
        "-c 32768"
        "-ctk q8_0 -ctv q8_0"
        "--no-reasoning-preserve"
        "--host 127.0.0.1 --port 8080"
        "--jinja"
      ];
      Restart = "on-failure";
      RestartSec = 10;
      StandardOutput = "journal";
      StandardError = "journal";
    };
  };
}
