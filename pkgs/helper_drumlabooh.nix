# pkgs/helper_drumlabooh.nix
#
# Хелпер для Drumlabooh (single-channel + multi-channel). Один репозиторий,
# одинаковые зависимости, отличаются именем архива.
#
# Хелпер НЕ предназначен для прямого использования — только через
# pkg_drumlabooh.nix / pkg_drumlabooh-multi.nix. Это нужно, чтобы
# `nix-update` не путался (см. helper_gearmulator.nix).
#
# archiveBase — имя и архива (<base>.zip), и распакованной папки <base>.
# Например "drumlabooh.lv2" → "drumlabooh.lv2.zip" (URL) и "drumlabooh.lv2" (cp).

{ lib
, stdenv
, fetchurl
, unzip
, autoPatchelfHook
, fontconfig
, freetype
}:
{ pname, version, archiveBase, hash, description }:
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
})
