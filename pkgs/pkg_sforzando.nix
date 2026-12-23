{ lib
, stdenv
, fetchurl
, autoPatchelfHook
, alsa-lib
, freetype
, libX11
, libXext
, libxcb
, libGL
, unzip
, dpkg
, makeWrapper
, glib
, cairo
, pango
, fontconfig
, curl
, libxkbcommon
, libpulseaudio
, gtk3
, gtkmm3
, glibmm_2_4                                                      # было glibmm — алиас удалён в 26.11 (нужен ABI 2.4, его тянет gtkmm3)
, libsigcxx_2_0                                                   # было libsigcxx — переименован по ABI
, libxcb-util
, versions
, zenity  # Утилита для графических диалогов (GTK). Требуется Sforzando для выбора папки Aria Engine при первом запуске
}:

stdenv.mkDerivation (_finalAttrs: {
  pname = "sforzando";
  version = versions.sforzando.version;

  src = fetchurl {
    inherit (versions.sforzando) url hash;
  };

  nativeBuildInputs = [ unzip dpkg autoPatchelfHook makeWrapper ];

  buildInputs = [
    alsa-lib
    freetype
    libX11
    libXext
    libxcb
    libGL
    stdenv.cc.cc.lib
    glib
    cairo
    pango
    fontconfig
    curl
    libxcb-util
    libxkbcommon
    libpulseaudio
    gtk3
    gtkmm3
    glibmm_2_4                                                        # GTKmm3 → glibmm-2.4 (2.66.x), НЕ 2.68
    libsigcxx_2_0                                                     # glibmm-2.4 → libsigc++-2.0
  ];

  # Собирать нечего: пакет — это готовые бинарники из .deb.
  # Явно отключаем фазы, чтобы stdenv не искал Makefile/configure вхолостую.
  dontBuild = true;
  dontConfigure = true;

  unpackPhase = ''
    runHook preUnpack
    unzip $src
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    # Ищем единственную папку LINUX_plogue-sforzando_*. Если их 0 или >1 — структура архива изменилась, и надо посмотреть глазами, что там
    # maxdepth 2 — потому что верхний уровень может быть обёрнут в ещё одну папку при смене упаковки у Plogue
    mapfile -t CANDIDATES < <(find . -maxdepth 2 -type d -name 'LINUX_plogue-sforzando_*')

    if [ "''${#CANDIDATES[@]}" -ne 1 ]; then
      echo "ERROR: ожидалась ровно одна папка LINUX_plogue-sforzando_*, найдено ''${#CANDIDATES[@]}:"
      printf '  %s\n' "''${CANDIDATES[@]}"
      echo "Содержимое $PWD:"
      ls -la
      exit 1
    fi

    cd "''${CANDIDATES[0]}"

    # Распаковываем .deb. nullglob — чтобы при отсутствии .deb цикл не выполнялся, а $deb не стал литералом '*.deb'. Явная проверка на пустоту — чтобы не собрать тихо битый пакет с пустым extracted/
    shopt -s nullglob
    DEBS=(*.deb)
    if [ "''${#DEBS[@]}" -eq 0 ]; then
      echo "ERROR: не найдено ни одного .deb в $PWD"
      echo "Содержимое:"
      ls -la
      exit 1
    fi

    mkdir -p extracted
    for deb in "''${DEBS[@]}"; do
      dpkg-deb -x "$deb" extracted
    done

    # Копируем все ресурсы в share
    mkdir -p $out/share/plogue-sforzando
    cp -r extracted/opt/Plogue/* $out/share/plogue-sforzando/

    # Копируем VST3. Раньше стояло `|| true` — если Plogue уберёт VST3
    # из .deb, пакет собирался с пустым $out/lib/vst3/ и никто не замечал.
    #
    # ВАЖНО: проверяем НЕ `compgen -G` — это bashism, недоступный в
    # build-песочнице (ошибка "compgen: command not found"). Используем
    # POSIX-совместимый `find | wc -l`, работает в любом окружении.
    mkdir -p $out/lib/vst3
    cp -r extracted/usr/lib/vst3/* $out/lib/vst3/ 2>/dev/null || true
    vst3_count=$(find "$out/lib/vst3" -mindepth 1 -maxdepth 1 | wc -l)
    if [ "$vst3_count" -eq 0 ]; then
      echo "ERROR: в .deb нет VST3 (extracted/usr/lib/vst3/ пуст) — сломался апстрим"
      echo "Содержимое extracted/usr/lib/vst3/:"
      ls -la extracted/usr/lib/vst3/ 2>/dev/null || echo "  (нет папки)"
      exit 1
    fi

    # Копируем CLAP. Та же логика: find вместо compgen.
    mkdir -p $out/lib/clap
    cp -r extracted/usr/lib/clap/* $out/lib/clap/ 2>/dev/null || true
    clap_count=$(find "$out/lib/clap" -mindepth 1 -maxdepth 1 | wc -l)
    if [ "$clap_count" -eq 0 ]; then
      echo "ERROR: в .deb нет CLAP (extracted/usr/lib/clap/ пуст) — сломался апстрим"
      echo "Содержимое extracted/usr/lib/clap/:"
      ls -la extracted/usr/lib/clap/ 2>/dev/null || echo "  (нет папки)"
      exit 1
    fi

    # Создаём обёртку для исполняемого файла с добавлением PATH для zenity
    mkdir -p $out/bin
    makeWrapper $out/share/plogue-sforzando/sforzando/sforzando $out/bin/sforzando \
      --set QT_QPA_PLATFORM xcb \
      --set GDK_BACKEND x11 \
      --prefix PATH : ${lib.makeBinPath [ zenity ]} \
      --run 'export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"' \
      --chdir $out/share/plogue-sforzando/sforzando

    # Копируем .desktop, иконки, документацию. Здесь `|| true` оставлен
    # намеренно: .desktop/иконки — не критичны для работы (standalone
    # запускается и без меню), а документация — тем более.
    mkdir -p $out/share
    cp -r extracted/usr/share/applications $out/share/ 2>/dev/null || true
    cp -r extracted/usr/share/icons $out/share/ 2>/dev/null || true
    cp -r extracted/usr/share/doc $out/share/ 2>/dev/null || true

    # Приводим .desktop к стандартам KDE
    if [ -f $out/share/applications/plogue-sforzando.desktop ]; then
      # Exec — путь /opt/Plogue/... → sforzando (резолвится через PATH)
      sed -i 's|Exec=/opt/Plogue/sforzando/sforzando|Exec=sforzando|g' \
        $out/share/applications/plogue-sforzando.desktop

      # Categories — иначе KDE кладёт в «Прочее»
      if grep -q '^Categories=' $out/share/applications/plogue-sforzando.desktop; then
        sed -i 's|^Categories=.*|Categories=AudioVideo;Audio;Music;|' \
          $out/share/applications/plogue-sforzando.desktop
      else
        echo 'Categories=AudioVideo;Audio;Music;' >> \
          $out/share/applications/plogue-sforzando.desktop
      fi

      # Icon — на всякий случай на имя без пути
      if grep -q '^Icon=' $out/share/applications/plogue-sforzando.desktop; then
        sed -i 's|^Icon=.*|Icon=plogue-sforzando|' \
          $out/share/applications/plogue-sforzando.desktop
      else
        echo 'Icon=plogue-sforzando' >> \
          $out/share/applications/plogue-sforzando.desktop
      fi
    fi

    # Симлинк для иконки в pixmaps (ищем любой формат — png/svg)
    mkdir -p $out/share/pixmaps
    ICON=$(find $out/share/icons -type f -name 'plogue-sforzando.*' 2>/dev/null | head -1)
    if [ -n "$ICON" ]; then
      ln -sf "$ICON" $out/share/pixmaps/plogue-sforzando.png
    fi

    runHook postInstall
  '';

  meta = with lib; {
    description = "Free SFZ 2.0 compliant sample player by Plogue";
    homepage = "https://www.plogue.com/products/sforzando.html";
    license = licenses.unfree;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
    maintainers = [ ];
  };
})
