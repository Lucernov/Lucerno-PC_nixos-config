# pkgs/default.nix
let
  versions = import ./versions.nix;

  # ================================================================
  #  ЕДИНАЯ ФУНКЦИЯ СБОРКИ ПАКЕТОВ
  #  Принимает инстанс pkgs (это может быть `final` из оверлея
  #  или уже вычисленный `pkgs` из конфигурации системы)
  # ================================================================
  buildPackages = pkgs: let
    # Для удобства и корректности обращаемся к lib через pkgs
    lib = pkgs.lib;

    # ----------------------------------------------------------------
    # ВАЖНО: версии подмешиваем как AUTOARG, а не как явный аргумент.
    # `pkgs.callPackage f { inherit versions; }` передаёт `versions`
    # БЕЗУСЛОВНО — даже если в сигнатуре `f` его нет, что даёт ошибку
    # «function called with unexpected argument 'versions'».
    #
    # `lib.callPackageWith` (в отличие от `callPackage`) подмешивает
    # autoArgs через `intersectAttrs (functionArgs f) autoArgs`, поэтому
    # `versions` получит только тот пакет, который его объявил.
    # ----------------------------------------------------------------
    pkgsWithVersions = pkgs // { inherit versions; };

    # 1. АВТОМАТИЧЕСКОЕ ОБНАРУЖЕНИЕ ДЕРИВАЦИЙ (только файлы `pkg_*.nix`)
    dirContents = builtins.readDir ./.;

    pkgFileNames = builtins.attrNames (
      lib.filterAttrs (name: type:
        type == "regular" && builtins.match "pkg_.*\\.nix" name != null
      ) dirContents
    );

    fileToPkgName = file:
      builtins.head (builtins.match "pkg_(.*)\\.nix" file);

    processPkgFile = acc: file: let
      result = lib.callPackageWith pkgsWithVersions ./${file} { };
    in
      if lib.isDerivation result then
        acc // { "${fileToPkgName file}" = result; }
      else if builtins.isAttrs result then
        acc // result
      else
        builtins.throw "pkgs/${file}: callPackage вернул не деривацию и не аттрибутный набор";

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
      if lib.isDerivation result then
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

    # Оставляем только деривации (исключаем функции типа `jackWrap`)
    derivations = lib.filterAttrs (_: value: lib.isDerivation value) allPackages;

    # Исключаем внутренние пакеты (обёртки) — список берётся из того же buildPackages
    public = builtins.removeAttrs derivations pkgs.lucerno-internal;
  in public;
}
