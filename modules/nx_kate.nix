# modules/nx_kate.nix
{ myLib, pkgs, lib, ... }:

let
  # Абсолютный путь к папке с конфигами Kate в вашем репозитории
  dotfilesKate = "${myLib.home}/${myLib.configDirName}/dotfiles/config/kate";

  # Секция [Kate Plugins] прямо в коде (без внешнего файла)
  pluginsSection = ''
    [Kate Plugins]
    bookmarksplugin=false
    cmaketoolsplugin=false
    compilerexplorer=false
    eslintplugin=false
    externaltoolsplugin=true
    formatplugin=false
    katebacktracebrowserplugin=false
    katebuildplugin=false
    katecloseexceptplugin=false
    katecolorpickerplugin=false
    katectagsplugin=false
    katefilebrowserplugin=false
    katefiletreeplugin=true
    kategdbplugin=false
    kategitblameplugin=false
    katekonsoleplugin=true
    kateprojectplugin=true
    katereplicodeplugin=false
    katesearchplugin=true
    katesnippetsplugin=false
    katesqlplugin=false
    katesymbolviewerplugin=false
    katexmlcheckplugin=false
    katexmltoolsplugin=false
    keyboardmacrosplugin=false
    ktexteditorpreviewplugin=false
    latexcompletionplugin=false
    lspclientplugin=true
    openlinkplugin=false
    rainbowparens=false
    rbqlplugin=false
    tabswitcherplugin=true
    templateplugin=false
    textfilterplugin=true
  '';

  sessionTemplate = pkgs.writeText "anonymous.katesession" pluginsSection; # Шаблон сессии Kate (только секция плагинов) в nix store
  sessionFile = "${myLib.home}/.local/share/kate/anonymous.katesession";   # Путь к anonymous-сессии Kate в домашнем каталоге

  # Читать флаг из myLib (по умолчанию false)
  autoUpdate = myLib.all.autoUpdateSession or false;
in
{
  # Если флаг включён — заменять файл сессии при каждой активации
  system.activationScripts.kate-plugins = lib.mkIf autoUpdate {
    supportsDryActivation = true; # Поддержка dry-activation (скрипт безопасен для режима проверки)
    text = ''
      mkdir -p "${myLib.home}/.local/share/kate"
      cp "${sessionTemplate}" "${sessionFile}"
      chown ${myLib.userName}:${myLib.userName} "${sessionFile}"
      echo "✅ Kate session set to default plugins (auto-update enabled)."
    '';
  };

  # ====== Симлинки для статичных настроек ======
  systemd.tmpfiles.rules = [
    (myLib.mkLink "${myLib.home}/.config/katerc" "${dotfilesKate}/katerc")                                          # Основной файл конфигурации Kate
    (myLib.mkLink "${myLib.home}/.config/kate-externaltoolspluginrc" "${dotfilesKate}/kate-externaltoolspluginrc")  # Настройки плагина внешних инструментов (глобальные)
    (myLib.mkLink "${myLib.home}/.config/katevirc" "${dotfilesKate}/katevirc")                                      # Настройки Vi-режима
    (myLib.mkLink "${myLib.home}/.config/kate" "${dotfilesKate}/kate")                                              # Папка с внешними инструментами и LSP-клиентом
  ];
}
