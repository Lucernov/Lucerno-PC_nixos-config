# modules/aliases.nix
{ myLib, ... }:

{
    programs.zsh.shellAliases = {
      # ========== Навигация и файлы ==========
      l  = "lsd -l --color=always";                              # подробный список файлов
      ll = "lsd -la --color=always";                             # подробный список со скрытыми файлами
      ls = "lsd --icon always --color=always";                   # обычный список с иконками
      la = "lsd -a --color=always";                              # показать все файлы (включая скрытые)
      lt = "lsd --tree --color=always";                          # древовидный вывод
      cd = "z";                                                  # умная навигация через zoxide (запоминает посещённые папки)

      # ========== Git ==========
      gs  = "git status";                                        # статус репозитория
      gp  = "git pull";                                          # скачать изменения из удалённого репозитория
      gc  = "git commit -m";                                     # создать коммит с сообщением (использовать: gc "message")
      gco = "git checkout";                                      # переключиться на ветку или восстановить файл
      gb  = "git branch";                                        # показать ветки

      # ========== Мониторинг ==========
      mon = "kitty @ launch --location=vsplit -- pw-top; sleep 0.2; kitty @ launch --location=hsplit -- nvtop"; # открыть pw-top и nvtop в сплитах Kitty
      cpu-gov = "cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"; # Режим работы процессора

      # ========== Управление конфигурацией Nix ==========
      sync   = "cd ${myLib.home}/${myLib.configDirName} && git add -A && (git commit -m \"$(date '+%Y-%m-%d %H:%M:%S')\" || true) && git push"; # синхронизировать конфиг с Git
      update = "cd ${myLib.home}/${myLib.configDirName} && git add -A && (git commit -m \"pre-rebuild\" || true) && git push && nh os switch";  # пересобрать NixOS без обновления входов
      local-up = "cd ${myLib.home}/${myLib.configDirName} && sudo nixos-rebuild switch --flake .#Lucerno-PC --offline 2>&1 | tee /tmp/rebuild.log | tail -60";  # пересобрать NixOS без обращений в интернет
      upgrade = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/upgrade.sh";  # Обновление входов + пересборка; ошибки git не ломают логику сборки
      prefetch = "cd ${myLib.home}/${myLib.configDirName} && nix flake archive . --option substituters \"\" --option connect-timeout 10"; # Прогрев flake-входов с GitHub, минуя substituters, если они недоступны
      clean = "nh clean all --keep 2 && nh os switch";  # очистить старые поколения и переключиться



      # ========== Проверка конфига без сборки ==========
      checknix = "cd ${myLib.home}/${myLib.configDirName} && time nix eval .#nixosConfigurations.Lucerno-PC.config.system.build.toplevel";
      # Полный dry-run (вычисляет + показывает, что будет собрано, но НЕ применяет)
      check-dry = "cd ${myLib.home}/${myLib.configDirName} && nixos-rebuild dry-build --flake .#Lucerno-PC --option substitute false";
      # Проверка flake целиком (линтер + сборка всех outputs)
      check-flake = "cd ${myLib.home}/${myLib.configDirName} && nix flake check --no-build";

      # ========== Автообновление плагинов ==========
      pkgupdate = "cd ${myLib.home}/${myLib.configDirName} && \
        export GITHUB_TOKEN=$(grep -oE '(ghp_[A-Za-z0-9]+|github_pat_[A-Za-z0-9_]+)' /run/agenix/github-token | head -1) && \
        echo '🔄 [1/2] Обновление пакетов из AUR (версии, URL, хеши)...' && \
        bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/update-aur-pkgs.sh && \
        echo '' && \
        echo '🔄 [2/2] Обновление остальных пакетов через nix-update...' && \
        for pkg in je8086 ostirus drumlabooh drumlabooh-multi pitchnet; do \
          echo \"🔄 $pkg\"; \
          nix-update \"$pkg\" --flake || echo \"  ⚠️  $pkg: пропущен\"; \
        done && \
        echo '🔄 tape-echo-2' && \
        (nix-update tape-echo-2 --flake --version-regex 'tape-echo-2-v(.*)' || echo '  ⚠️  tape-echo-2: пропущен') && \
        echo '🔄 music-pattern-generator' && \
        (nix-update music-pattern-generator --flake --version-regex 'v(.*)' || echo '  ⚠️  music-pattern-generator: пропущен') && \
        echo '🔄 shortcircuit-xt' && \
        (SC_URL=$(curl -s -H \"Authorization: Bearer $GITHUB_TOKEN\" https://api.github.com/repos/surge-synthesizer/shortcircuit-xt/releases/tags/Nightly | grep -oE 'https://[^\"]+shortcircuit-xt-linux-[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-f0-9]{7}\\.zip' | head -1) && \
          SC_VER=$(echo \"$SC_URL\" | sed -E 's/.*shortcircuit-xt-linux-(.*)\\.zip/\\1/') && \
          nix-update shortcircuit-xt --flake --url \"$SC_URL\" --version \"$SC_VER\" || echo '  ⚠️  shortcircuit-xt: пропущен') && \
        echo '🔄 tdr-nova' && \
        (TDR_VER=$(curl -s https://www.tokyodawn.net/tdr-nova/ | grep -oE 'Nova/[0-9]+\\.[0-9]+\\.[0-9]+/' | head -1 | cut -d'/' -f2) && \
          TDR_URL=\"https://www.tokyodawn.net/labs/Nova/$TDR_VER/TDR%20Nova.tar.gz\" && \
          nix-update tdr-nova --flake --url \"$TDR_URL\" --version \"$TDR_VER\" || echo '  ⚠️  tdr-nova: пропущен') && \
        echo '' && \
        git diff --stat pkgs/ && \
        echo '' && \
        echo '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━' && \
        echo 'Следующие шаги:' && \
        echo '  • Посмотреть детали:  git diff pkgs/' && \
        echo '  • Собрать и применить: local-up' && \
        echo '  • Закоммитить:         sync' && \
        echo '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━'";
      # satordist2 намеренно НЕ включён: апстрим не ставит git-теги, nix-update видит только старый v0.6.5 и понижает версию
      # Процедура проверки и ручного обновления — в шапке pkgs/pkg_satordist2.nix

      # Прооверка структуры и зависимостей дериваций
      pkgcheck = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/audit-pkgs.sh";

      # ========== Приложения ==========
      parabolic = "org.nickvision.tubeconverter";                # запустить Parabolic (загрузчик видео/аудио с YouTube)
      noitaclean = "ls -t ~/.local/share/noita_save_manager/noita_backup_*.zip | tail -n +11 | xargs -r rm -v";  # оставить 10 свежих бэкапов Noita, остальные удалить

      # ========== Софт ==========
      bt = "btop";                                               # использовать btop

      # ========== Замена софта ==========
      cat = "bat --paging=never";                                # bat с подсветкой, но БЕЗ pager (чтобы вести себя как cat)

      # ========== Пользовательские скрипты ==========
      relic-up = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/update-relic.sh";      # Обновление плагина relic
      promt = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/generate-prompt.sh";      # Генерация промта конфига
      amnezia-up = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/amnezia-update.sh";  # Замена сервера в Amnezia

      # ========== Список всех музыкальных плагинов ==========
      plugins = ''
        for fmt in clap lv2 vst vst3; do
          echo ""
          echo "=== .$fmt ==="

          echo "--- system ---"
          result=$(ls "/run/current-system/sw/lib/$fmt" 2>/dev/null)
          [ -n "$result" ] && echo "$result" || echo "  (пусто)"

          echo "--- wine (yabridge) ---"
          result=$(find "$HOME/.$fmt/yabridge" -maxdepth 3 \
            \( -type d -name "*.vst3" -o -type f -name "*.so" -o -type f -name "*.clap" -o -type f -name "*.lv2" \) \
            -printf '  %f\n' 2>/dev/null | sort -u)
          [ -n "$result" ] && echo "$result" || echo "  (пусто)"
        done
      '';

      # ========== NVIDIA диагностика ==========
      nvcheck = ''
        echo "━━━ NVIDIA Driver ━━━"
        nvidia-smi --query-gpu=driver_version,name,temperature.gpu,utilization.gpu,memory.used,memory.total \
          --format=csv,noheader 2>/dev/null || echo "  nvidia-smi не отвечает!"

        echo ""
        echo "━━━ Segfaults in driver (7d) ━━━"
        result=$(journalctl --since "7 days ago" 2>/dev/null \
          | grep -iE 'segfault.*(nvidia|libnvidia)' | tail -10)
        [ -n "$result" ] && echo "$result" || echo "  ✅ нет"

        echo ""
        echo "━━━ NVRM Xid errors (7d) ━━━"
        result=$(journalctl -k --since "7 days ago" 2>/dev/null \
          | grep -iE 'NVRM: Xid|NVRM: GPU has fallen' | tail -10)
        [ -n "$result" ] && echo "$result" || echo "  ✅ нет"

        echo ""
        echo "━━━ Kernel warnings from NVIDIA (24h) ━━━"
        result=$(journalctl -k --since "24 hours ago" 2>/dev/null \
          | grep -iE 'NVRM|nvidia' \
          | grep -viE 'loading|module license|uses symbols|Command line|vgaarb|Initialized nvidia-drm|frame buffer device|nvlink|HDA NVidia|input:' \
          | tail -10)
        [ -n "$result" ] && echo "$result" || echo "  ✅ нет"
      '';

      # ========== Эффекты ==========
      neo- = "neo --defaultbg";                                  # матричный дождь на фоне терминала

      # ========== Облачные диски ==========
      clouds-restart = "sudo systemctl restart rclone-gdrive rclone-onedrive rclone-yandex && echo '✅ Облачные диски перезапущены'"; # Перезапустить все сервисы rclone
      clouds-unmount = "sudo fusermount3 -uz /mnt/www-GoogleDrive /mnt/www-OneDrive /mnt/www-YandexDisk 2>/dev/null; echo '✅ Монтирования очищены'"; # Принудительно размонтировать (если зависло)

      # ========== Включение-отключение проектора ==========
      cinema-on  = "kscreen-doctor output.HDMI-A-1.enable output.HDMI-A-1.mode.1 output.HDMI-A-1.position.2560,360";
      cinema-off = "kscreen-doctor output.HDMI-A-1.disable output.DP-1.priority.1";
    };
}
