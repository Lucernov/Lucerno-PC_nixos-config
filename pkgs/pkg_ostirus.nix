# pkgs/pkg_ostirus.nix
#
# OsTIrus от dsp56300/gearmulator (CLAP). Тонкая обёртка над mk-gearmulator.
# Отдельный файл — чтобы `nix-update ostirus` не задел je8086.

{ mkGearmulator }:
mkGearmulator {
  pname = "ostirus";
  version = "2.2.30";
  product = "OsTIrus";
  hash = "sha256-JUNVVMyggP3akBWuwr0EG51NiI6XKn29cfMVYTpwE44=";
  description = "OsTIrus – Access Virus TI emulation in CLAP format";
  homepage = "https://theusualsuspects.io/downloads/ostirus";
}
