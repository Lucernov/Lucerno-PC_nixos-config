#!/usr/bin/env bash
# dotfiles/scripts/upgrade.sh
# Осознанное обновление NixOS: backup -> update -> check -> build -> local commit -> switch -> push.

set -Eeuo pipefail

# -----------------------------------------------------------------------------
# 1. Рабочий каталог и основные параметры
# -----------------------------------------------------------------------------
# Скрипт всегда работает из основного репозитория, независимо от того,
# из какого каталога пользователь вызвал команду upgrade.
cd "$HOME/nixos-config" || {
    echo "❌ Не удалось перейти в $HOME/nixos-config" >&2
    exit 1
}

# Убеждаемся, что каталог действительно является Git-репозиторием.
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "❌ $HOME/nixos-config не является Git-репозиторием" >&2
    exit 1
fi

# Имя конфигурации NixOS, которую нужно собрать и переключить.
HOST="Lucerno-PC"

# Каталог для резервных копий flake.lock.
BACKUP_DIR="/mnt/archiv/backups/NIXOS OLD config"
LOCK_FILE="$PWD/flake.lock"

# Состояние, используемое обработчиком ошибок.
LOCK_BACKUP=""
RESTORE_LOCK=false
COMMIT_CREATED=false
SYSTEM_SWITCHED=false
PREVIOUS_HEAD=""

# -----------------------------------------------------------------------------
# 2. Служебные функции
# -----------------------------------------------------------------------------

# Возвращает дату и время в локальном часовом поясе системы.
timestamp() {
    date '+%Y-%m-%d %H:%M:%S'
}

# Единый способ завершить скрипт с сообщением об ошибке.
fail() {
    echo "❌ $*" >&2
    exit 1
}

# Восстанавливает исходный lock и убирает только тот локальный коммит,
# который этот запуск скрипта сам создал перед switch.
rollback_before_switch() {
    local exit_code=$?
    trap - EXIT

    if [[ "$RESTORE_LOCK" == true && "$SYSTEM_SWITCHED" != true ]]; then
        echo
        echo "⚠️ Обновление не завершилось успешным переключением системы."
        echo "   Восстанавливаю исходный flake.lock..."

        # Сначала возвращаем содержимое lock-файла из проверенной резервной копии.
        local restore_tmp="${LOCK_FILE}.restore.$$"
        if cp -p -- "$LOCK_BACKUP" "$restore_tmp" && mv -f -- "$restore_tmp" "$LOCK_FILE"; then
            echo "✅ Исходный flake.lock восстановлен."
        else
            rm -f -- "$restore_tmp"
            echo "❌ Не удалось восстановить flake.lock автоматически!" >&2
            echo "   Резервная копия: $LOCK_BACKUP" >&2
            exit_code=1
        fi

        # Возвращаем ветку и индекс к исходному HEAD. Это также убирает
        # возможный staged flake.lock, если git commit не удался.
        # Используется --mixed, НЕ --hard: рабочие файлы не удаляются.
        # Это безопасно здесь, потому что перед запуском проверено чистое
        # рабочее дерево, а до switch скрипт меняет только flake.lock.
        if [[ -n "$PREVIOUS_HEAD" ]]; then
            if git reset --mixed "$PREVIOUS_HEAD"; then
                if [[ "$COMMIT_CREATED" == true ]]; then
                    echo "✅ Временный коммит обновления отменён; исходная история Git восстановлена."
                else
                    echo "✅ Индекс Git возвращён к исходному состоянию."
                fi
            else
                echo "❌ Не удалось вернуть Git к исходному состоянию автоматически." >&2
                echo "   Исходный HEAD: $PREVIOUS_HEAD" >&2
                echo "   Проверь git status и историю Git вручную." >&2
                exit_code=1
            fi
        fi

        echo "   Резервная копия сохранена: $LOCK_BACKUP"
        echo "   Push не выполнялся."
    fi

    exit "$exit_code"
}
trap rollback_before_switch EXIT

# -----------------------------------------------------------------------------
# 3. Проверка инструментов и исходного состояния Git
# -----------------------------------------------------------------------------
for cmd in git nix nh date cp mv cmp; do
    command -v "$cmd" >/dev/null 2>&1 || fail "Не найдена необходимая команда: $cmd"
done

[[ -f "$LOCK_FILE" ]] || fail "Не найден файл $LOCK_FILE"

