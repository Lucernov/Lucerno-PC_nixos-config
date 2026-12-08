# pkgs/pkg_gearmulator.nix
#
# Плагины от dsp56300/gearmulator (CLAP-формат, один репозиторий):
#   • je8086  — Roland JP-8000
#   • ostirus — Access Virus TI
#
# Оба пакета — один хелпер mkGearmulator, отличаются только product name
# (в имени .clap), hash и метаданными.
#
# ⚠️ ВАЖНО про pkgupdate:
#   Порядок в update-all-pkgs.sh — je8086 → ostirus, потому что
#   `nix-update` ищет ПЕРВОЕ вхождение `version = "..."` в файле.
#   При обратном порядке `nix-update ostirus` обновит je8086.
#   (Для ручного запуска: `nix-update je8086 --flake` всегда первым.)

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

let
  mkGearmulator = { pname, version, product, hash, description, homepage }:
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
    });
in
{
  je8086 = mkGearmulator {
    pname = "je8086";
    version = "2.2.30";
    product = "JE8086";
    hash = "sha256-ohLcoRYPHWlAvBAoKMS5KztdQ6I7pt/8Qw886u2mrzw=";
    description = "JE8086 – Roland JP-8000 emulation (CLAP)";
    homepage = "https://theusualsuspects.io/downloads/je8086";
  };

  ostirus = mkGearmulator {
    pname = "ostirus";
    version = "2.2.30";
    product = "OsTIrus";
    hash = "sha256-JUNVVMyggP3akBWuwr0EG51NiI6XKn29cfMVYTpwE44=";
    description = "OsTIrus – Access Virus TI emulation in CLAP format";
    homepage = "https://theusualsuspects.io/downloads/ostirus";
  };
}
