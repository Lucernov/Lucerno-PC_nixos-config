# pkgs/versions.nix
#
# Версии, URL и SHA256-хеши (SRI) внешних пакетов, устанавливаемых из готовых бинарников. Используется как pkg_*.nix (через аргумент `versions`),
# так и dotfiles/scripts/update-all-pkgs.sh (для автоматического обновления)
#
# Обновление: `pkgupdate` (dotfiles/scripts/update-all-pkgs.sh) или вручную — инструкции в комментариях к каждой секции
#
# Формат записи:
#   <имя> = {
#     version = "<версия>";
#     url     = "<URL>";
#     hash    = "sha256-<SRI>";       # см. `nix store prefetch-file --json`
#   };
{

  reaper = {
    enablePerformanceMode = false; # ← ПЕРЕКЛЮЧАТЕЛЬ (поставить true, чтобы включить ||| false, чтобы отключить)
  };

  # ================================================================
  # 1. HTML-страницы вендоров (нет стабильного API)
  # ================================================================
  #
  # Версия и ссылка на архив парсятся регуляркой с HTML-страницы
  #
  # Обновление:
  #   • Автоматически: `pkgupdate` (HTML-парсинг, см. PACKAGES в скрипте)
  #   • Вручную: открыть страницу, найти текущую версию и ссылку на архив, сверить с записью ниже
  #
  # amp-locker   — https://audioassault.mx/downloadAudioAssault
  # drum-locker  — https://audioassault.mx/downloadAudioAssault
  # lostSamplers — https://superflydsp.com/index.php/lost-sampler-freeware/
  # lostVinyls   — https://superflydsp.com/index.php/lost-vinyls-freeware/
  # lostTapes    — https://superflydsp.com/index.php/lost-tapes-freeware/
  # ----------------------------------------------------------------
  amp-locker = {
    version = "1.6.2";
    url     = "https://audioassaultdownloads.s3.amazonaws.com/AmpLocker/AmpLocker109/AmpLockerLinux.zip";
    hash    = "sha256-DgzZZ4X/3eWdPAHVEUvcm4H3J+zurZF0xgdPi3Lh18w=";
  };

  drum-locker = {
    version = "1.0.3";
    url     = "https://audioassaultdownloads.s3.amazonaws.com/AmpLocker/AmpLocker109/DrumLockerLinux.zip";
    hash    = "sha256-YPf3ZCVPP4qgVPdj0t5odSQLK1KhnwzrPuJIHF90tL0=";
  };

  lostSamplers = {
    version = "1.1.5";
    url     = "https://superflydsp.com/wp-content/uploads/2023/04/LostSamplers_1.1.5_Linux.zip";
    hash    = "sha256-dvHrEaDT9pLZMPPFv98/J2eAHSRWJS4F4d7a+gnVzoo=";
  };

  lostVinyls = {
    version = "1.3.0";
    url     = "https://superflydsp.com/wp-content/uploads/2023/04/Lost-vinyls_v1.3.0_Linux.zip";
    hash    = "sha256-QT3WIh2wBiD6xnKINWvsV/jn7rA1GN/jj/B1OqFBwzs=";
  };

  lostTapes = {
    version = "1.0";
    url     = "https://superflydsp.com/wp-content/uploads/2022/05/LostTapes_Linux.zip";
    hash    = "sha256-c/LJcmJzS0cxB9uZTskfnkh/AM69qHmQh2wHum7yqbU=";
  };

  # ================================================================
  # 2. AUR / API вендора / S3 / собственные релизы вендора
  # ================================================================
  #
  # Версия берётся из AUR-API или API вендора. URL — либо готовый (у вендора), либо по шаблону с подстановкой версии
  #
  # Обновление:
  #   • Автоматически: `pkgupdate` (AUR RPC или vendor API)
  #   • Вручную:
  #       mtpdk         — https://www.powerdrumkit.com/linux.php
  #                       (API: /API_linux_AUR.php?product=mtpdk2_free)
  #       numa-player   — https://aur.archlinux.org/packages/numaplayer
  #       sforzando     — https://aur.archlinux.org/packages/plogue-sforzando
  #       tal-vocoder-2 — https://aur.archlinux.org/packages/tal-vocoder-clap-bin
  # ----------------------------------------------------------------
  mtpdk = {
    version = "2.1.5.3";
    url     = "https://cdn1.resources.manda-audio.com/DOWNLOADS/products/mtpdk2_free/2.1.5/MTPDK-2.1.5.3-VST3-64bit-Linux-FULL.zip";
    hash    = "sha256-0D8C2Yl/bchyE5Vx0XWZ9ZxP5U1H+tIXj5837xCyZFY=";
  };

  numa-player = {
    version = "2.2.5";
    url     = "https://www.studiologic-music.com/api/get-files/NumaPlayer_2.2.5.deb";
    hash    = "sha256-KpAFE7lFkhO0gZ6UKW1jqqnAC/mlJsk9uruEoqj9Yww=";
  };

  sforzando = {
    version = "1.982";
    url     = "https://sforzando.s3.us-east-1.amazonaws.com/LINUX_plogue-sforzando_1.982_x86_64.zip";
    hash    = "sha256-7ms1T9N1/50M4wgZaD9E07cSof5P9Tx35E3wNtqCqQA=";
  };

  tal-vocoder-2 = {
    version = "3.0.3";
    url     = "https://tal-software.com/downloads/plugins/TAL-Vocoder-2_64_linux.zip";
    hash    = "sha256-vOSpQqN8DEK4f5vISeQnZBpxhW3AaW1+/0ImajeoPsY=";
  };

  # ================================================================
  # 3. Локальные ассеты (свои бинарники в GitHub Releases репозитория)
  # ================================================================
  #
  # НЕ обновляются автоматически: архивы лежат в GitHub Releases этого репозитория (https://github.com/Lucernov/Lucerno-PC_nixos-config/releases)
  #
  # Порядок действий при новой версии:
  #   1. Загрузить архив в GitHub Releases (обновить тег personal-assets-<N> или создать новый)
  #   2. Пересчитать SRI-хеш:
  #        nix store prefetch-file --json <url> | jq -r .hash
  #   3. Обновить version/url/hash здесь (для mulhacen — ещё и factoryUrl/factoryHash). Для пакетов без url/hash в этом
  #      файле (air-g-plugins, orchestools, ot-piano-s) — URL и хеш правятся в соответствующем pkg_*.nix, здесь только version
  #   4. nix build .#lucerno-packages.<имя>
  #   5. local-up → sync
  #
  # mulhacen-clap — Mulhacen-<ver>.clap.xz + Mulhacen-<ver>-factory.tar.xz
  #                 (подробная процедура — в шапке pkg_mulhacen-clap.nix)
  # air-g-plugins — Air-G-Plugins-Collection.tar.zst
  # orchestools   — ORCHESTOOLS-{BRASS,PERC,STRINGS,WINDS}-<ver>.tar.xz (4 шт.)
  # ot-piano-s    — OT_P1ANO_S.so.xz
  # ----------------------------------------------------------------
  mulhacen-clap = {
    version     = "0.15.0";
    url         = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/personal-assets-1.0/Mulhacen-0.15.0.clap.xz";
    hash        = "sha256-/DOVCsGNXW3dsPiUXFkNY0MtlHhoildGGZVWOBcV4uA=";
    factoryUrl  = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/personal-assets-1.0/Mulhacen-0.15.0-factory.tar.xz";
    factoryHash = "sha256-/0puIbYON4R1PX/TAu/B7BTws5pprNJWlL9RgeYVKso=";
  };

  air-g-plugins = {
    version = "1.0";
  };

  orchestools = {
    version = "1.0";
  };

  ot-piano-s = {
    version = "1.0";
  };
}
