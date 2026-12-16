#!/usr/bin/env bash
set -euo pipefail

# Каталог конфига (жёстко прописан)
CONFIG_DIR="$HOME/nixos-config"
cd "$CONFIG_DIR" || { echo "❌ Не найден $CONFIG_DIR"; exit 1; }

# Выходной файл
OUTPUT_FILE="$HOME/Promt(Lucerno-PC).txt"

echo "Генерация файла $OUTPUT_FILE..."

# Создаем/перезаписываем файл
> "$OUTPUT_FILE"

# Функция для добавления заголовка и содержимого файла
add_section() {
    local title="$1"
    local source_file="$2"

    echo "$title" >> "$OUTPUT_FILE"
    echo "" >> "$OUTPUT_FILE"

    if [[ -f "$source_file" && -r "$source_file" ]]; then
        cat "$source_file" >> "$OUTPUT_FILE"
    else
        echo "# ОШИБКА: Файл $source_file не найден или недоступен для чтения!" >> "$OUTPUT_FILE"
    fi

    echo "" >> "$OUTPUT_FILE"
    echo "" >> "$OUTPUT_FILE"
}

# --- Файлы в корне (перечисляем вручную) ---
add_section "flake.lock" "flake.lock"
add_section "flake.nix" "flake.nix"
add_section "mylib.nix" "mylib.nix"
add_section ".gitignore" ".gitignore"
add_section ".gitattributes" ".gitattributes"
add_section "README.md" "README.md"

# --- Пакеты (pkgs/) ---
echo "# --- Пакеты (pkgs/) ---" >> "$OUTPUT_FILE"
echo "" >> "$OUTPUT_FILE"
while IFS= read -r file; do
    rel_path="${file#./}"
    add_section "$rel_path" "$file"
done < <(find pkgs -type f -name "*.nix" | LC_ALL=C sort)

# --- Модули (modules/) ---
echo "# --- Модули (modules/) ---" >> "$OUTPUT_FILE"
echo "" >> "$OUTPUT_FILE"
while IFS= read -r file; do
    rel_path="${file#./}"
    add_section "$rel_path" "$file"
done < <(find modules -type f -name "*.nix" | LC_ALL=C sort)

# --- Секреты (secrets/) ---
echo "# --- Секреты (secrets/) ---" >> "$OUTPUT_FILE"
echo "" >> "$OUTPUT_FILE"

# secrets.nix — карта секретов (публичные ключи, не секрет)
if [[ -f "secrets/secrets.nix" ]]; then
    add_section "secrets/secrets.nix" "secrets/secrets.nix"
fi

# .age-файлы — зашифрованные, просто перечисляем их наличие
echo "### Список зашифрованных секретов (.age):" >> "$OUTPUT_FILE"
echo "" >> "$OUTPUT_FILE"
find secrets -maxdepth 1 -type f -name "*.age" 2>/dev/null | sort | while read -r f; do
    echo "- $f ($(stat -c%s "$f") байт)" >> "$OUTPUT_FILE"
done
echo "" >> "$OUTPUT_FILE"
echo "" >> "$OUTPUT_FILE"

# [УЛУЧШЕНИЕ] sed -i.bak: если sed упадёт на середине, .bak останется для
# восстановления. Сейчас же rm -f убирает .bak при успехе. Для регенерируемого
# файла некритично, но привычка «никогда не редактировать in-place без бэкапа»
# окупается в долгую.
sed -i.bak '/^$/N;/^\n$/D' "$OUTPUT_FILE"
rm -f "$OUTPUT_FILE.bak"

# Финальная проверка: не попали ли plaintext-секреты
if grep -qiE 'AGE-SECRET-KEY-1|ghp_[A-Za-z0-9]{20}|BEGIN OPENSSH PRIVATE KEY' "$OUTPUT_FILE"; then
    echo "❌ ОШИБКА: В тексте найден plaintext-секрет!"
    echo "Не отдавайте его никому. Файл: $OUTPUT_FILE"
    exit 1
fi

# Успешное завершение
echo "✅ Готово! Файл создан: $OUTPUT_FILE"
