# pkgs/pkg_drumlabooh.nix
#
# Drumlabooh (single-channel, LV2). Тонкая обёртка над mk-drumlabooh.
# Отдельный файл — чтобы `nix-update drumlabooh` видел только свою version.

{ mkDrumlabooh }:
mkDrumlabooh {
  pname = "drumlabooh";
  version = "14.2.0";
  archiveBase = "drumlabooh.lv2";
  hash = "sha256-oXjMNJ57IlzfWHa0s+h1qd/3lo/Ixw4LFg7uz6//MEU=";
  description = "Drumlabooh – drum sampler LV2 plugin (single-channel)";
}
