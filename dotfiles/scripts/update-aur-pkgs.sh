#!/usr/bin/env bash
# ==============================================================================
# update-aur-pkgs.sh
# Универсальный скрипт для обновления метаданных (version, url, hash) пакетов,
# которые берутся из AUR, в файле pkgs/versions.nix.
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
)

declare -A PKG_URL_TEMPLATE=(
    ["numa-player"]="https://www.studiologic-music.com/api/get-files/NumaPlayer_%s.deb"
)

# ========== ПРОВЕРКА ЗАВИСИМОСТЕЙ ==========
for cmd in curl jq nix-prefetch-url; do
    if ! command -v "$cmd" &>/dev/null; then
        echo "❌ Ошибка: Необходимая утилита '$cmd' не найдена."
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

    # 0. Проверяем, что блок пакета существует в versions.nix
    if ! grep -q "^  $nix_name = {" "$VERSIONS_FILE"; then
        echo "   ⚠️  Блок '$nix_name' не найден в versions.nix. Добавьте его сначала."
        continue
    fi

    # 1. Запрос к AUR RPC API
    RESPONSE=$(curl -sf "https://aur.archlinux.org/rpc/?v=5&type=info&arg[]=$aur_name") || {
        echo "   ⚠️  Не удалось связаться с AUR. Пропускаем."
        continue
    }
    NEW_VERSION=$(echo "$RESPONSE" | jq -r '.results[0].Version // empty')

    if [[ -z "$NEW_VERSION" ]]; then
        echo "   ⚠️  Пакет '$aur_name' не найден в AUR. Пропускаем."
        continue
    fi

    # 2. Очистка версии (отрезаем pkgrel)
    CLEAN_VERSION="${NEW_VERSION%%-[0-9]*}"

    # 3. Быстрая проверка: версия уже актуальна?
    CURRENT_VERSION=$(sed -n "/^  $nix_name = {/,/^  };/{ s/.*version *= *\"\([^\"]*\)\".*/\1/p }" "$VERSIONS_FILE")

    if [[ "$CLEAN_VERSION" == "$CURRENT_VERSION" ]]; then
        echo "   ✅ Версия актуальна ($CLEAN_VERSION), пропускаем."
        continue
    fi

    # 4. Формирование URL (bash-подстановка вместо printf — безопаснее)
    NEW_URL="${url_template//%s/$CLEAN_VERSION}"
    echo "   📦 AUR версия: $NEW_VERSION → чистая: $CLEAN_VERSION"
    echo "   🔗 URL: $NEW_URL"

    # 5. Вычисление хеша
    echo -n "   ⏳ Вычисление хеша... "
    PREFETCH_OUTPUT=$(nix-prefetch-url "$NEW_URL" 2>&1) || {
        echo "❌ Ошибка nix-prefetch-url:"
        echo "$PREFETCH_OUTPUT" | tail -3 | sed 's/^/      /'
        continue
    }

    NEW_HASH=$(echo "$PREFETCH_OUTPUT" | grep -oE 'sha256-[a-zA-Z0-9+/=]+' | head -1)
    if [[ -z "$NEW_HASH" ]]; then
        echo "❌ Хеш не найден в выводе."
        echo "$PREFETCH_OUTPUT" | tail -3 | sed 's/^/      /'
        continue
    fi
    echo "✅ Успешно ($NEW_HASH)"

    # 6. Точечное обновление versions.nix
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
