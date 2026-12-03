#!/usr/bin/env bash
# amnezia-update.sh — обновление конфига AmneziaVPN (импорт сервера из .conf)
#
# Использование: bash ~/nixos-config/dotfiles/scripts/amnezia-update.sh
# Или алиас: amnezia-up
#
# -----------------------------------------------------------------------------
# РУЧНОЕ ОБНОВЛЕНИЕ
# 1. Бэкап и «оживление» конфига
# # бэкап текущего (обязательно -L — разыменовать симлинк)
# cp -L ~/.config/AmneziaVPN.ORG/AmneziaVPN.conf ~/amnezia-old.conf
# Amnezia в автозапуске — закрываем только GUI, сервис (root) не трогаем
# pkill -x AmneziaVPN || true
# # убираем симлинк, кладём обычную записываемую копию
# rm ~/.config/AmneziaVPN.ORG/AmneziaVPN.conf
# install -m600 ~/amnezia-old.conf ~/.config/AmneziaVPN.ORG/AmneziaVPN.conf
#
# 2. Импорт сервера в AmneziaVPN
# -Запусти приложение
# -Добавь сервер через импорт из файла конфигурации → выбери /home/lucerno/111/WARPv2_2026-11-23.conf
# -Подключись, проверь что интернет работает через новый сервер
# -Полностью выйди из приложения (трей → Quit) — иначе конфиг не сбросится на диск
#
# Проверь, что файл изменился:
# stat -c '%y  %s байт' ~/.config/AmneziaVPN.ORG/AmneziaVPN.conf
#
# 3. Перешифровать секрет (постквантовым ключом age ≥ 1.3.0) $PQ_KEY доступен в интерактивном zsh из ~/.zshenv (генерируется в modules/nx_zsh.nix из secrets/keys.nix)
# age -r "$PQ_KEY" \
#     -o ~/nixos-config/secrets/amneziavpn-conf.age \
#     ~/.config/AmneziaVPN.ORG/AmneziaVPN.conf
#
# update
# -----------------------------------------------------------------------------

set -euo pipefail

CONF="$HOME/.config/AmneziaVPN.ORG/AmneziaVPN.conf"
BACKUP="$HOME/.amnezia-backup.conf"
SECRET="$HOME/nixos-config/secrets/amneziavpn-conf.age"
KEYS_NIX="$HOME/nixos-config/secrets/keys.nix"

# ---------- 0. Публичный PQ-ключ (единый источник — secrets/keys.nix) ----------
# Приоритет 1: $PQ_KEY уже в окружении
#   - Если скрипт запущен из интерактивного zsh, переменная приходит из ~/.zshenv (см. modules/nx_zsh.nix) и наследуется через export
#   - Если из cron / systemd / чистого bash — переменной нет
# Приоритет 2: вытащить ключ из secrets/keys.nix через nix eval
#   Это надёжно работает в любом контексте, где доступен nix
if [ -n "${PQ_KEY:-}" ]; then
    PUBKEY="$PQ_KEY"
    echo "🔑 Публичный PQ-ключ: из \$PQ_KEY (унаследован из ~/.zshenv)"
else
    PUBKEY=$(nix eval --raw -f "$KEYS_NIX" admin 2>/dev/null) || {
        echo "❌ Не удалось получить публичный ключ из $KEYS_NIX"
        echo "   Проверь: nix eval --raw -f $KEYS_NIX admin"
        exit 1
    }
    echo "🔑 Публичный PQ-ключ: из $KEYS_NIX"
fi

if [ -z "$PUBKEY" ]; then
    echo "❌ Публичный ключ пуст — проверь $KEYS_NIX"
    exit 1
fi

# ---------- 1. Проверка, что Amnezia (GUI) не запущена ----------
# AmneziaVPN-service (root, parent=PID1) — это фоновый демон, он живёт всегда и конфигу не мешает. Проверяем только GUI
if pgrep -x "AmneziaVPN" >/dev/null 2>&1; then
    echo "⚠  AmneziaVPN (GUI) запущена. Закрой её полностью (трей → Quit) и запусти скрипт снова"
    exit 1
fi

# ---------- 2. Разблокировка конфига ----------
if [ -L "$CONF" ]; then
    echo "🔓 Разблокирую конфиг (снимаю read-only симлинк)..."
    cp -L "$CONF" "$BACKUP"
    rm "$CONF"
    install -m600 "$BACKUP" "$CONF"
    echo "✓ Конфиг теперь writable"
    echo "  Бэкап: $BACKUP"
    echo ""
    echo "📋 Что делать дальше:"
    echo "   1. Запусти AmneziaVPN"
    echo "   2. Импортируй сервер из .conf файла"
    echo "   3. Подключись и проверь работу"
    echo "   4. Выйди из приложения (трей → Quit, НЕ просто закрыть окно!)"
    echo ""
    read -rp "⏎  Нажми Enter когда закончишь..."
else
    echo "✓ Конфиг уже writable (продолжаю)"
fi

# ---------- 3. Проверка, что конфиг изменился ----------
if [ -f "$BACKUP" ]; then
    if cmp -s "$CONF" "$BACKUP"; then
        echo "⚠  Конфиг не изменился — нечего шифровать."
        rm -f "$BACKUP"
        exit 1
    fi
    echo "✓ Конфиг изменился ($(stat -c%s "$CONF") байт)"
fi

# ---------- 4. Шифрование (PQ-ключ) ----------
# age ≥ 1.3.0 корректно работает с ключами `age1pq1...` (ML-KEM-768 + X25519)
# На выходе получится .age-файл с заголовком `-> mlkem768x25519 ...`, совместимый с agenix (он использует системный age при активации)
echo "🔐 Шифрую новый конфиг (PQ-ключ age1pq1...)..."
age -r "$PUBKEY" -o "$SECRET" "$CONF"
echo "✓ Секрет обновлён: $SECRET"

# ---------- 5. Очистка плейнтекста ----------
if [ -f "$BACKUP" ]; then
    shred -u "$BACKUP" 2>/dev/null || rm -f "$BACKUP"
    echo "✓ Бэкап удалён"
fi

# ---------- 6. Коммит и пуш в Git ----------
echo ""
echo "📦 Коммичу изменения в Git..."
cd "$HOME/nixos-config"
git add -A
git commit -m "amneziavpn: обновление конфига $(date '+%Y-%m-%d %H:%M:%S')" || echo "  (нечего коммитить)"

echo "🚀 Пушу в удалёнку..."
git push

# ---------- 7. Пересборка ----------
echo ""
echo "🔨 Пересобираю систему (nh os switch, живой прогресс)..."
nh os switch .#Lucerno-PC

echo ""
echo "✅ Готово! AmneziaVPN обновлена с новым сервером"
echo "   Конфиг снова read-only (через симлинк на /run/agenix/...)"
