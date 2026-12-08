{
  description = "Попробуем всё подряд, пока не заработает!";

  # ========== Входные данные (inputs) ==========
  inputs = {                                                                                               # Все внешние зависимости (flake-репозитории)
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";                                                      # Стабильный канал Nixpkgs
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";                                          # Нестабильный канал Nixpkgs (последние обновления)

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    agenix = {                                                                                             # Управление секретами (шифрование через age)
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";                                                                  # Зависимости используют основной nixpkgs
    };

    stylix = {                                                                                             # Единая настройка тем
      url = "github:nix-community/stylix/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";                                                                  # Зависимости используют основной nixpkgs
    };

    artcraft = {                                                                                           # Набор приложений Аrtcraft
      url = "github:devitek/artcraft-nixos";
      inputs.nixpkgs.follows = "nixpkgs";                                                                  # Зависимости используют основной nixpkgs
    };

    blender-cuda.url = "github:adithyagenie/blender-cuda-nixos";                                           # Бинарная сборка Blender с поддержкой cuda
    comfyui-nix.url = "github:utensils/comfyui-nix";                                                       # Flake для ComfyUI
    import-tree.url = "github:vic/import-tree";                                                            # Утилита для рекурсивного импорта файлов
  };

  # ========== Выходные данные (outputs) ==========
  outputs = inputs@{ self, nixpkgs, nixpkgs-unstable, home-manager, plasma-manager, ... }:                 # Функция, которая принимает все входы и возвращает результаты сборки
    let
      # Импортируем модуль pkgs один раз
      pkgsModule = import ./pkgs/default.nix;

      pkgsUnstable = import nixpkgs-unstable {
        hostPlatform = "x86_64-linux";
        config = { allowUnfree = true; };
      };

      # Используем только overlay из модуля
      allOverlays = [ pkgsModule.overlay ];

      myLib = import ./mylib.nix;
    in
    {
      nixosConfigurations.Lucerno-PC = nixpkgs.lib.nixosSystem {                                           # Системная конфигурация NixOS
        specialArgs = {                                                                                    # Дополнительные аргументы, передаваемые во все модули
          inherit myLib;                                                                                   # Мои общие переменные
          inherit inputs;                                                                                  # Все входы (flake-зависимости)
          inherit allOverlays;                                                                             # Eдиный список оверлеев
          pkgs-unstable = pkgsUnstable;                                                                    # Нестабильные пакеты для использования в модулях
        };

        modules = [                                                                                        # Список модулей, из которых собирается система
          inputs.stylix.nixosModules.stylix                                                                # Модуль стилизации (stylix)
          inputs.agenix.nixosModules.default                                                               # Модуль управления секретами (agenix)
          inputs.artcraft.nixosModules.default                                                             # Модуль приложений Аrtcraft
          home-manager.nixosModules.home-manager                                                           # Модуль Home Manager
          (inputs.import-tree.filter (path: !(nixpkgs.lib.hasPrefix "hm_" (baseNameOf path))) ./modules)   # Основной модуль config nixos с исключением всех файлов с префиксом hm_ из системного импорта
        ];
      };

      # ========== Пакеты для nix-update и nix build ==========
      # Вызов функции export, передавая ей вычисленный pkgs из конфигурации
      packages.x86_64-linux = pkgsModule.export self.nixosConfigurations.Lucerno-PC.pkgs;
    };
}
