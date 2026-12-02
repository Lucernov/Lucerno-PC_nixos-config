# modules/nx_krita.nix
#
# Декларативная установка плагинов для Krita:
#   - krita-ai-diffusion — генерация изображений через ComfyUI
#   - krita-vision-tools  — выделение объектов и удаление фона
# Пользовательские данные (ai_diffusion/, logs, presets, styles) остаются в $HOME и не трогаются. Код обоих плагинов идёт из /nix/store
# ПРИМЕЧАНИЕ про vision_tools: помимо bundled BiRefNet-lite (84 МБ), в пакет добавлен симлинк на BiRefNet-F16.gguf (420 МБ) с /mnt/ai —
# см. installPhase в pkgs/pkg_krita-vision-tools.nix. Плагин видит обе модели в диалоге Background Removal

{ pkgs, myLib, ... }:

let
  pluginAI = pkgs.lucerno-packages.krita-ai-diffusion;
  pluginVT = pkgs.lucerno-packages.krita-vision-tools;
in
{
  systemd.tmpfiles.rules = [
    (myLib.mkDir "${myLib.home}/.local/share/krita/pykrita")
    # ---------- krita-ai-diffusion ----------
    (myLib.mkLink "${myLib.home}/.local/share/krita/pykrita/ai_diffusion" "${pluginAI}/share/krita/pykrita/ai_diffusion")
    (myLib.mkLink "${myLib.home}/.local/share/krita/pykrita/ai_diffusion.desktop" "${pluginAI}/share/krita/pykrita/ai_diffusion.desktop")

    # ---------- krita-vision-tools ----------
    (myLib.mkLink "${myLib.home}/.local/share/krita/pykrita/vision_tools" "${pluginVT}/share/krita/pykrita/vision_tools")
    (myLib.mkLink "${myLib.home}/.local/share/krita/pykrita/vision_tools.desktop" "${pluginVT}/share/krita/pykrita/vision_tools.desktop")
  ];
}
