#!/usr/bin/env bash
# ==============================================================================
# update-aur-pkgs.sh
# Универсальный скрипт для обновления метаданных (version, url, hash) пакетов,
# которые берутся из AUR, в файле pkgs/versions.nix.
# ==============================================================================

set -o pipefail

# ========== КОНФИГУРАЦИЯ ==========
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || echo "$HOME/nixos-config")"
VERSIONS_FILE="$REPO_ROOT/pkgs/versions.nix"

# Проверка наличия файла
if [[ ! -f "$VERSIONS_FILE" ]]; then
    echo "❌ Ошибка: Файл $VERSIONS_FILE не найден!"
    exit 1
fi

# ========== НАСТРОЙКА ПАКЕТОВ ==========
# Добавляйте новые пакеты сюда.
# Ключ массива = имя в versions.nix
# Значение = имя пакета в AUR
declare -A PKG_AUR_NAME=(
    ["numa-player"]="numaplayer"
    # ["sforzando"]="sforzando"          # Пример: если бы он был в AUR
    # ["another-plugin"]="another-aur"   # Пример добавления нового
)

# Шаблон URL для каждого пакета. Используйте %s там, где должна быть версия.
# printf безопасно подставит версию на место %s. Если версия нужна дважды, используйте %s дважды.
declare -A PKG_URL_TEMPLATE=(
    ["numa-player"]="https://www.studiologic-music.com/api/get-files/NumaPlayer_%s.deb"
    # ["another-plugin"]="https://example.com/%s/another-plugin-%s.zip"
)

# ========== ПРОВЕРКА ЗАВИСИМОСТЕЙ ==========
for cmd in curl jq nix-prefetch-url; do
    if ! command -v "$cmd" &> /dev/null; then
        echo "❌ Ошибка: Необходимая утилита '$cmd' не найдена. Установите её."
        exit 1
    fi
done

echo "🚀 Начинаем обновление пакетов из AUR..."
echo "========================================================================"

UPDATED_COUNT=0

# ========== ОСНОВНОЙ ЦИКЛ ==========
for nix_name in "${!PKG_AUR_NAME[@]}"; do
    aur_name="${PKG_AUR_NAME[$nix_name]}"
    url_template="${PKG_URL_TEMPLATE[$nix_name]}"

    echo -e "\n🔍 Проверка: \e[1m$aur_name\e[0m (Nix: $nix_name)"

    # 1. Запрос к AUR RPC API
    RESPONSE=$(curl -s "https://aur.archlinux.org/rpc/?v=5&type=info&arg[]=$aur_name")
    NEW_VERSION=$(echo "$RESPONSE" | jq -r '.results[0].Version')

    if [[ "$NEW_VERSION" == "null" || -z "$NEW_VERSION" ]]; then
        echo "   ⚠️  Не удалось получить версию из AUR. Пропускаем."
        continue
    fi

    # 2. Формирование URL
    NEW_URL=$(printf "$url_template" "$NEW_VERSION")
    echo "   📦 Найдена версия: $NEW_VERSION"
    echo "   🔗 URL: $NEW_URL"

    # 3. Вычисление хеша
    echo -n "   ⏳ Вычисление хеша... "
    # nix-prefetch-url пишет в stderr, поэтому перенаправляем 2>&1 и ищем паттерн sha256-...
    NEW_HASH=$(nix-prefetch-url "$NEW_URL" 2>&1 | grep -oE 'sha256-[a-zA-Z0-9+/=]+')

    if [[ -z "$NEW_HASH" ]]; then
        echo "❌ Не удалось вычислить хеш (возможно, URL недоступен или изменился формат). Пропускаем."
        continue
    fi
    echo "✅ Успешно ($NEW_HASH)"

    # 4. Точечное обновление versions.nix
    # Адресация "/$nix_name = {/,/};/" гарантирует, что мы меняем только этот блок
    echo "   📝 Обновление $VERSIONS_FILE..."

    # Обновляем version
    sed -i "/$nix_name = {/,/};/ s/version *= *\"[^\"]*\";/version = \"$NEW_VERSION\";/" "$VERSIONS_FILE"
    # Обновляем url (используем | как разделитель sed, чтобы не экранировать / в URL)
    sed -i "/$nix_name = {/,/};/ s|url *= *\"[^\"]*\";|url = \"$NEW_URL\";|" "$VERSIONS_FILE"
    # Обновляем hash
    sed -i "/$nix_name = {/,/};/ s/hash *= *\"[^\"]*\";/hash = \"$NEW_HASH\";/" "$VERSIONS_FILE"

    ((UPDATED_COUNT++))
done

echo "========================================================================"
if [[ $UPDATED_COUNT -gt 0 ]]; then
    echo "🎉 Успешно обновлено пакетов: $UPDATED_COUNT"
    echo ""
    echo "👉 Следующие шаги:"
    echo "   1. Проверьте изменения: git diff pkgs/versions.nix"
    echo "   2. Отформатируйте файл (опционально): nixfmt pkgs/versions.nix"
    echo "   3. Примените конфигурацию: local-up"
    echo "   4. Закоммитьте изменения: sync"
else
    echo "ℹ️  Обновлений не требуется или все пакеты проверены без изменений."
fi
