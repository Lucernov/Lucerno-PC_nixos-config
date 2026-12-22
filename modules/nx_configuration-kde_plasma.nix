# modules/nx_configuration-kde_plasma.nix
{ pkgs, lib, myLib, ... }:

{
  # ========== Портал XDG (Полное отключение GTK-портала) ==========
  xdg.portal = {
    enable = true;                                                  # Включить xdg-desktop-portal (интеграция приложений с рабочим столом)
    extraPortals = lib.mkForce [                                    # Жёстко задать только KDE-портал (убирает GTK-портал по умолчанию)
      pkgs.kdePackages.xdg-desktop-portal-kde
    ];
    config = {                                                      # Маршрутизация порталов
      plasma.default = [ "kde" ];                                   # Для сессии Plasma использовать KDE-портал
      common.default = [ "kde" ];                                   # Для остальных случаев тоже KDE-портал
    };
  };

  # ========== Настройки дисплейного менеджера и рабочего стола ==========
  services = {
    displayManager = {                                              # Настройка дисплейного менеджера SDDM
      plasma-login-manager.enable = true;                           # Включить Plasma Login Manager (экран входа в KDE Plasma)
      defaultSession = "plasma";                                    # Указать, какая сессия рабочего стола будет запускаться по умолчанию
      autoLogin = {                                                 # Автологин в сессию
        enable = true;
        user = myLib.userName;
      };
    };
    desktopManager.plasma6.enable = true;                           # Подключить все необходимые системные службы KDE Plasma 6
    xserver.enable = false;                                         # Запретить запуск X11-сервера. Вся графика будет работать через Wayland
  };

  environment = {
    # ========== Переменные окружения для сессии ==========
    sessionVariables = {
      LANG = "ru_RU.UTF-8";                                         # Основной язык системы
      LANGUAGE = "ru_RU.UTF-8";                                     # Дополнительный язык
      QT_QPA_PLATFORMTHEME = "kde";                                 # Тема Qt для приложений
    };
  };

  # ========== Настройки корзины ==========
  # plasma-manager может не поддерживать все опции ktrashrc, поэтому оставляем их здесь
  systemd.tmpfiles.rules = [
    (myLib.mkLink "${myLib.home}/.config/ktrashrc" (pkgs.writeText "ktrashrc" ''
      [/home/lucerno/.local/share/Trash]
      Days=7
      LimitReachedAction=0
      Percent=10
      UseSizeLimit=true
      UseTimeLimit=false

      [/mnt/video-temp/.Trash-1000]
      Days=7
      LimitReachedAction=0
      Percent=10
      UseSizeLimit=true
      UseTimeLimit=false

      [/mnt/video/.Trash-1000]
      Days=7
      LimitReachedAction=0
      Percent=10
      UseSizeLimit=true
      UseTimeLimit=false

      [/mnt/www-GoogleDrive/.Trash-1000]
      Days=7
      LimitReachedAction=0
      Percent=10
      UseSizeLimit=false
      UseTimeLimit=false
      trash_disable=true

      [/mnt/www-OneDrive/.Trash-1000]
      Days=7
      LimitReachedAction=0
      Percent=10
      UseSizeLimit=false
      UseTimeLimit=false
      trash_disable=true

      [/mnt/www-YandexDisk/.Trash-1000]
      Days=7
      LimitReachedAction=0
      Percent=10
      UseSizeLimit=false
      UseTimeLimit=false
      trash_disable=true
    ''))
  ];

  programs.kde-pim = {
    enable  = true;     # база: akonadi + kdepim-runtime
    kmail   = false;    # без классического клиента
    kontact = false;    # без комбайна
    merkuro = true;     # современный PIM KDE (почта/календарь/контакты, Kirigami) + бэкенд виджета «Контакты» в трее Plasma
  };
}
