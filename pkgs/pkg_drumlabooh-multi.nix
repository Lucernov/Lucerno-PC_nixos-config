# pkgs/pkg_drumlabooh-multi.nix
#
# Drumlabooh Multi (multi-channel, LV2). Тонкая обёртка над mk-drumlabooh.
# Отдельный файл — чтобы `nix-update drumlabooh-multi` не задел drumlabooh.

{ mkDrumlabooh }:
mkDrumlabooh {
  pname = "drumlabooh-multi";
  version = "14.2.0";
  archiveBase = "drumlabooh-multi.lv2";
  hash = "sha256-UxlGOJ85I9CYE5l1chONAMLpSHllE0s+Zi4KkfmeGMc=";
  description = "Drumlabooh Multi – drum sampler LV2 plugin (multi-channel)";
}
