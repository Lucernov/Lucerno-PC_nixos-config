#!/usr/bin/env bash
set -euo pipefail

# Каталог конфига (жёстко прописан)
CONFIG_DIR="$HOME/nixos-config"
cd "$CONFIG_DIR" || { echo "❌ Не найден $CONFIG_DIR"; exit 1; }

# Выходной файл
OUTPUT_FILE="$HOME/Promt(Lucerno-PC).txt"

echo "Генерация файла $OUTPUT_FILE..."

# Создаём уникальный временный файл в том же каталоге, что и итоговый файл.
# umask 077 ограничивает права на время создания (без изменения прав существующих файлов).
OUTPUT_DIR="$(dirname -- "$OUTPUT_FILE")"
TMP_FILE="$(umask 077 && mktemp -- "$OUTPUT_DIR/.promt-generate.tmp.XXXXXX")"

cleanup_tmp() {
    # Удаляем только собственный временный файл (и его .bak от sed), если он ещё существует.
    if [[ -n "${TMP_FILE:-}" && -f "$TMP_FILE" ]]; then
        rm -f -- "$TMP_FILE"
    fi
    if [[ -n "${TMP_FILE:-}" && -f "${TMP_FILE}.bak" ]]; then
        rm -f -- "${TMP_FILE}.bak"
    fi
}
trap cleanup_tmp EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Функция для добавления заголовка и содержимого файла
add_section() {
    local title="$1"
    local source_file="$2"

    echo "$title" >> "$TMP_FILE"
    echo "" >> "$TMP_FILE"

    if [[ -f "$source_file" && -r "$source_file" ]]; then
        cat "$source_file" >> "$TMP_FILE"
    else
        echo "# ОШИБКА: Файл $source_file не найден или недоступен для чтения!" >> "$TMP_FILE"
    fi

    echo "" >> "$TMP_FILE"
    echo "" >> "$TMP_FILE"
}

# --- Файлы в корне (перечисляем вручную) ---
add_section "flake.lock" "flake.lock"
add_section "flake.nix" "flake.nix"
add_section "mylib.nix" "mylib.nix"
add_section ".gitignore" ".gitignore"
add_section ".gitattributes" ".gitattributes"
add_section "README.md" "README.md"

# --- Пакеты (pkgs/) ---
echo "# --- Пакеты (pkgs/) ---" >> "$TMP_FILE"
echo "" >> "$TMP_FILE"
while IFS= read -r file; do
    rel_path="${file#./}"
    add_section "$rel_path" "$file"
done < <(find pkgs -type f -name "*.nix" | LC_ALL=C sort)

# --- Модули (modules/) ---
echo "# --- Модули (modules/) ---" >> "$TMP_FILE"
echo "" >> "$TMP_FILE"
while IFS= read -r file; do
    rel_path="${file#./}"
    add_section "$rel_path" "$file"
done < <(find modules -type f -name "*.nix" | LC_ALL=C sort)

# --- Секреты (secrets/) ---
echo "# --- Секреты (secrets/) ---" >> "$TMP_FILE"
echo "" >> "$TMP_FILE"

# secrets.nix — карта секретов (публичные ключи, не секрет)
if [[ -f "secrets/secrets.nix" ]]; then
    add_section "secrets/secrets.nix" "secrets/secrets.nix"
fi

# .age-файлы — зашифрованные, просто перечисляем их наличие
echo "### Список зашифрованных секретов (.age):" >> "$TMP_FILE"
echo "" >> "$TMP_FILE"
find secrets -maxdepth 1 -type f -name "*.age" 2>/dev/null | sort | while read -r f; do
    echo "- $f ($(stat -c%s "$f") байт)" >> "$TMP_FILE"
done
echo "" >> "$TMP_FILE"
echo "" >> "$TMP_FILE"

# [УЛУЧШЕНИЕ] sed -i.bak: если sed упадёт на середине, .bak останется для
# восстановления. Сейчас же rm -f убирает .bak при успехе. Для регенерируемого
# файла некритично, но привычка «никогда не редактировать in-place без бэкапа»
# окупается в долгую.
sed -i.bak '/^$/N;/^\n$/D' "$TMP_FILE"
rm -f -- "${TMP_FILE}.bak"

# Финальная проверка: не попали ли plaintext-секреты.
# Эвристическая проверка известных маркеров, а не гарантия отсутствия секретов.
# Проверяем временный файл до публикации; при совпадении не публикуем его.
if grep -qiE 'AGE-SECRET-KEY-1|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|gho_[A-Za-z0-9]{20,}|ghu_[A-Za-z0-9]{20,}|ghs_[A-Za-z0-9]{20,}|ghr_[A-Za-z0-9]{20,}|-----BEGIN (OPENSSH|RSA|EC|DSA) PRIVATE KEY-----|-----BEGIN PRIVATE KEY-----|-----BEGIN ENCRYPTED PRIVATE KEY-----' "$TMP_FILE"; then
    echo "❌ ОШИБКА: Обнаружен потенциальный plaintext-секрет/приватный ключ (эвристическая проверка)." >&2
    echo "Генерация прервана. Временный файл не опубликован; предыдущий результат не изменён." >&2
    exit 1
else
    grep_rc=$?
    if [[ "$grep_rc" -ne 1 ]]; then
        echo "❌ ОШИБКА: Не удалось выполнить проверку на plaintext-секреты (ошибка проверки)." >&2
        echo "Генерация прервана. Временный файл не опубликован; предыдущий результат не изменён." >&2
        exit 1
    fi
fi

# Публикуем результат атомарно только после успешной генерации и проверки.
mv -- "$TMP_FILE" "$OUTPUT_FILE"
TMP_FILE=""

# Успешное завершение
echo "✅ Готово! Файл создан: $OUTPUT_FILE"
