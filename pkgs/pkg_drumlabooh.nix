# pkgs/pkg_drumlabooh.nix
#
# Drumlabooh от psemiletov (LV2-формат, один репозиторий):
#   • drumlabooh       — single-channel
#   • drumlabooh-multi — multi-channel
#
# Оба — один хелпер mkDrumlabooh. Архивы называются <base>.zip,
# распакованная папка — <base>, где <base> = "drumlabooh.lv2" или
# "drumlabooh-multi.lv2".
#
# ⚠️ ВАЖНО про pkgupdate:
#   Порядок в update-all-pkgs.sh — drumlabooh → drumlabooh-multi, по той же
#   причине, что и в pkg_gearmulator.nix: `nix-update` ищет ПЕРВОЕ
#   `version = "..."`. При ручном запуске — drumlabooh первым.

{ lib
, stdenv
, fetchurl
, unzip
, autoPatchelfHook
, fontconfig
, freetype
}:

let
  # archiveBase — имя и архива, и распакованной папки. Например
  # "drumlabooh.lv2" → "drumlabooh.lv2.zip" (URL) и "drumlabooh.lv2" (cp).
  mkDrumlabooh = { pname, version, archiveBase, hash, description }:
    stdenv.mkDerivation (finalAttrs: {
      inherit pname version;

      src = fetchurl {
        url = "https://github.com/psemiletov/drumlabooh/releases/download/${finalAttrs.version}/${archiveBase}.zip";
        inherit hash;
      };

      nativeBuildInputs = [ unzip autoPatchelfHook ];

      buildInputs = [
        fontconfig
        freetype
        stdenv.cc.cc.lib
      ];

      sourceRoot = ".";

      unpackPhase = ''
        runHook preUnpack
        unzip $src
        runHook postUnpack
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p $out/lib/lv2
        cp -r ${archiveBase} $out/lib/lv2/
        runHook postInstall
      '';

      meta = with lib; {
        inherit description;
        homepage = "https://github.com/psemiletov/drumlabooh";
        license = licenses.gpl3Plus;
        platforms = [ "x86_64-linux" ];
      };
    });
in
{
  drumlabooh = mkDrumlabooh {
    pname = "drumlabooh";
    version = "14.2.0";
    archiveBase = "drumlabooh.lv2";
    hash = "sha256-oXjMNJ57IlzfWHa0s+h1qd/3lo/Ixw4LFg7uz6//MEU=";
    description = "Drumlabooh – drum sampler LV2 plugin (single-channel)";
  };

  drumlabooh-multi = mkDrumlabooh {
    pname = "drumlabooh-multi";
    version = "14.2.0";
    archiveBase = "drumlabooh-multi.lv2";
    hash = "sha256-UxlGOJ85I9CYE5l1chONAMLpSHllE0s+Zi4KkfmeGMc=";
    description = "Drumlabooh Multi – drum sampler LV2 plugin (multi-channel)";
  };
}
