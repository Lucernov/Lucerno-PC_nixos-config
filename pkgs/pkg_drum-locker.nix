{ lib
, stdenv
, fetchurl
, unzip
, autoPatchelfHook
, alsa-lib
, freetype
, curl
, versions
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "drum-locker";
  version = versions.drum-locker.version;

  src = fetchurl {
    inherit (versions.drum-locker) url hash;
  };

  nativeBuildInputs = [ unzip autoPatchelfHook ];

  buildInputs = [
    alsa-lib
    freetype
    curl
    stdenv.cc.cc.lib
  ];

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib/vst3
    cp -r "Drum Locker.vst3" $out/lib/vst3/

    mkdir -p $out/lib/lv2
    cp -r "Drum Locker.lv2" $out/lib/lv2/

    mkdir -p $out/share/drum-locker
    cp -r DrumLockerData/* $out/share/drum-locker/

    runHook postInstall
  '';

  meta = with lib; {
    description = "Drum sample library player by Audio Assault";
    homepage = "https://audioassault.mx/drumlocker";
    license = licenses.unfree;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
  };
})
