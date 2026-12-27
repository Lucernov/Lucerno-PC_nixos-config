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
      jwarn = ''() {
        emulate -L zsh
        setopt local_options no_errexit no_pipefail

        local ts
        ts="$(date '+%Y%m%d-%H%M%S')" || { echo "❌ Не удалось получить timestamp" >&2; return 1; }

        local latest="$HOME/journal-warnings.txt"
        local archive="$HOME/journal-warnings-$ts.txt"
        local n=1
        while [[ -e "$archive" || -L "$archive" ]]; do
          archive="$HOME/journal-warnings-$ts-$n.txt"
          ((n++))
        done

        local tmp_archive="''${archive}.tmp.$$"
        local t=1
        while [[ -e "$tmp_archive" || -L "$tmp_archive" ]]; do
          tmp_archive="''${archive}.tmp.$$-$t"
          ((t++))
        done

        journalctl --priority=warning --since "24 hours ago" --no-pager | tee -- "$tmp_archive"
        local -a ps=("''${pipestatus[@]}")
        local jc_rc=''${ps[1]:-1}
        local tee_rc=''${ps[2]:-1}

        if (( jc_rc != 0 )); then
          echo "❌ journalctl завершился с ошибкой (код $jc_rc)" >&2
          rm -f -- "$tmp_archive"
          return "$jc_rc"
        fi
        if (( tee_rc != 0 )); then
          echo "❌ tee завершился с ошибкой (код $tee_rc), архив не опубликован" >&2
          rm -f -- "$tmp_archive"
          return "$tee_rc"
        fi

        # Публикуем архив только после успешного journalctl|tee
        if [[ -e "$archive" || -L "$archive" ]]; then
          local m=1
          while [[ -e "$HOME/journal-warnings-$ts-pub-$m.txt" || -L "$HOME/journal-warnings-$ts-pub-$m.txt" ]]; do ((m++)); done
          archive="$HOME/journal-warnings-$ts-pub-$m.txt"
        fi
        if ! mv -- "$tmp_archive" "$archive"; then
          echo "❌ Не удалось опубликовать архив: $archive" >&2
          rm -f -- "$tmp_archive"
          return 1
        fi

        # Миграция старого обычного файла только после успешного создания архива
        if [[ -e "$latest" && ! -L "$latest" ]]; then
          if [[ -f "$latest" ]]; then
            local legacy_ts
            legacy_ts="$(date -r "$latest" '+%Y%m%d-%H%M%S' 2>/dev/null || echo "$ts")"
            local legacy="$HOME/journal-warnings-legacy-$legacy_ts.txt"
            local k=1
            while [[ -e "$legacy" || -L "$legacy" ]]; do
              legacy="$HOME/journal-warnings-legacy-$legacy_ts-$k.txt"
              ((k++))
            done
            if ! mv -- "$latest" "$legacy"; then
              echo "❌ Архив создан, но не удалось сохранить старый обычный журнал: $latest" >&2
              echo "ℹ️ Новый архив сохранён: $archive" >&2
              return 1
            fi
            echo "ℹ️ Старый журнал сохранён как: $legacy"
          else
            echo "❌ $latest существует, но не является обычным файлом/ссылкой; не перезаписываю" >&2
            echo "ℹ️ Новый архив сохранён: $archive" >&2
            return 1
          fi
        fi

        local tmp_link="$HOME/.journal-warnings.txt.tmp.$$"
        local tl=1
        while [[ -e "$tmp_link" || -L "$tmp_link" ]]; do
          tmp_link="$HOME/.journal-warnings.txt.tmp.$$-$tl"
          ((tl++))
        done

        if ! ln -s -- "$(basename -- "$archive")" "$tmp_link"; then
          echo "❌ Не удалось создать временную ссылку: $tmp_link" >&2
          echo "ℹ️ Новый архив сохранён: $archive" >&2
          rm -f -- "$tmp_link"
          return 1
        fi

        if ! mv -Tf -- "$tmp_link" "$latest"; then
          echo "❌ Не удалось атомарно обновить ссылку: $latest" >&2
          echo "ℹ️ Новый архив сохранён: $archive" >&2
          rm -f -- "$tmp_link"
          return 1
        fi

        echo "✅ Журнал сохранён: $archive"
        echo "✅ Актуальный путь: $latest -> $(basename -- "$archive")"
      }''; # сохранить предупреждения за 24ч в архив с timestamp и обновить ~/journal-warnings.txt

      # ========== Управление конфигурацией Nix ==========
      sync = ''() {
        emulate -L zsh
        setopt local_options no_errexit no_pipefail

        local cfg="${myLib.home}/${myLib.configDirName}"
        cd "$cfg" || return 1

        git add -A || { echo "❌ git add -A завершился с ошибкой" >&2; return 1; }

        local diff_rc=0
        git diff --cached --quiet || diff_rc=$?
        if (( diff_rc == 0 )); then
          echo "✅ Нет staged-изменений для коммита."
        elif (( diff_rc == 1 )); then
          git commit -m "$(date '+%Y-%m-%d %H:%M:%S')" || { echo "❌ git commit завершился с ошибкой" >&2; return 1; }
        else
          echo "❌ git diff --cached завершился с ошибкой (код $diff_rc)" >&2
          return "$diff_rc"
        fi

        git push || { echo "❌ git push завершился с ошибкой" >&2; return 1; }
      }''; # синхронизировать конфиг с Git (add -A, commit при наличии staged, затем один push)
      update = ''() {
        emulate -L zsh
        setopt local_options no_errexit no_pipefail

        local cfg="${myLib.home}/${myLib.configDirName}"
        cd "$cfg" || return 1

        git add -A || { echo "❌ git add -A завершился с ошибкой" >&2; return 1; }

        local diff_rc=0
        git diff --cached --quiet || diff_rc=$?
        if (( diff_rc == 0 )); then
          echo "✅ Нет staged-изменений для коммита."
        elif (( diff_rc == 1 )); then
          git commit -m "pre-rebuild" || { echo "❌ git commit завершился с ошибкой" >&2; return 1; }
        else
          echo "❌ git diff --cached завершился с ошибкой (код $diff_rc)" >&2
          return "$diff_rc"
        fi

        git push || { echo "❌ git push завершился с ошибкой" >&2; return 1; }
        nh os switch
      }'';  # commit pre-rebuild (если есть staged), один push, затем nh os switch
      local-up = ''() {
        emulate -L zsh
        setopt local_options no_errexit no_pipefail

        local cfg="${myLib.home}/${myLib.configDirName}"
        cd "$cfg" || return 1

        sudo nixos-rebuild switch --flake .#Lucerno-PC --offline 2>&1 | tee /tmp/rebuild.log | tail -n 60
        local -a ps=("''${pipestatus[@]}")

        local rebuild_rc=''${ps[1]:-1}
        local tee_rc=''${ps[2]:-1}
        local tail_rc=''${ps[3]:-1}

        if (( rebuild_rc != 0 )); then
          echo "❌ nixos-rebuild завершился с ошибкой (код $rebuild_rc). Лог: /tmp/rebuild.log" >&2
          return "$rebuild_rc"
        fi
        if (( tee_rc != 0 )); then
          echo "❌ tee завершился с ошибкой (код $tee_rc). Лог может быть неполным: /tmp/rebuild.log" >&2
          return "$tee_rc"
        fi
        if (( tail_rc != 0 )); then
          echo "❌ tail завершился с ошибкой (код $tail_rc). Полный лог: /tmp/rebuild.log" >&2
          return "$tail_rc"
        fi

        echo "✅ nixos-rebuild завершился успешно. Полный лог: /tmp/rebuild.log"
      }'';  # пересобрать NixOS без обращений в интернет (лог в /tmp/rebuild.log, показать хвост)
      upgrade = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/upgrade.sh";  # Обновление входов + пересборка; ошибки git не ломают логику сборки
      prefetch = "cd ${myLib.home}/${myLib.configDirName} && nix flake archive . --option substituters \"\" --option connect-timeout 10"; # Прогрев flake-входов с GitHub, минуя substituters, если они недоступны
      clean = "nh clean all --keep 2 && nh os switch";  # очистить старые поколения и переключиться



      # ========== Проверка конфига без сборки ==========
      checknix = "cd ${myLib.home}/${myLib.configDirName} && time nix eval --raw .#nixosConfigurations.Lucerno-PC.config.system.build.toplevel.drvPath"; # Быстрая проверка: вычислить drvPath системной конфигурации без сборки и показать время
      check-dry = "cd ${myLib.home}/${myLib.configDirName} && nixos-rebuild dry-build --flake .#Lucerno-PC --option substitute false --no-update-lock-file --no-write-lock-file"; # Dry-run: что будет собрано (без переключения); не обновлять/не записывать flake.lock
      check-flake = "cd ${myLib.home}/${myLib.configDirName} && nix flake check --no-build --no-update-lock-file --no-write-lock-file";  # Проверка flake без сборки; не обновлять/не записывать flake.lock

      # ========== Автообновление плагинов ==========
      pkgupdate = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/update-all-pkgs.sh ${myLib.home}/${myLib.configDirName}";
      # satordist2 намеренно НЕ включён: апстрим не ставит git-теги, nix-update видит только старый v0.6.5 и понижает версию
      # Процедура проверки и ручного обновления — в шапке pkgs/pkg_satordist2.nix

      pkgcheck = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/audit-pkgs.sh";  # Проверка структуры и зависимостей дериваций

      # ========== Приложения ==========
      parabolic = "org.nickvision.tubeconverter";                # запустить Parabolic (загрузчик видео/аудио с YouTube)
      noitaclean = ''() {
        emulate -L zsh
        setopt local_options no_errexit no_pipefail extended_glob null_glob

        local backup_dir="$HOME/.local/share/noita_save_manager"
        local keep=10

        if (( $# > 1 )); then
          echo "❌ Слишком много аргументов. Используйте: noitaclean [--dry-run]" >&2
          return 1
        fi
        if (( $# == 1 )) && [[ "$1" != "--dry-run" ]]; then
          echo "❌ Неизвестный аргумент: $1" >&2
          echo "Используйте: noitaclean [--dry-run]" >&2
          return 1
        fi

        if [[ ! -d "$backup_dir" ]]; then
          echo "❌ Каталог не найден: $backup_dir" >&2
          return 1
        fi

        # N=null_glob, .=только обычные файлы, om=mtime новые первыми, [11,-1]=все кроме 10 самых новых
        local -a files
        files=("$backup_dir"/noita_backup_*.zip(N.om[11,-1]))

        if (( ''${#files} == 0 )); then
          echo "✅ Файлов для удаления нет (подходящих файлов <= $keep)."
          return 0
        fi

        if (( $# == 1 )); then
          echo "📋 [Dry-run] Будут удалены (''${#files}):"
          printf '  %s\n' "''${files[@]}"
          return 0
        fi

        echo "🗑 Удаляю ''${#files} файл(ов)..."
        local rc=0
        rm -v -- "''${files[@]}" || rc=$?
        if (( rc != 0 )); then
          echo "❌ rm завершился с ошибкой (код $rc)" >&2
          return $rc
        fi
        echo "✅ Готово."
      }'';  # оставить 10 самых новых noita_backup_*.zip, остальные удалить безвозвратно; --dry-run только показывает список

      # ========== Софт ==========
      bt = "btop";                                               # использовать btop

      # ========== Замена софта ==========
      cat = "bat --paging=never";                                # bat с подсветкой, но БЕЗ pager (чтобы вести себя как cat)

      # ========== Пользовательские скрипты ==========
      promt = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/generate-prompt.sh";      # Генерация промта конфига
      pfiles = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/prompt_files.sh";        # Сбор файлов каталога в один txt
      relic-up = "bash ${myLib.home}/${myLib.configDirName}/dotfiles/scripts/update-relic.sh";      # Обновление плагина relic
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
      clouds-unmount = ''() {
        emulate -L zsh
        setopt local_options no_errexit no_pipefail

        local -a points=(
          /mnt/www-GoogleDrive
          /mnt/www-OneDrive
          /mnt/www-YandexDisk
        )
        local any_error=0
        local p mp_rc

        for p in "''${points[@]}"; do
          mountpoint -q -- "$p"
          mp_rc=$?
          if (( mp_rc == 0 )); then
            if sudo fusermount3 -uz -- "$p"; then
              echo "✅ Размонтировано: $p"
            else
              echo "❌ Ошибка при размонтировании: $p" >&2
              any_error=1
            fi
          elif (( mp_rc == 32 )); then
            echo "ℹ️ Не точка монтирования (пропуск): $p"
          else
            echo "❌ Ошибка проверки монтирования (код $mp_rc): $p" >&2
            any_error=1
          fi
        done

        if (( any_error != 0 )); then
          echo "⚠️ Не все точки удалось обработать." >&2
          return 1
        fi

        echo "✅ Монтирования очищены"
      }''; # Принудительно размонтировать облачные точки (lazy unmount), с проверкой статуса каждой

      # ========== Включение-отключение проектора ==========
      cinema-on  = "kscreen-doctor output.HDMI-A-1.enable output.HDMI-A-1.mode.1 output.HDMI-A-1.position.2560,360"; # Включить проектор (HDMI-A-1) и разместить справа от DP-1
      cinema-off = "kscreen-doctor output.HDMI-A-1.disable output.DP-1.priority.1"; # Выключить проектор, вернуть приоритет на DP-1
    };
}
