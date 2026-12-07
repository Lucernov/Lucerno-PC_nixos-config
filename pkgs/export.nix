# pkgs/export.nix
# Публичный набор: `packages.x86_64-linux.*`.
#
# • Для чужих флейков (см. README) предназначены секции «ПЛАГИНЫ».
# • Секция «ВНУТРЕННИЕ» добавлена, чтобы ВСЕ деривации видели
#   `nix-update` и `audit-pkgs.sh` (pkgcheck). На чужие флейки это не влияет:
#   они забирают только то, что явно указали в `environment.systemPackages`.
#
# Все записи берутся из ОДНОГО системного инстанса (см. flake.nix),
# поэтому совпадают байт-в-байт с тем, что ставится через local-up.
#
# ВАЖНО: сюда попадают только деривации. `jackWrap` — функция, её не экспортируем.
{ pkgs }:
{
  # ===== ПЛАГИНЫ — инструменты =====
  amp-locker              = pkgs.lucerno-packages.amp-locker;
  drum-locker             = pkgs.lucerno-packages.drum-locker;
  drumlabooh              = pkgs.lucerno-packages.drumlabooh;
  drumlabooh-multi        = pkgs.lucerno-packages.drumlabooh-multi;
  je8086                  = pkgs.lucerno-packages.je8086;
  mtpdk                   = pkgs.lucerno-packages.mtpdk;
  music-pattern-generator = pkgs.lucerno-packages.music-pattern-generator;
  numa-player             = pkgs.lucerno-packages.numa-player;
  orchestools             = pkgs.lucerno-packages.orchestools;
  ostirus                 = pkgs.lucerno-packages.ostirus;
  ot-piano-s              = pkgs.lucerno-packages.ot-piano-s;
  sforzando               = pkgs.lucerno-packages.sforzando;
  shortcircuit-xt         = pkgs.lucerno-packages.shortcircuit-xt;
  tal-vocoder-2           = pkgs.lucerno-packages.tal-vocoder-2;

  # ===== ПЛАГИНЫ — эффекты =====
  air-g-plugins = pkgs.lucerno-packages.air-g-plugins;
  lostSamplers  = pkgs.lucerno-packages.lostSamplers;
  lostTapes     = pkgs.lucerno-packages.lostTapes;
  lostVinyls    = pkgs.lucerno-packages.lostVinyls;
  pitchnet      = pkgs.lucerno-packages.pitchnet;
  relic-clap    = pkgs.lucerno-packages.relic-clap;
  satordist2    = pkgs.lucerno-packages.satordist2;
  tape-echo-2   = pkgs.lucerno-packages.tape-echo-2;
  tdr-nova      = pkgs.lucerno-packages.tdr-nova;

  # ===== ВНУТРЕННИЕ (добавлены для nix-update / pkgcheck) =====
  triplecheese       = pkgs.lucerno-packages.triplecheese;
  kate-agent-rust    = pkgs.lucerno-packages.kate-agent-rust;
  apple-fonts-lite   = pkgs.lucerno-packages.apple-fonts-lite;
  noita-save-manager = pkgs.lucerno-packages.noita-save-manager;
  krita-ai-diffusion = pkgs.lucerno-packages.krita-ai-diffusion;
  krita-vision-tools = pkgs.lucerno-packages.krita-vision-tools;
  mulhacen-clap     = pkgs.lucerno-packages.mulhacen-clap;
}
