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
  # ========== Глобальные настройки Home Manager ==========
  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;                                              # не удалять
  home-manager.extraSpecialArgs = { inherit inputs myLib; };                        # Передаем inputs и myLib внутрь Home Manager

  # ========== Настройки для конкретного пользователя ==========
  home-manager.users.${myLib.userName} = { ... }: {
    home.stateVersion = myLib.homeStateVersion;

    imports = [
      inputs.plasma-manager.homeModules.plasma-manager

      # Собираем все hm_-файлы из папки modules/
      (inputs.import-tree.filter (path: lib.hasPrefix "hm_" (baseNameOf path)) ./.) # Собирать все hm_-файлы из modules/
    ];
  };
}
