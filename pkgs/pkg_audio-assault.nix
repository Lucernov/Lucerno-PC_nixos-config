# pkgs/pkg_audio-assault.nix
#
# Плагины от Audio Assault (VST3 + LV2):
#   • amp-locker  — гитарный усилитель
#   • drum-locker — проигрыватель барабанных сэмплов
#
# Оба — один хелпер mkAudioAssault, отличаются displayName (имя папки
# .vst3/.lv2), dataDir (папка с пресетами/сэмплами) и записью в versions.nix.
#
# Standalone НЕ устанавливается у обоих: падает с SEGV в JUCE
# (StandaloneFilterWindow) на Linux. VST3/LV2 в REAPER работают.
#
# Обновление версий — через versions.nix (update-all-pkgs.sh, HTML-парсинг).
# `nix-update` этих пакетов не касается, поэтому порядок в файле неважен.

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

let
  mkAudioAssault = { pname, displayName, dataDir, shareDir, version, url, hash, description, homepage }:
    stdenv.mkDerivation (_finalAttrs: {
      inherit pname version;

      src = fetchurl { inherit url hash; };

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

        # VST3
        mkdir -p $out/lib/vst3
        cp -r "${displayName}.vst3" $out/lib/vst3/

        # LV2
        mkdir -p $out/lib/lv2
        cp -r "${displayName}.lv2" $out/lib/lv2/

        # Данные (пресеты, импульсы)
        mkdir -p $out/share/${shareDir}
        cp -r ${dataDir}/* $out/share/${shareDir}/

        # Standalone НЕ копируем — падает при старте из-за бага JUCE.
        # VST3/LV2 в REAPER работают нормально.

        runHook postInstall
      '';

      meta = with lib; {
        inherit description homepage;
        license = licenses.unfree;
        platforms = [ "x86_64-linux" ];
        sourceProvenance = [ sourceTypes.binaryNativeCode ];
      };
    });
in
{
  amp-locker = mkAudioAssault {
    pname = "amp-locker";
    displayName = "Amp Locker";
    dataDir = "AmpLockerData";
    shareDir = "amp-locker";
    inherit (versions.amp-locker) version url hash;
    description = "Guitar amp simulator by Audio Assault (VST3 + LV2)";
    homepage = "https://audioassault.mx/amplocker";
  };

  drum-locker = mkAudioAssault {
    pname = "drum-locker";
    displayName = "Drum Locker";
    dataDir = "DrumLockerData";
    shareDir = "drum-locker";
    inherit (versions.drum-locker) version url hash;
    description = "Drum sample library player by Audio Assault";
    homepage = "https://audioassault.mx/drumlocker";
  };
}
