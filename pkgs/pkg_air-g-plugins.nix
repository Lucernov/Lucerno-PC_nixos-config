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
, zstd
, versions
}:

stdenv.mkDerivation (_finalAttrs: {
  pname = "air-g-plugins";
  version = versions.air-g-plugins.version;

  # Архив берётся из GitHub Releases
  src = fetchurl {
    url = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/air-g-1.0/Air-G-Plugins-Collection.tar.zst";
    hash = "sha256-4ZI017GwKY6O91m4U0HBUfGf8OMAiEZWJ8HBS6cPioc=";
  };

  nativeBuildInputs = [ autoPatchelfHook zstd ];

  buildInputs = [
    alsa-lib
    freetype
    libX11
    libXext
    libxcb
    libGL
    stdenv.cc.cc.lib
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/vst3
    cp -r ./*.vst3 $out/lib/vst3/

    # Fail-safe: коллекция Air-G по состоянию на 1.0 содержит 25 .vst3.
    # `cp -r ./*.vst3` работает при наличии хотя бы одного файла, поэтому
    # при повреждённом/неполном архиве (например, распаковка сломалась и
    # извлёкся 1 файл) пакет «успешно» соберётся с частичным набором.
    # Порог 20 оставляет запас на случай, если апстрим уберёт пару
    # плагинов, но ловит драматическое усыхание коллекции.
    # При намеренном изменении состава — обновить порог здесь.
    count=$(find "$out/lib/vst3" -maxdepth 1 -type d -name "*.vst3" | wc -l)
    if [ "$count" -lt 20 ]; then
      echo "ERROR: ожидалось >=20 .vst3 в коллекции Air-G, найдено $count"
      echo "Содержимое $out/lib/vst3/:"
      ls -la "$out/lib/vst3/"
      exit 1
    fi

    runHook postInstall
  '';

  meta = with lib; {
    description = "Air-G Plugins Collection (VST3)";
    homepage = "https://ko-fi.com/airgaudio/shop/";
    license = licenses.unfree;
    platforms = [ "x86_64-linux" ];
  };
})
