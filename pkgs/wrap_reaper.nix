# pkgs/wrap_reaper.nix
#
# Обёртка для REAPER, которая:
#   1. Переключает CPU governor в performance на время работы (если enablePerformanceMode = true).
#   2. Ограничивает процесс ядрами 2-11 (только P-ядра i5-13400F).
#   3. Возвращает governor в powersave после выхода (если enablePerformanceMode = true).
#   4. Подкидывает актуальные библиотеки Python из Nix Store для ReaScript.
#
# Переключатель производительности теперь управляется через pkgs/versions.nix

{ symlinkJoin
, writeShellApplication
, reaper
, linuxPackages_zen
, util-linux
, coreutils
, versions
}:

let
  cpupower = linuxPackages_zen.cpupower;

  # Берем значение из versions.nix. Если его нет, по умолчанию true.
  enablePerformanceMode = versions.reaper.enablePerformanceMode or true;

  governorScript = if enablePerformanceMode then ''
    cleanup() {
      local exit_code=$?
      /run/wrappers/bin/sudo ${cpupower}/bin/cpupower frequency-set -g powersave >/dev/null 2>&1 || true
      exit "$exit_code"
    }

    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP

    /run/wrappers/bin/sudo ${cpupower}/bin/cpupower frequency-set -g performance >/dev/null 2>&1 || true
  '' else ''
    # Переключение CPU governor отключено (enablePerformanceMode = false в versions.nix)
    cleanup() {
      local exit_code=$?
      exit "$exit_code"
    }

    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
  '';

  reaper-wrapper = writeShellApplication {
    name = "reaper";
    runtimeInputs = [
      util-linux
      coreutils
    ];
    text = ''
      export GDK_BACKEND=x11
      export WINEPREFIX="''${WINEPREFIX:-/mnt/music/MUSIC-WINE/yabridge}"

      SELF_DIR="$(cd "$(dirname "''${BASH_SOURCE[0]}")" && pwd)"

      ${governorScript}

      # CPU 0-1 пропуск (IRQ + системный поток P-ядра 0)
      # CPU 12-15 пропуск (E-ядра)
      taskset -c 2-11 "$SELF_DIR/.reaper-unwrapped" "$@"
    '';
  };
in
symlinkJoin {
  name = "reaper-wrapped";
  paths = [ reaper ];
  postBuild = ''
    mv $out/bin/reaper $out/bin/.reaper-unwrapped
    cp ${reaper-wrapper}/bin/reaper $out/bin/reaper
  '';
}