# Не начинаем обновление, если в репозитории есть изменения пользователя.
# Это защищает их от случайного попадания в коммит и упрощает безопасный откат.
if [[ -n "$(git status --porcelain --untracked-files=all)" ]]; then
    echo "❌ Git-репозиторий содержит незакоммиченные или неотслеживаемые изменения."
    echo "   Сначала проверь и сохрани их самостоятельно. upgrade ничего не будет добавлять или удалять."
    git status --short
    exit 1
fi

# Определяем текущую ветку и её upstream.
UPSTREAM="$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)" || \
    fail "У текущей Git-ветки нет upstream. Сначала настрой отслеживание remote."

# Получаем актуальное состояние remote. Если сети нет, новый upgrade не начинаем.
if ! git fetch --quiet; then
    fail "Не удалось выполнить git fetch. Проверь сеть и remote; обновление отменено."
fi

# Проверяем, не разошлись ли локальная ветка и remote.
read -r AHEAD BEHIND < <(git rev-list --left-right --count "HEAD...$UPSTREAM")

if [[ "$BEHIND" != "0" ]]; then
    fail "В remote есть новые коммиты ($BEHIND), которых нет локально. Сначала синхронизируй ветку вручную."
fi

# Если предыдущий upgrade переключил систему, но push не удался, локальный
# upgrade-коммит останется впереди remote. Разрешаем автоматически отправить
# только такие ожидающие upgrade-коммиты, которые меняют исключительно flake.lock.
if [[ "$AHEAD" != "0" ]]; then
    echo "ℹ️ Найдены локальные коммиты, ещё не отправленные в $UPSTREAM."

    while IFS= read -r pending_commit; do
        [[ -n "$pending_commit" ]] || continue
        pending_subject="$(git log -1 --format=%s "$pending_commit")"
        pending_files="$(git diff-tree --no-commit-id --name-only -r "$pending_commit")"

        if [[ "$pending_subject" != chore\(nixos\):\ system\ upgrade\ * || "$pending_files" != "flake.lock" ]]; then
            fail "Есть неотправленные коммиты, не созданные upgrade для flake.lock. Сначала разберись с Git вручную."
        fi
    done < <(git rev-list "$UPSTREAM..HEAD")

    echo "🔄 Пытаюсь отправить предыдущий успешный upgrade-коммит..."
    if ! git push; then
        fail "Не удалось отправить предыдущий upgrade-коммит. Текущий upgrade не начат; позже повтори git push."
    fi

    echo "✅ Предыдущий upgrade-коммит отправлен."
fi

# После возможной отправки убеждаемся, что локальная ветка и remote совпадают.
git fetch --quiet || fail "Не удалось повторно проверить remote после push."
read -r AHEAD BEHIND < <(git rev-list --left-right --count "HEAD...$UPSTREAM")
if [[ "$AHEAD" != "0" || "$BEHIND" != "0" ]]; then
    fail "Локальная ветка и remote не синхронизированы (ahead=$AHEAD, behind=$BEHIND)."
fi

echo "✅ Git-репозиторий чистый и синхронизирован с $UPSTREAM."

# Запоминаем исходный коммит. Он понадобится, если switch не завершится.
PREVIOUS_HEAD="$(git rev-parse HEAD)"

# -----------------------------------------------------------------------------
# 4. Резервная копия исходного flake.lock
# -----------------------------------------------------------------------------
mkdir -p -- "$BACKUP_DIR" || fail "Не удалось создать каталог резервных копий: $BACKUP_DIR"

# Сначала используем привычный формат flake-ГГГГ-ММ-ДД.lock.
# Если такой файл уже есть, добавляем время; существующие копии не перезаписываем.
BACKUP_NAME="flake-$(date '+%Y-%m-%d').lock"
LOCK_BACKUP="$BACKUP_DIR/$BACKUP_NAME"

if [[ -e "$LOCK_BACKUP" ]]; then
    BACKUP_STAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
    BACKUP_INDEX=0
    while :; do
        if [[ "$BACKUP_INDEX" -eq 0 ]]; then
            BACKUP_NAME="flake-${BACKUP_STAMP}.lock"
        else
            BACKUP_NAME="flake-${BACKUP_STAMP}-${BACKUP_INDEX}.lock"
        fi
        LOCK_BACKUP="$BACKUP_DIR/$BACKUP_NAME"
        [[ -e "$LOCK_BACKUP" ]] || break
        BACKUP_INDEX=$((BACKUP_INDEX + 1))
    done
fi

cp -p -- "$LOCK_FILE" "$LOCK_BACKUP" || fail "Не удалось скопировать flake.lock в архив"
cmp -s -- "$LOCK_FILE" "$LOCK_BACKUP" || fail "Резервная копия flake.lock не прошла проверку целостности"

