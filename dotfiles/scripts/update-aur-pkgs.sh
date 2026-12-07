#!/usr/bin/env bash
# ==============================================================================
# update-aur-pkgs.sh
# Универсальный скрипт для обновления метаданных (version, url, hash) пакетов
# из AUR в файле pkgs/versions.nix.
#
# Стратегия получения хеша:
#   1. Быстрый путь: парсим PKGBUILD из AUR (мгновенно, без скачивания файла)
#   2. Fallback: nix-prefetch-url (если парсинг не удался)
# ==============================================================================
set -euo pipefail

# ========== КОНФИГУРАЦИЯ ==========
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || echo "$HOME/nixos-config")"
VERSIONS_FILE="$REPO_ROOT/pkgs/versions.nix"

if [[ ! -f "$VERSIONS_FILE" ]]; then
    echo "❌ Ошибка: Файл $VERSIONS_FILE не найден!"
    exit 1
fi

# ========== НАСТРОЙКА ПАКЕТОВ ==========
declare -A PKG_AUR_NAME=(
    ["numa-player"]="numaplayer"
    # ["sforzando"]="sforzando"
    # ["another-plugin"]="another-aur"
)

declare -A PKG_URL_TEMPLATE=(
    ["numa-player"]="https://www.studiologic-music.com/api/get-files/NumaPlayer_%s.deb"
    # ["another-plugin"]="https://example.com/%s/another-plugin-%s.zip"
)

# ========== ПРОВЕРКА ЗАВИСИМОСТЕЙ ==========
for cmd in curl jq; do
    if ! command -v "$cmd" &>/dev/null; then
        echo "❌ Ошибка: Необходимая утилита '$cmd' не найдена."
        exit 1
    fi
done

# ========== ФУНКЦИИ ==========

# Получить PKGBUILD из AUR
get_pkgbuild() {
    local aur_name="$1"
    curl -sf "https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h=$aur_name" 2>/dev/null
}

# Извлечь первый sha256-хеш из PKGBUILD (hex-формат)
extract_hash_from_pkgbuild() {
    local pkgbuild_content="$1"

    # Ищем строку sha256sums= и извлекаем первый хеш (64 hex-символа)
    # Поддерживаем форматы: ('hash'), ("hash"), с переносами строк
    local hex_hash
    hex_hash=$(echo "$pkgbuild_content" | grep -oP '(?<=sha256sums=)[^\)]+' | \
               grep -oP '[a-f0-9]{64}' | head -1)

    echo "$hex_hash"
}

# Конвертировать hex-хеш в SRI-формат (sha256-...)
hex_to_sri() {
    local hex_hash="$1"

    # Пробуем nix hash convert (если доступен)
    if command -v nix &>/dev/null; then
        nix hash convert --hash-algo sha256 --from base16 --to sri "$hex_hash" 2>/dev/null && return 0
    fi

    # Fallback: python3
    if command -v python3 &>/dev/null; then
        python3 -c "import base64, sys; print('sha256-' + base64.b64encode(bytes.fromhex(sys.argv[1])).decode())" "$hex_hash" 2>/dev/null && return 0
    fi

    # Fallback: xxd + base64
    if command -v xxd &>/dev/null && command -v base64 &>/dev/null; then
        echo -n "$hex_hash" | xxd -r -p | base64 | tr -d '\n' | sed 's/^/sha256-/' && return 0
    fi

    return 1
}

# Получить хеш через nix-prefetch-url (fallback)
get_hash_via_prefetch() {
    local url="$1"

    echo -n "      ⏳ Скачивание через nix-prefetch-url... "

    # Перенаправляем stderr в stdout для видимого прогресса
    local prefetch_output
    prefetch_output=$(nix-prefetch-url "$url" 2>&1) || {
        echo "❌ Ошибка nix-prefetch-url"
        return 1
    }

    local hash
    hash=$(echo "$prefetch_output" | grep -oE 'sha256-[a-zA-Z0-9+/=]+' | head -1)

    if [[ -z "$hash" ]]; then
        echo "❌ Хеш не найден в выводе"
        return 1
    fi

    echo "✅"
    echo "$hash"
}

# ========== ОСНОВНОЙ ЦИКЛ ==========
echo "🚀 Начинаем обновление пакетов из AUR..."
echo "========================================================================"

UPDATED_COUNT=0

