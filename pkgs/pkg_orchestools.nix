{ lib
, stdenv
, fetchurl
, xz
, autoPatchelfHook
, alsa-lib
, freetype
, libX11
, libXext
, libxcb
, libGL
, versions
}:

stdenv.mkDerivation (_finalAttrs: {
  pname = "orchestools";
  version = versions.orchestools.version;

  # Берём все 4 архива из GitHub Releases
  srcs = [
    (fetchurl {
      url = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/orchestools-1.0/ORCHESTOOLS-BRASS-1.0.1.tar.xz";
      hash = "sha256-8mbhpkr50nvIauLRok5J1ismLKUVtfBiZ0CTAFg/pxI=";
    })
    (fetchurl {
      url = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/orchestools-1.0/ORCHESTOOLS-PERC-1.0.1.tar.xz";
      hash = "sha256-DULO+9KEawYPyxmIRy0foQJbe+O+Ghn4keqAhagpdAk=";
    })
    (fetchurl {
      url = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/orchestools-1.0/ORCHESTOOLS-STRINGS-1.0.2.tar.xz";
      hash = "sha256-mOam9o7336YMrwbUoyZZAASZ8+QJZfxaDOP6q1jmZos=";
    })
    (fetchurl {
      url = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/orchestools-1.0/ORCHESTOOLS-WINDS-1.0.0.tar.xz";
      hash = "sha256-tEnQvbvB/sysKMTuIPUVbOGp9X8X4LU/o9zoYUJK0rI=";
    })
  ];

  nativeBuildInputs = [ xz autoPatchelfHook ];

  buildInputs = [
    alsa-lib
    freetype
    libX11
    libXext
    libxcb
    libGL
    stdenv.cc.cc.lib
  ];

  dontUnpack = true;

  installPhase = ''
    mkdir -p $out/lib/vst3

    for src in $srcs; do
      tmp=$(mktemp -d)
      tar -xf "$src" -C "$tmp"
      find "$tmp" -maxdepth 2 -type d -name "*.vst3" -exec cp -r {} $out/lib/vst3/ \;
      rm -rf "$tmp"
    done

    # Удаляем возможные мусорные папки (например, __MACOSX)
    rm -rf $out/lib/vst3/__MACOSX 2>/dev/null || true

    # Fail-safe: 4 архива (Brass/Perc/Strings/Winds) должны дать минимум
    # по одному .vst3 каждый. Раньше `find -exec` молча ничего не делал,
    # если в очередном архиве паттерн *.vst3 не совпал (апстрим переименовал
    # папку или изменил глубину вложенности), и пакет собирался с пустым
    # или частичным $out/lib/vst3/.
    count=$(find "$out/lib/vst3" -maxdepth 1 -type d -name "*.vst3" | wc -l)
    if [ "$count" -lt 4 ]; then
      echo "ERROR: ожидалось >=4 .vst3 (по одному из каждого архива), найдено $count"
      echo "Содержимое $out/lib/vst3/:"
      ls -la "$out/lib/vst3/"
      exit 1
    fi
  '';

  meta = with lib; {
    description = "Orchestools VST3 plugins (Brass, Perc, Strings, Winds)";
    homepage = "https://musictop69.wixsite.com/orchestools/orchestools-two";
    license = licenses.gpl3Only;
    platforms = [ "x86_64-linux" ];
  };
})
