# pkgs/default.nix
let
  versions = import ./versions.nix;

  # ================================================================
  #  ЕДИНАЯ ФУНКЦИЯ СБОРКИ ПАКЕТОВ
  #  Принимает инстанс pkgs (это может быть `final` из оверлея
  #  или уже вычисленный `pkgs` из конфигурации системы)
  # ================================================================
  buildPackages = pkgs: let
    lib = pkgs.lib;

    pkgsWithVersions = pkgs // {
      inherit versions;
      mkGearmulator = pkgs.callPackage ./helper_mk-gearmulator.nix { };
      mkDrumlabooh  = pkgs.callPackage ./helper_mk-drumlabooh.nix { };
    };

    dirContents = builtins.readDir ./.;

    pkgFileNames = builtins.attrNames (
      lib.filterAttrs (name: type:
        type == "regular" && builtins.match "pkg_.*\\.nix" name != null
      ) dirContents
    );

    fileToPkgName = file:
      builtins.head (builtins.match "pkg_(.*)\\.nix" file);

    # Стандартные атрибуты деривации. Используются как вторая линия
    # защиты: если isDeriv всё-таки не распознал реальную деривацию
    # (экзотическая обёртка, где .type потерян и .drvPath спрятан), то
    # attrNames вернёт эти служебные ключи. Их нельзя путать с именами
    # пакетов из attrset-возвращающих pkg_*.nix.
    derivationAttrs = [
      "override" "overrideDerivation" "overrideAttrs"
      "outPath" "drvPath" "outputName" "outputs" "out"
      "type" "meta" "passthru" "all"
      "name" "pname" "version" "system" "builder" "args" "env"
      "inputDerivation" "origBuilder" "origArgs"
      "unsafeDiscardStringContext"
    ];

    # Общий детектор для pkg_ и wrap_: у derivation ВСЕГДА есть drvPath
    # и outPath (гарантия Nix). lib.isDerivation оставляем третьим
    # признаком на случай экзотических обёрток — в некоторых версиях
    # nixpkgs он строже, чем проверка `.type == "derivation"`.
    isDeriv = r:
      (r ? drvPath) ||
      (r ? outPath) ||
      (lib.isDerivation r);

    processPkgFile = acc: file: let
      result = lib.callPackageWith pkgsWithVersions ./${file} { };

      # Ключи, которые этот файл добавит в acc:
      #   - derivation → один ключ из имени файла
      #   - attrset → все ключи, КРОМЕ служебных атрибутов деривации
      #   - что-то третье → throw
      newKeys =
        if isDeriv result then [ (fileToPkgName file) ]
        else if builtins.isAttrs result then
          builtins.filter (n: !builtins.elem n derivationAttrs)
            (builtins.attrNames result)
        else
          builtins.throw "pkgs/${file}: callPackage вернул не деривацию и не аттрибутный набор";

      # Пересечение с уже накопленными ключами — защита от тихой
      # перезаписи (например, если появится и pkg_audio-assault.nix,
      # и pkg_amp-locker.nix с ключом amp-locker).
      overlap = builtins.filter (n: builtins.hasAttr n acc) newKeys;
    in
      if overlap != [] then
        builtins.throw "pkgs/${file}: конфликт ключей [${builtins.concatStringsSep ", " overlap}] — уже определены в другом pkg_*.nix"
      else if isDeriv result then
        acc // { "${fileToPkgName file}" = result; }
      else
        acc // result;

    autoPkgs = builtins.foldl' processPkgFile { } pkgFileNames;

    # 2. АВТОМАТИЧЕСКОЕ ОБНАРУЖЕНИЕ ОБЁРТОК (только файлы `wrap_*.nix`)
    # Обёртки не попадают в `export` (nix-update их не увидит),
    # но доступны в системе как lucerno-packages.<имя>.
    wrapFileNames = builtins.attrNames (
      lib.filterAttrs (name: type:
        type == "regular" && builtins.match "wrap_.*\\.nix" name != null
      ) dirContents
    );

    fileToWrapName = file:
      builtins.head (builtins.match "wrap_(.*)\\.nix" file);

    processWrapFile = acc: file: let
      result = lib.callPackageWith pkgsWithVersions ./${file} { };
    in
      if isDeriv result then
        acc // { "${fileToWrapName file}" = result; }
      else
        builtins.throw "pkgs/${file}: wrap_* должен вернуть деривацию";

    internalWrappers = builtins.foldl' processWrapFile { } wrapFileNames;

    # 3. ПРОВЕРКА КОЛЛИЗИЙ ИМЁН
    # Защита от ситуации, когда есть и pkg_qmmp.nix, и wrap_qmmp.nix.
    # Если такое случится, сборка упадёт с понятной ошибкой, а не
    # молча перезапишет пакет обёрткой и сломает nix-update.
    collisions = builtins.filter
      (n: builtins.hasAttr n autoPkgs)
      (builtins.attrNames internalWrappers);

    # 4. ХЕЛПЕРЫ (не экспортируются, не являются деривациями)
    jackWrap = pkg: pkgs.symlinkJoin {
      name = "${lib.getName pkg}-pw-jack";
      paths = [ pkg ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        for b in $out/bin/*; do
          [ -f "$b" ] || continue
          wrapProgram "$b" --prefix LD_LIBRARY_PATH : "${pkgs.pipewire.jack}/lib"
        done
      '';
    };

  in {
    inherit jackWrap;

    # Если есть коллизии — падаем с ошибкой. Иначе собираем финальный аттрибут-сет.
    lucerno-packages =
      if collisions == [] then
        autoPkgs // internalWrappers
      else
        builtins.throw "pkgs/: конфликт имён [${builtins.concatStringsSep ", " collisions}]: одновременно существуют pkg_<name>.nix и wrap_<name>.nix";

    lucerno-internal = builtins.attrNames internalWrappers;
  };

in {
  # ================================================================
  #  БЛОК 1: ОВЕРЛЕЙ (для nixpkgs.overlays)
  # ================================================================
  overlay = final: prev: (buildPackages final);

  # ================================================================
  #  БЛОК 2: ЭКСПОРТ (для packages.x86_64-linux во flake.nix)
  # ================================================================
  export = pkgs: let
    lib = pkgs.lib;
    allPackages = pkgs.lucerno-packages;

    # Оставляем только деривации (исключаем функции типа `jackWrap`).
    # Используем тот же детектор drvPath/outPath, что и в buildPackages —
    # lib.isDerivation может дать false для экзотических обёрток.
    derivations = lib.filterAttrs
      (_: value:
        (value ? drvPath) ||
        (value ? outPath) ||
        (lib.isDerivation value))
      allPackages;

    # Исключаем внутренние пакеты (обёртки) — список берётся из того же buildPackages
    public = builtins.removeAttrs derivations pkgs.lucerno-internal;
  in public;
}