# С этого момента при ошибке до успешного switch восстанавливаем исходный lock.
RESTORE_LOCK=true

echo "✅ Резервная копия создана: $LOCK_BACKUP"

# -----------------------------------------------------------------------------
# 5. Обновление Flake inputs
# -----------------------------------------------------------------------------
echo
echo "🔄 Обновляю Flake inputs..."
nix flake update

echo
echo "📋 Изменения в flake.lock:"
if git diff --quiet -- flake.lock; then
    echo "   flake.lock не изменился."
else
    git --no-pager diff -- flake.lock
fi

# Обновление остаётся осознанным: пользователь просматривает diff и подтверждает
# продолжение до проверки, сборки и применения новой конфигурации.
if [[ ! -t 0 ]]; then
    fail "Для подтверждения нужен интерактивный терминал. Запусти upgrade из консоли."
fi

read -r -p $'Продолжить проверку, сборку и переключение системы? [y/N] ' CONFIRM
case "$CONFIRM" in
    y|Y|yes|YES|д|Д|да|ДА) ;;
    *)
        echo "ℹ️ Обновление отменено. Исходный flake.lock будет восстановлен."
        exit 0
        ;;
esac

# -----------------------------------------------------------------------------
# 6. Preflight: проверка Flake
# -----------------------------------------------------------------------------
echo
echo "🔎 Проверяю Flake (nix flake check --no-build)..."
nix flake check --no-build

# -----------------------------------------------------------------------------
# 7. Предварительная сборка системы
# -----------------------------------------------------------------------------
# Сборка до switch позволяет обнаружить ошибки evaluation/build, не затрагивая
# текущую активную систему. --no-link не создаёт result-ссылку в репозитории.
echo
echo "🏗️ Собираю конфигурацию NixOS: $HOST..."
nix build --no-link --show-trace ".#nixosConfigurations.${HOST}.config.system.build.toplevel"

# -----------------------------------------------------------------------------
# 8. Локальный Git-коммит ДО переключения системы
# -----------------------------------------------------------------------------
# Новый lock фиксируется локально до возможного перезапуска сети при switch.
# В сообщении коммита указываются дата и время запуска в локальном часовом поясе.
# --only flake.lock гарантирует, что в коммит попадёт только этот файл.
if ! git diff --quiet HEAD -- flake.lock; then
    COMMIT_DATE="$(timestamp)"
    COMMIT_MSG="chore(nixos): system upgrade ${COMMIT_DATE}"

    echo
    echo "📝 Создаю локальный Git-коммит:"
    echo "   $COMMIT_MSG"

    git add -- flake.lock
    if git commit --only flake.lock -m "$COMMIT_MSG"; then
        COMMIT_CREATED=true
        echo "✅ Новый flake.lock сохранён локальным коммитом."
    else
        fail "Не удалось создать локальный коммит flake.lock. Переключение отменено."
    fi
else
    echo "ℹ️ flake.lock не изменился — отдельный Git-коммит не нужен."
fi

# -----------------------------------------------------------------------------
# 9. Переключение системы
# -----------------------------------------------------------------------------
# Inputs уже обновлены, проверены и собраны. Поэтому nh запускается без --update.
echo
echo "🚀 Переключаю систему..."
nh os switch

# После успешного возврата nh считаем новую конфигурацию применённой.
# С этого момента lock и локальный коммит сохраняем даже при проблеме с сетью.
SYSTEM_SWITCHED=true
RESTORE_LOCK=false

# -----------------------------------------------------------------------------
# 10. Push ПОСЛЕ успешного переключения
# -----------------------------------------------------------------------------
# Если switch перезапустил сеть и push не удался, это не отменяет успешное
# обновление: коммит уже сохранён локально. Следующий запуск upgrade попробует
# отправить такой ожидающий upgrade-коммит перед началом нового обновления.
if [[ "$COMMIT_CREATED" == true ]]; then
    echo
    echo "📡 Отправляю локальный upgrade-коммит в remote..."
    if git push; then
        echo "✅ Git-коммит отправлен в $UPSTREAM."
    else
        echo "⚠️ Система успешно обновлена, но git push не удался."
        echo "   Локальный коммит сохранён: $COMMIT_MSG"
        echo "   Когда сеть восстановится, выполни: cd '$HOME/nixos-config' && git push"
        echo "   Следующий запуск upgrade также попробует отправить этот коммит автоматически."
    fi
else
    echo "ℹ️ Новый flake.lock-коммит не создавался; отправлять нечего."
fi

echo
echo "🎉 Обновление NixOS завершено."
