#!/usr/bin/env bash
set -euo pipefail

# Скрипт собирает содержимое всех файлов из указанной директории
# в один текстовый файл с заголовками.

TARGET_DIR="${1:-.}"                       # По умолчанию — текущая директория
OUTPUT_FILE="${2:-$HOME/all_pkgs.txt}"     # По умолчанию — домашняя директория

# Очищаем/создаём выходной файл
> "$OUTPUT_FILE"

# Проходим по всем обычным файлам (не каталогам)
find "$TARGET_DIR" -maxdepth 1 -type f -print0 | sort -z | while IFS= read -r -d '' file; do
    filename="$(basename "$file")"
    {
        printf '\n%s\n' "============================================================"
        printf 'FILE: %s\n' "$filename"
        printf '%s\n\n' "============================================================"
        cat "$file"
    } >> "$OUTPUT_FILE"
done

echo "Готово! Собрано в: $OUTPUT_FILE"
