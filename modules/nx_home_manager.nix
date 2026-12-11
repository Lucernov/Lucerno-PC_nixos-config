# modules/nx_home_manager.nix
#
# useUserPackages = true — НЕ УДАЛЯТЬ. При true HM-пакеты и share-файлы идут в /etc/profiles/per-user/<user>/ (стандартный профиль NixOS)
# Оттуда plasma-manager (share/plasma, color-schemes, wallpapers) и stylix (fonts, wallpapers) находят свои ресурсы через XDG_DATA_DIRS
# При false всё уедет в ~/.nix-profile, и plasma-manager/stylix могут перестать находить share/*
#
# Отдельных поколений HM (~/.local/state/nix/profiles/home-manager-*) нет намеренно: enableLegacyProfileManagement = false (default)
# HM-состояние упаковано в system-*. nh clean all чистит system-*, HM внутри. Включать enableLegacyProfileManagement не нужно
{ inputs, lib, myLib, ... }:

{
  # ========== ГЛОБАЛЬНЫЕ НАСТРОЙКИ HOME MANAGER ==========
  home-manager = {
    useGlobalPkgs = true;                                                   # Использовать pkgs из system-контекста (nixpkgs из flake inputs). Гарантирует, что версии пакетов совпадают с системными
    useUserPackages = true;                                                 # (НЕ УДАЛЯТЬ) Устанавливать пакеты из home.packages в /etc/profiles/per-user/<user>/ вместо ~/.local/state/nix/profiles/
    extraSpecialArgs = { inherit inputs myLib; };                           # Передать переменные flake (inputs, myLib) внутрь HM-модулей (нужно для работы с префиксами hm_)
    users.${myLib.userName} = { ... }: {                                    # Настройки пользователя
      home.stateVersion = myLib.homeStateVersion;                           # Версия схемы миграции HM. Устанавливается ОДИН РАЗ при первой активации HM и БОЛЬШЕ НЕ МЕНЯЕТСЯ
      imports = [
        inputs.plasma-manager.homeModules.plasma-manager                    # Подключить plasma-manager как HM-модуль
        (inputs.import-tree.filter                                          # Автоматический импорт всех hm_-файлов из текущей директории (./).
          (path: lib.hasPrefix "hm_" (baseNameOf path))                     # Фильтр: брать только файлы, имя которых начинается с "hm_"
          ./.                                                               # Искать в текущей директории (modules/)
        )
      ];
    };
  };
}
