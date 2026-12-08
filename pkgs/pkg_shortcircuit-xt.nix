# pkgs/pkg_shortcircuit-xt.nix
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

stdenv.mkDerivation (finalAttrs: {
  pname = "shortcircuit-xt";
  version = "2026-12-08-7f61928";

  src = fetchurl {
    url = "https://github.com/surge-synthesizer/shortcircuit-xt/releases/download/Nightly/shortcircuit-xt-linux-${finalAttrs.version}.zip";
    hash = "sha256-iRs8u/GGy1k2T2hDDXJwldsKr0I+pV1jCNQNPYK4V0s=";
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
    cp "shortcircuit-products/Shortcircuit XT.clap" $out/lib/clap/

    runHook postInstall
  '';

  meta = with lib; {
    description = "Shortcircuit XT – sample-based instrument (CLAP)";
    homepage = "https://github.com/surge-synthesizer/shortcircuit-xt";
    license = licenses.gpl3Only;
    platforms = [ "x86_64-linux" ];
    maintainers = [ ];
  };
})
