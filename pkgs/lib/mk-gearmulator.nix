# pkgs/lib/mk-gearmulator.nix
#
# Хелпер для плагинов dsp56300/gearmulator (je8086, ostirus).
# Один репозиторий, одинаковые зависимости, отличаются product name.
#
# Хелпер НЕ предназначен для прямого использования — только через
# pkg_je8086.nix / pkg_ostirus.nix. Это нужно, чтобы `nix-update`
# (который ищет version = "..." в файле пакета) не путался: у каждого
# пакета — свой файл с единственной version.

{ lib
, stdenv
, fetchurl
, unzip
, autoPatchelfHook
, alsa-lib
, freetype
, curl
, libGL
, glib
, gtk3
, libxkbcommon
, libX11
, libXext
, libXrender
, libXcursor
, libXfixes
, libXi
, libXrandr
, libxcb
, xcbutil
, xcbutilcursor
}:
{ pname, version, product, hash, description, homepage }:
stdenv.mkDerivation (finalAttrs: {
  inherit pname version;

  src = fetchurl {
    url = "https://github.com/dsp56300/gearmulator/releases/download/${finalAttrs.version}/TheUsualSuspects-${product}-CLAP-${finalAttrs.version}-Linux_x86_64.zip";
    inherit hash;
  };

  nativeBuildInputs = [ unzip autoPatchelfHook ];

  buildInputs = [
    alsa-lib
    freetype
    curl
    libGL
    glib
    gtk3
    libxkbcommon
    libX11
    libXext
    libXrender
    libXcursor
    libXfixes
    libXi
    libXrandr
    libxcb
    xcbutil
    xcbutilcursor
    stdenv.cc.cc.lib
  ];

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/clap
    cp usr/local/lib/clap/${product}.clap $out/lib/clap/
    runHook postInstall
  '';

  meta = with lib; {
    inherit description homepage;
    license = licenses.unfree;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
    maintainers = [ ];
  };
})
