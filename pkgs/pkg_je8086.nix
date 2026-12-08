# pkgs/pkg_je8086.nix
#
# JE8086 от dsp56300/gearmulator (CLAP). Тонкая обёртка над mk-gearmulator.
# Отдельный файл — чтобы `nix-update je8086` видел только свою version.

{ mkGearmulator }:
mkGearmulator {
  pname = "je8086";
  version = "2.2.30";
  product = "JE8086";
  hash = "sha256-ohLcoRYPHWlAvBAoKMS5KztdQ6I7pt/8Qw886u2mrzw=";
  description = "JE8086 – Roland JP-8000 emulation (CLAP)";
  homepage = "https://theusualsuspects.io/downloads/je8086";
}
