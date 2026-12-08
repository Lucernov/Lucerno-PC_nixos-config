# Аудит директории ./pkgs/

**Дата аудита:** 2026-12-08  
**Статус:** Шаг 1 завершён

---

## Таблица пакетов

### Пакеты (pkg_*.nix)

| Файл | pname | Паттерн | Версия | Обновление | Категория | Дубли |
|------|-------|---------|--------|------------|-----------|-------|
| pkg_air-g-plugins.nix | air-g-plugins | `let version = versions.X.version` | versions.nix | не обновляется | эффект (VST3) | — |
| pkg_amp-locker.nix | amp-locker | `let inherit (versions.X) version url hash` | versions.nix | вручную (HTML) | эффект (VST3+LV2) | drum-locker |
| pkg_apple-fonts.nix | apple-fonts-lite | `stdenv.mkDerivation {...}` | файл | не обновляется | шрифты | — |
| pkg_drumlabooh-multi.nix | drumlabooh-multi | `finalAttrs` | файл | nix-update | инструмент (LV2) | drumlabooh |
| pkg_drumlabooh.nix | drumlabooh | `finalAttrs` | файл | nix-update | инструмент (LV2) | drumlabooh-multi |
| pkg_drum-locker.nix | drum-locker | `let inherit (versions.X) version url hash` | versions.nix | вручную (HTML) | инструмент (VST3+LV2) | amp-locker |
| pkg_je8086.nix | je8086 | `finalAttrs` | файл | nix-update | инструмент (CLAP) | ostirus |
| pkg_kate-agent-rust.nix | kate-agent-rust | `finalAttrs` | файл | вручную (GitHub) | агент | — |
| pkg_krita-ai-diffusion.nix | krita-ai-diffusion | `finalAttrs` | файл | nix-update (pre) | плагин Krita | — |
| pkg_krita-vision-tools.nix | krita-vision-tools | `finalAttrs` | файл | nix-update (pre) | плагин Krita | — |
| pkg_mtpdk.nix | mtpdk | `let inherit (versions.X) version url hash` | versions.nix | вручную (API) | инструмент (VST3) | — |
| pkg_mulhacen.nix | mulhacen-clap | `let inherit (versions.X) version url hash factoryUrl factoryHash` | versions.nix | вручную (GitHub) | эффект (CLAP) | — |
| pkg_music-pattern-generator.nix | music-pattern-generator | `rec` | файл | nix-update | инструмент | — |
| pkg_noita-save-manager.nix | noita-save-manager | `rec` (buildPythonApplication) | файл | не обновляется | игра (утилита) | — |
| pkg_numa-player.nix | numa-player | `let inherit (versions.X) version url hash` | versions.nix | вручную (AUR) | инструмент (VST3+standalone) | — |
| pkg_orchestools.nix | orchestools | `let version = versions.X.version` | versions.nix | не обновляется | инструмент (VST3) | — |
| pkg_ostirus.nix | ostirus | `finalAttrs` | файл | nix-update | инструмент (CLAP) | je8086 |
| pkg_ot-piano-s.nix | ot-piano-s | `let version = versions.X.version` | versions.nix | не обновляется | инструмент (VST2) | — |
| pkg_pitchnet.nix | pitchnet | `finalAttrs` | файл | nix-update | эффект (VST3) | — |
| pkg_relic.nix | relic-clap | `finalAttrs` | файл | вручную (GitHub) | эффект (CLAP) | — |
| pkg_satordist2.nix | satordist2 | `rustPlatform.buildRustPackage {...}` | файл | вручную (нет тегов) | эффект (CLAP+VST3) | — |
| pkg_sforzando.nix | sforzando | `let inherit (versions.X) version url hash` | versions.nix | вручную (AUR) | инструмент (VST3+CLAP+standalone) | — |
| pkg_shortcircuit-xt.nix | shortcircuit-xt | `rec` | файл | nix-update (nightly) | инструмент (CLAP) | — |
| pkg_superflydsp.nix | lost-vinyls, lost-tapes, lost-samplers | хелпер `mkSuperfly` | versions.nix | вручную (HTML) | эффект (VST3) | — |
| pkg_tal-vocoder-2.nix | tal-vocoder-2 | `let inherit (versions.X) version url hash` | versions.nix | вручную (AUR) | эффект (VST3+CLAP) | — |
| pkg_tape-echo-2.nix | tape-echo-2 | `finalAttrs` | файл | nix-update | эффект (VST3+CLAP+LV2) | — |
| pkg_tdr-nova.nix | tdr-nova | `finalAttrs` | файл | вручную (сайт) | эффект (VST2+VST3) | — |
| pkg_triple-cheese.nix | triplecheese | `finalAttrs` | файл | вручную (архив) | инструмент (VST3) | — |

### Обёртки (wrap_*.nix)

| Файл | pname | Паттерн | Категория |
|------|-------|---------|-----------|
| wrap_qmmp.nix | qmmp-wrapped | symlinkJoin | обёртка |
| wrap_reaper.nix | reaper-wrapped | symlinkJoin + writeShellApplication | обёртка |
| wrap_teamspeak.nix | teamspeak6-client-wrapped | symlinkJoin | обёртка |

### Вспомогательные файлы

| Файл | Назначение |
|------|------------|
| versions.nix | Централизованные версии/хэши для пакетов, которые нельзя обновлять через nix-update |
| default.nix | Оверлей + функция экспорта + автоматическое обнаружение пакетов |

---

## Анализ default.nix

### Автоматическое обнаружение пакетов

**Механизм:**
1. `builtins.readDir ./.` — читает содержимое директории
2. Фильтрация по маске `pkg_*.nix` → `pkgFileNames`
3. Для каждого файла: `lib.callPackageWith pkgsWithVersions ./${file} { }`
4. Если результат — деривация → добавляется как `{имя_файла_без_pkg_} = деривация`
5. Если результат — аттрибут-сет → мерджится целиком (как pkg_superflydsp.nix)
6. Если результат — что-то другое → ошибка сборки

**Корректность:** ✅ Работает корректно. Все 28 файлов pkg_*.nix обнаруживаются.

### Автоматическое обнаружение обёрток

**Механизм:**
1. Фильтрация по маске `wrap_*.nix` → `wrapFileNames`
2. Для каждого файла: `lib.callPackageWith pkgsWithVersions ./${file} { }`
3. Результат должен быть деривацией (иначе ошибка)
4. Все обёртки попадают в `internalWrappers`

**Корректность:** ✅ Работает корректно. Все 3 файла wrap_*.nix обнаруживаются.

### Проверка коллизий имён

**Механизм:**
- Если одновременно существуют `pkg_X.nix` и `wrap_X.nix` → сборка падает с ошибкой
- Защита от молчаливой перезаписи пакета обёрткой

**Корректность:** ✅ Работает корректно. Коллизий нет.

### Функция `export`

**Механизм:**
1. Берёт `pkgs.lucerno-packages` (все пакеты + обёртки)
2. Фильтрует только деривации (исключает `jackWrap`)
3. Исключает `pkgs.lucerno-internal` (список имён обёрток)
4. Возвращает публичные пакеты

**Корректность:** ✅ Работает корректно. Публичные пакеты доступны через `nix build .#<имя>`.

### lucerno-internal

**Содержимое:**
```nix
lucerno-internal = builtins.attrNames internalWrappers;
# = [ "qmmp" "reaper" "teamspeak" ]
