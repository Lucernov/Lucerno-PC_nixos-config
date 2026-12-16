#!/usr/bin/env bash
# prompt_files.sh — собрать содержимое всех файлов из каталога
# в один текстовый файл с заголовками
#
# Использование:
#   prompt_files.sh [TARGET_DIR] [OUTPUT_FILE]
#   pfiles [TARGET_DIR] [OUTPUT_FILE]          # через алиас из modules/aliases.nix
#
# Аргументы:
#   TARGET_DIR   — каталог, файлы из которого нужно собрать
#                  (по умолчанию — текущая директория «.»)
#   OUTPUT_FILE  — куда записать результат
#                  (по умолчанию — $HOME/all_files.txt)
#
# Примеры (через алиас `pfiles`):
#   # Все файлы из текущего каталога → ~/all_files.txt
#   pfiles
#
#   # Собрать modules/ из любого места (абсолютным путём)
#   pfiles ~/nixos-config/modules
#
#   # Явно указать выходной файл
#   pfiles ~/nixos-config/modules ~/modules.txt
#
# Примеры (напрямую, без алиаса — например из cron/скрипта):
#   bash ~/nixos-config/dotfiles/scripts/prompt_files.sh ~/nixos-config/pkgs /tmp/pkgs-prompt.txt
#
# Замечания:
#   • Берутся только обычные файлы (не рекурсивно, -maxdepth 1, не каталоги)
#   • Порядок детерминированный: сортировка по имени (sort -z, NUL-safe)
#   • Имена файлов с пробелами/спецсимволами обрабатываются корректно благодаря -print0 / read -d ''
#   • Выходной файл перезаписывается (не дозаписывается)
#   • Если OUTPUT_FILE лежит внутри TARGET_DIR — он исключается из выборки

set -euo pipefail

TARGET_DIR="${1:-.}"                       # По умолчанию — текущая директория
OUTPUT_FILE="${2:-$HOME/all_files.txt}"     # По умолчанию — домашняя директория

# ---------- Валидация входа ----------
[[ -d "$TARGET_DIR" ]] || { echo "❌ Нет каталога: $TARGET_DIR" >&2; exit 1; }
[[ -r "$TARGET_DIR" ]] || { echo "❌ Каталог не читается: $TARGET_DIR" >&2; exit 1; }

# Канонизируем OUTPUT_FILE до начала работы
# realpath -m (GNU coreutils): не требует существования файла (OUTPUT_FILE ещё не создан) и разворачивает симлинки/.., чтобы сравнение в цикле было честным при любом способе передачи пути
OUTPUT_REAL=$(realpath -m -- "$OUTPUT_FILE")

# ---------- Очищаем/создаём выходной файл ----------
> "$OUTPUT_FILE"

# ---------- Проходим по всем обычным файлам ----------
# Self-exclusion: если OUTPUT_FILE попал в TARGET_DIR, его нельзя включать в собственный вывод — иначе при повторном прогоне файл разрастётся сам собой, а содержимое станет «файл содержит сам себя»
find "$TARGET_DIR" -maxdepth 1 -type f -print0 \
  | sort -z \
  | while IFS= read -r -d '' file; do
      # realpath -m на каждом файле: симлинк и относительный путь → канон
      [[ "$(realpath -m -- "$file")" == "$OUTPUT_REAL" ]] && continue

      filename="$(basename "$file")"
      {
          printf '\n%s\n' "============================================================"
          printf 'FILE: %s\n' "$filename"
          printf '%s\n\n' "============================================================"
          cat "$file"
      } >> "$OUTPUT_FILE"
    done

echo "Готово! Собрано в: $OUTPUT_FILE"