for nix_name in "${!PKG_AUR_NAME[@]}"; do
    aur_name="${PKG_AUR_NAME[$nix_name]}"
    url_template="${PKG_URL_TEMPLATE[$nix_name]}"

    echo -e "\n🔍 Проверка: \e[1m$aur_name\e[0m (Nix: $nix_name)"

    # Проверяем, что блок пакета существует в versions.nix
    if ! grep -q "^  $nix_name = {" "$VERSIONS_FILE"; then
        echo "   ⚠️  Блок '$nix_name' не найден в versions.nix. Добавьте его сначала."
        continue
    fi

    # 1. Запрос к AUR RPC API для получения версии
    RESPONSE=$(curl -sf "https://aur.archlinux.org/rpc/?v=5&type=info&arg[]=$aur_name") || {
        echo "   ⚠️  Не удалось связаться с AUR. Пропускаем."
        continue
    }

    NEW_VERSION=$(echo "$RESPONSE" | jq -r '.results[0].Version // empty')

    if [[ -z "$NEW_VERSION" ]]; then
        echo "   ⚠️  Пакет '$aur_name' не найден в AUR. Пропускаем."
        continue
    fi

    # Отрезаем pkgrel (номер пересборки)
    CLEAN_VERSION="${NEW_VERSION%%-[0-9]*}"

    # Проверяем, версия уже актуальна?
    CURRENT_VERSION=$(sed -n "/^  $nix_name = {/,/^  };/{ s/.*version *= *\"\([^\"]*\)\".*/\1/p }" "$VERSIONS_FILE")

    if [[ "$CLEAN_VERSION" == "$CURRENT_VERSION" ]]; then
        echo "   ✅ Версия актуальна ($CLEAN_VERSION), пропускаем."
        continue
    fi

    # 2. Формирование URL
    NEW_URL="${url_template//%s/$CLEAN_VERSION}"
    echo "   📦 AUR версия: $NEW_VERSION → чистая: $CLEAN_VERSION"
    echo "   🔗 URL: $NEW_URL"

    # 3. Получение хеша (двухуровневая стратегия)
    echo "   🔐 Получение хеша..."
    NEW_HASH=""

    # Уровень 1: парсим PKGBUILD (быстро)
    echo -n "      📄 Парсинг PKGBUILD... "
    PKGBUILD_CONTENT=$(get_pkgbuild "$aur_name") || {
        echo "❌ Не удалось скачать PKGBUILD"
        PKGBUILD_CONTENT=""
    }

    if [[ -n "$PKGBUILD_CONTENT" ]]; then
        HEX_HASH=$(extract_hash_from_pkgbuild "$PKGBUILD_CONTENT")

        if [[ -n "$HEX_HASH" ]]; then
            echo "✅ (hex: ${HEX_HASH:0:16}...)"
            echo -n "      🔄 Конвертация в SRI... "
            NEW_HASH=$(hex_to_sri "$HEX_HASH") || {
                echo "❌ Не удалось конвертировать"
                NEW_HASH=""
            }

            if [[ -n "$NEW_HASH" ]]; then
                echo "✅ ($NEW_HASH)"
            fi
        else
            echo "⚠️  Хеш не найден в PKGBUILD"
        fi
    fi

    # Уровень 2: fallback на nix-prefetch-url (если уровень 1 не сработал)
    if [[ -z "$NEW_HASH" ]]; then
        echo "      ⚠️  Используем fallback: nix-prefetch-url"
        if ! command -v nix-prefetch-url &>/dev/null; then
            echo "   ❌ Ошибка: nix-prefetch-url не найден, а парсинг PKGBUILD не удался."
            continue
        fi
        NEW_HASH=$(get_hash_via_prefetch "$NEW_URL") || {
            echo "   ❌ Не удалось получить хеш через nix-prefetch-url. Пропускаем."
            continue
        }
    fi

    # 4. Точечное обновление versions.nix
    echo "   📝 Обновление $VERSIONS_FILE..."
    sed -i "/^  $nix_name = {/,/^  };/ s/version *= *\"[^\"]*\";/version = \"$CLEAN_VERSION\";/" "$VERSIONS_FILE"
    sed -i "/^  $nix_name = {/,/^  };/ s|url *= *\"[^\"]*\";|url = \"$NEW_URL\";|" "$VERSIONS_FILE"
    sed -i "/^  $nix_name = {/,/^  };/ s/hash *= *\"[^\"]*\";/hash = \"$NEW_HASH\";/" "$VERSIONS_FILE"

    UPDATED_COUNT=$((UPDATED_COUNT + 1))
done

echo "========================================================================"
if [[ $UPDATED_COUNT -gt 0 ]]; then
    echo "🎉 Успешно обновлено пакетов: $UPDATED_COUNT"
    echo ""
    echo "👉 Следующие шаги:"
    echo "   1. git diff pkgs/versions.nix"
    echo "   2. nixfmt pkgs/versions.nix"
    echo "   3. local-up"
    echo "   4. sync"
else
    echo "ℹ️  Все пакеты актуальны."
fi
