# pkgs/pkg_music-pattern-generator.nix
#
# Music Pattern Generator — визуальный MIDI-секвенсор на NW.js.
# Распространяется как .deb (Architecture: all).
#
# Особенности:
#   - Распаковываем через dpkg-deb, патчим ELF-бинарники autoPatchelfHook.
#   - Обёртка mpg запускает NW.js с правильным LD_LIBRARY_PATH и chdir.
#   - libudev.so.0 — симлинк, потому что NW.js/Chromium ищет именно эту
#     устаревшую версию, а в systemd её давно нет.
#   - Иконка кладётся и в hicolor/512x512/apps/ (для KDE), и в pixmaps/
#     (fallback для старых DE).
#   - Categories=AudioVideo;Audio;Music; — иначе KDE кладёт в «Служебные».
#   - .desktop и icon ОБЯЗАТЕЛЬНЫ: раньше `if [ -f ... ]` тихо
#     пропускал их копирование, и приложение не появлялось в меню.

{ lib
, stdenv
, fetchurl
, dpkg
, autoPatchelfHook
, makeWrapper
, alsa-lib
, libX11
, libXext
, libxcb
, libXcomposite
, libXdamage
, libXfixes
, libXrandr
, libXcursor
, libXi
, libXrender
, libXtst
, libXScrnSaver
, libxshmfence
, gtk3
, glib
, nss
, nspr
, cups
, dbus
, expat
, fontconfig
, freetype
, libdrm
, mesa
, libGL
, libgbm
, libcap
, libnotify
, gdk-pixbuf
, pango
, cairo
, atk
, at-spi2-atk
, at-spi2-core
, libxkbcommon
, libpulseaudio
, systemd
, ffmpeg
, libuuid
, sqlite
, udev
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "music-pattern-generator";
  version = "2.2.0";

  src = fetchurl {
    # Версия в URL и в имени файла отличается:
    #   тег:        v2.2.0
    #   имя файла:  mpg_2_2_installer_lin.deb
    # Для nix-update это не проблема, так как он ищет версию по паттерну
    # v${version}, а остальное вычисляется через builtins.replaceStrings.
    url = "https://github.com/hisschemoller/music-pattern-generator/releases/download/v${finalAttrs.version}/mpg_${builtins.replaceStrings ["."] ["_"] (lib.removeSuffix ".0" finalAttrs.version)}_installer_lin.deb";
    hash = "sha256-L83MCo1TqSbt+4MwRXWCVgegpuYEYNLrjrJnzPMwLwE=";
  };

  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper ];

  buildInputs = [
    alsa-lib
    libX11
    libXext
    libxcb
    libXcomposite
    libXdamage
    libXfixes
    libXrandr
    libXcursor
    libXi
    libXrender
    libXtst
    libXScrnSaver
    libxshmfence
    gtk3
    glib
    nss
    nspr
    cups
    dbus
    expat
    fontconfig
    freetype
    libdrm
    mesa
    libGL
    libgbm
    libcap
    libnotify
    gdk-pixbuf
    pango
    cairo
    atk
    at-spi2-atk
    at-spi2-core
    libxkbcommon
    libpulseaudio
    systemd
    ffmpeg
    libuuid
    sqlite
    udev
    stdenv.cc.cc.lib
  ];

  # .deb — это ar-архив, распаковываем через dpkg-deb
  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x $src .
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/music-pattern-generator
    cp -r opt/music-pattern-generator/. $out/opt/music-pattern-generator/

    # Симлинк для libudev.so.0 (NW.js/Chromium ищет именно эту старую версию)
    ln -sf ${lib.getLib systemd}/lib/libudev.so $out/opt/music-pattern-generator/libudev.so.0

    # .desktop-файл — ОБЯЗАТЕЛЕН. Раньше `if [ -f ...]` тихо пропускал
    # копирование, и приложение не появлялось в меню KDE. Проверяем оба
    # возможных места (usr/ или opt/) и падаем явно, если нет ни одного.
    mkdir -p $out/share/applications
    if [ -f usr/share/applications/music-pattern-generator.desktop ]; then
      cp usr/share/applications/music-pattern-generator.desktop $out/share/applications/
    elif [ -f opt/music-pattern-generator/music-pattern-generator.desktop ]; then
      cp opt/music-pattern-generator/music-pattern-generator.desktop $out/share/applications/
    else
      echo "ERROR: .desktop не найден ни в usr/share/applications/, ни в opt/music-pattern-generator/"
      echo "Содержимое usr/share/applications/:"
      ls -la usr/share/applications/ 2>/dev/null || echo "  (нет папки)"
      echo "Содержимое opt/music-pattern-generator/:"
      ls -la opt/music-pattern-generator/ 2>/dev/null || echo "  (нет папки)"
      exit 1
    fi

    # Иконка — ОБЯЗАТЕЛЬНА. Если её нет, KDE покажет «битую» иконку
    # (или дефолтную), и это выглядит как сломанный пакет.
    if [ -f opt/music-pattern-generator/img/icon.png ]; then
      mkdir -p $out/share/icons/hicolor/512x512/apps
      cp opt/music-pattern-generator/img/icon.png \
        $out/share/icons/hicolor/512x512/apps/music-pattern-generator.png

      mkdir -p $out/share/pixmaps
      cp opt/music-pattern-generator/img/icon.png \
        $out/share/pixmaps/music-pattern-generator.png
    else
      echo "ERROR: иконка opt/music-pattern-generator/img/icon.png не найдена"
      echo "Содержимое opt/music-pattern-generator/img/:"
      ls -la opt/music-pattern-generator/img/ 2>/dev/null || echo "  (нет папки)"
      exit 1
    fi

    # Исправляем .desktop: путь /opt/... → mpg, иконка, категория.
    # Файл гарантированно лежит в $out/share/applications/ (проверено выше),
    # поэтому `if [ -f ...]` больше не нужен.
    sed -i \
      -e 's|^Exec=.*|Exec=mpg %U|' \
      -e 's|^Icon=.*|Icon=music-pattern-generator|' \
      $out/share/applications/music-pattern-generator.desktop

    # Categories — для KDE «Мультимедиа → Аудио и музыка»
    # Fallback на случай, если апстрим уберёт строку из .desktop
    if grep -q '^Categories=' $out/share/applications/music-pattern-generator.desktop; then
      sed -i 's|^Categories=.*|Categories=AudioVideo;Audio;Music;|' \
        $out/share/applications/music-pattern-generator.desktop
    else
      echo 'Categories=AudioVideo;Audio;Music;' >> \
        $out/share/applications/music-pattern-generator.desktop
    fi

    # Обёртка для запуска NW.js
    mkdir -p $out/bin
    makeWrapper $out/opt/music-pattern-generator/nw $out/bin/mpg \
      --chdir "$out/opt/music-pattern-generator" \
      --set GDK_BACKEND x11 \
      --set QT_QPA_PLATFORM xcb \
      --prefix LD_LIBRARY_PATH : "$out/opt/music-pattern-generator:$out/opt/music-pattern-generator/lib:${lib.makeLibraryPath [
        alsa-lib libX11 libXext libxcb libXcomposite libXdamage libXfixes
        libXrandr libXcursor libXi libXrender libXtst libXScrnSaver
        libxshmfence gtk3 glib nss nspr cups dbus expat fontconfig freetype
        libdrm mesa libGL libgbm libcap libnotify gdk-pixbuf pango cairo atk
        at-spi2-atk at-spi2-core libxkbcommon libpulseaudio systemd ffmpeg
        libuuid sqlite udev
        stdenv.cc.cc.lib
      ]}"

    runHook postInstall
  '';

  meta = with lib; {
    description = "Music Pattern Generator – MIDI rhythm pattern generator (NW.js)";
    homepage = "https://github.com/hisschemoller/music-pattern-generator";
    license = licenses.mit;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
    mainProgram = "mpg";
  };
})
