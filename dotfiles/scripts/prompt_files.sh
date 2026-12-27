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

# ---------- Проверка выходного файла и каталога назначения ----------
if [[ -L "$OUTPUT_FILE" ]]; then
    echo "❌ Выходной файл является символической ссылкой (обычной или битой): $OUTPUT_FILE" >&2
    exit 1
fi
if [[ -d "$OUTPUT_FILE" ]]; then
    echo "❌ Выходной файл является каталогом: $OUTPUT_FILE" >&2
    exit 1
fi

OUTPUT_DIR="$(dirname -- "$OUTPUT_FILE")"
if [[ ! -d "$OUTPUT_DIR" ]]; then
    echo "❌ Каталог назначения не существует: $OUTPUT_DIR" >&2
    exit 1
fi
if [[ ! -w "$OUTPUT_DIR" ]]; then
    echo "❌ Каталог назначения недоступен для записи: $OUTPUT_DIR" >&2
    exit 1
fi

# Канонизируем OUTPUT_FILE до начала работы
# realpath -m (GNU coreutils): не требует существования файла (OUTPUT_FILE ещё не создан) и разворачивает симлинки/.., чтобы сравнение в цикле было честным при любом способе передачи пути
OUTPUT_REAL=$(realpath -m -- "$OUTPUT_FILE")

# ---------- Временный файл в каталоге назначения ----------
OUTPUT_FILE_MODE=""
if [[ -f "$OUTPUT_FILE" && ! -L "$OUTPUT_FILE" ]]; then
    OUTPUT_FILE_MODE="$(stat -c '%a' -- "$OUTPUT_FILE")"
fi

TMP_FILE="$(mktemp -- "$OUTPUT_DIR/.prompt_files.tmp.XXXXXX")"

cleanup_tmp() {
    # Удаляем только собственный временный файл, если он ещё существует.
    if [[ -n "${TMP_FILE:-}" && -f "$TMP_FILE" ]]; then
        rm -f -- "$TMP_FILE"
    fi
}
trap cleanup_tmp EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ -n "$OUTPUT_FILE_MODE" ]]; then
    chmod -- "$OUTPUT_FILE_MODE" "$TMP_FILE"
else
    # Для нового файла сохраняем прежнюю семантику создания (с учётом текущего umask),
    # а не фиксированные права mktemp (0600).
    current_umask="$(umask)"
    default_mode="$(printf '%03o' "$(( 0666 & ~ (8#$current_umask) ))")"
    chmod -- "$default_mode" "$TMP_FILE"
fi
TMP_REAL="$(realpath -m -- "$TMP_FILE")"

# ---------- Проходим по всем обычным файлам ----------
# Self-exclusion: если OUTPUT_FILE попал в TARGET_DIR, его нельзя включать в собственный вывод — иначе при повторном прогоне файл разрастётся сам собой, а содержимое станет «файл содержит сам себя»
find "$TARGET_DIR" -maxdepth 1 -type f -print0 \
  | sort -z \
  | while IFS= read -r -d '' file; do
      # realpath -m на каждом файле: симлинк и относительный путь → канон
      file_real="$(realpath -m -- "$file")"
      [[ "$file_real" == "$OUTPUT_REAL" ]] && continue
      [[ "$file_real" == "$TMP_REAL" ]] && continue

      filename="$(basename "$file")"
      {
          printf '\n%s\n' "============================================================"
          printf 'FILE: %s\n' "$filename"
          printf '%s\n\n' "============================================================"
          cat "$file"
      } >> "$TMP_FILE"
    done

# ---------- Публикация результата только после успешного сбора ----------
mv -- "$TMP_FILE" "$OUTPUT_FILE"
TMP_FILE=""

echo "Готово! Собрано в: $OUTPUT_FILE"
