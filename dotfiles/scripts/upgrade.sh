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
EXPECTED_LOCK_BLOB=""
EXPECTED_COMMIT_SUBJECT=""
UPGRADE_LOCK_FD=""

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

# Проверяет, что текущий HEAD — именно тот локальный upgrade-коммит,
# который был создан этим запуском. При любой неоднозначности возвращает ошибку.
git_head_is_expected_upgrade_commit() {
    local current_head parent_count parent subject changed_paths head_blob

    [[ -n "$PREVIOUS_HEAD" ]] || return 1
    [[ -n "$EXPECTED_COMMIT_SUBJECT" ]] || return 1
    [[ -n "$EXPECTED_LOCK_BLOB" ]] || return 1

    current_head=$(git rev-parse HEAD) || return 1
    [[ "$current_head" != "$PREVIOUS_HEAD" ]] || return 1

    parent_count=$(git rev-list --parents -n 1 HEAD | awk '{print NF-1}') || return 1
    [[ "$parent_count" == "1" ]] || return 1

    parent=$(git rev-parse "${current_head}^" 2>/dev/null) || return 1
    [[ "$parent" == "$PREVIOUS_HEAD" ]] || return 1

    subject=$(git log -1 --format=%s HEAD) || return 1
    [[ "$subject" == "$EXPECTED_COMMIT_SUBJECT" ]] || return 1

    changed_paths=$(git diff-tree --no-commit-id --name-only -r HEAD --) || return 1
    [[ "$changed_paths" == "flake.lock" ]] || return 1

    head_blob=$(git rev-parse "HEAD:flake.lock" 2>/dev/null) || return 1
    [[ "$head_blob" == "$EXPECTED_LOCK_BLOB" ]] || return 1

    return 0
}

acquire_upgrade_lock() {
    local lock_dir lock_path

    lock_dir="${XDG_RUNTIME_DIR:-/tmp}"
    [[ -d "$lock_dir" ]] || fail "Каталог для lock-файла недоступен: $lock_dir"
    [[ -w "$lock_dir" ]] || fail "Каталог для lock-файла недоступен для записи: $lock_dir"

    lock_path="${lock_dir}/nixos-upgrade.${UID}.lock"

    if [[ -L "$lock_path" ]]; then
        fail "Lock-файл является symlink; это небезопасно: $lock_path"
    fi

    if [[ ! -e "$lock_path" ]]; then
        ( umask 077 && : > "$lock_path" ) || fail "Не удалось создать lock-файл: $lock_path"
    fi

    if [[ ! -f "$lock_path" ]]; then
        fail "Lock-файл существует, но не является обычным файлом: $lock_path"
    fi

    # Не меняем права существующего файла; проверяем, что он не доступен группе/остальным.
    local lock_mode
    lock_mode=$(stat -Lc '%a' -- "$lock_path" 2>/dev/null) || fail "Не удалось проверить права lock-файла: $lock_path"
    if [[ ! "$lock_mode" =~ ^[0-7]?[0-7]00$ ]]; then
        fail "Lock-файл имеет небезопасные права ($lock_mode): $lock_path. Удали/исправь его вручную."
    fi

    exec {UPGRADE_LOCK_FD}>"$lock_path" || fail "Не удалось открыть lock-файл: $lock_path"
    if ! flock -n "$UPGRADE_LOCK_FD"; then
        fail "Другой экземпляр upgrade уже выполняется (lock: $lock_path). Дождись завершения и повтори позже."
    fi
}

# Восстанавливает исходный lock и, только при доказанной идентичности,
# убирает локальный upgrade-коммит этого запуска перед switch.
rollback_before_switch() {
    local exit_code=$?
    trap - EXIT

    if [[ "$RESTORE_LOCK" == true && "$SYSTEM_SWITCHED" != true ]]; then
        echo
        echo "⚠️ Обновление не завершилось успешным переключением системы."
        echo "   Восстанавливаю исходный flake.lock..."

        # Сначала возвращаем содержимое lock-файла из проверенной резервной копии.
        local restore_tmp="" restore_ok=false
        if [[ -n "$LOCK_BACKUP" && -f "$LOCK_BACKUP" ]]; then
            restore_tmp=$(mktemp -- "${LOCK_FILE}.restore.XXXXXX") || restore_tmp=""
            if [[ -n "$restore_tmp" ]]; then
                if cp -p -- "$LOCK_BACKUP" "$restore_tmp" && mv -f -- "$restore_tmp" "$LOCK_FILE"; then
                    restore_tmp=""
                    if cmp -s -- "$LOCK_BACKUP" "$LOCK_FILE"; then
                        restore_ok=true
                        echo "✅ Исходный flake.lock восстановлен и проверен (cmp)."
                    else
                        echo "❌ flake.lock восстановлен, но post-restore проверка cmp не прошла!" >&2
                        echo "   Резервная копия сохранена: $LOCK_BACKUP" >&2
                        exit_code=1
                    fi
                else
                    rm -f -- "$restore_tmp"
                    restore_tmp=""
                    echo "❌ Не удалось восстановить flake.lock автоматически!" >&2
                    echo "   Резервная копия сохранена: $LOCK_BACKUP" >&2
                    exit_code=1
                fi
            else
                echo "❌ Не удалось создать временный файл для восстановления flake.lock." >&2
                echo "   Резервная копия сохранена: $LOCK_BACKUP" >&2
                exit_code=1
            fi
        else
            echo "❌ Резервная копия flake.lock недоступна; восстановление невозможно." >&2
            exit_code=1
        fi

        # Возвращаем Git к исходному состоянию только при однозначной идентичности коммита.
        # Не используем безусловный git reset: ref двигаем только атомарно с проверкой oldvalue.
        if [[ -n "$PREVIOUS_HEAD" ]]; then
            local current_head=""
            if current_head=$(git rev-parse HEAD 2>/dev/null); then
                if [[ "$current_head" == "$PREVIOUS_HEAD" ]]; then
                    # HEAD не изменился; не делаем общий reset --mixed, чтобы не затронуть чужой индекс.
                    # Если остался staged flake.lock от неудачного commit/add — снимаем только этот путь.
                    if git diff --cached --quiet -- flake.lock 2>/dev/null; then
                        echo "✅ HEAD не изменился; индекс не трогался."
                    else
                        local staged_lock_blob=""
                        staged_lock_blob=$(git rev-parse ":flake.lock" 2>/dev/null) || staged_lock_blob=""
                        if [[ -n "$EXPECTED_LOCK_BLOB" && -n "$staged_lock_blob" && "$staged_lock_blob" == "$EXPECTED_LOCK_BLOB" ]]; then
                            if git restore --staged -- flake.lock >/dev/null 2>&1; then
                                echo "✅ HEAD не изменился; staged flake.lock (ожидаемый blob) снят без очистки всего индекса."
                            else
                                echo "⚠️ HEAD не изменился, но не удалось снять staged flake.lock безопасно." >&2
                                echo "   Индекс оставлен без изменений; проверь git status вручную." >&2
                                exit_code=1
                            fi
                        else
                            echo "⚠️ HEAD не изменился, но staged flake.lock не доказан как остаток этой транзакции." >&2
                            echo "   Индекс оставлен нетронутым; проверь git status вручную." >&2
                            exit_code=1
                        fi
                    fi
                else
                    if git_head_is_expected_upgrade_commit; then
                        local head_ref=""
                        head_ref=$(git symbolic-ref -q HEAD 2>/dev/null) || head_ref=""
                        if [[ -z "$head_ref" ]]; then
                            echo "❌ Коммит upgrade идентифицирован, но HEAD не является обычной symbolic ref (detached/нестандартное состояние)." >&2
                            echo "   Автоматический rollback истории не выполняется." >&2
                            echo "   Исходный HEAD: $PREVIOUS_HEAD" >&2
                            echo "   Текущий HEAD:  $current_head" >&2
                            exit_code=1
                        elif [[ "$(git rev-parse --verify -q "$head_ref" 2>/dev/null || true)" != "$current_head" ]]; then
                            echo "❌ Коммит upgrade идентифицирован, но ref HEAD изменился до атомарного rollback." >&2
                            echo "   История Git оставлена нетронутой." >&2
                            exit_code=1
                        elif git update-ref -m "upgrade.sh: rollback verified local upgrade commit" "$head_ref" "$PREVIOUS_HEAD" "$current_head"; then
                            # Ref передвинут атомарно (только если всё ещё указывал на проверенный commit).
                            # Приводим в порядок только индекс flake.lock; чужие staged-изменения не трогаем.
                            if git restore --staged -- flake.lock >/dev/null 2>&1; then
                                echo "✅ Временный upgrade-коммит отменён атомарно; индекс flake.lock синхронизирован."
                            else
                                echo "⚠️ Upgrade-коммит отменён атомарно, но не удалось синхронизировать только staged flake.lock." >&2
                                echo "   История уже безопасно откатена; проверь git status вручную." >&2
                                exit_code=1
                            fi
                        else
                            echo "❌ Условное атомарное обновление ref отклонено (ref изменился или update-ref не удался)." >&2
                            echo "   История Git оставлена нетронутой; требуется ручная проверка." >&2
                            echo "   Исходный HEAD: $PREVIOUS_HEAD" >&2
                            echo "   Ожидаемый откатываемый commit: $current_head" >&2
                            exit_code=1
                        fi
                    else
                        echo "❌ HEAD изменился относительно исходного состояния, но автоматический rollback небезопасен или неоднозначен." >&2
                        echo "   Ожидался только один локальный upgrade-коммит с flake.lock, созданный этим запуском." >&2
                        echo "   Исходный HEAD: $PREVIOUS_HEAD" >&2
                        echo "   Текущий HEAD:  $current_head" >&2
                        echo "   История Git оставлена нетронутой; требуется ручная проверка." >&2
                        exit_code=1
                    fi
                fi
            else
                echo "❌ Не удалось определить текущий Git HEAD для безопасного rollback." >&2
                echo "   Исходный HEAD: $PREVIOUS_HEAD" >&2
                echo "   История Git оставлена нетронутой; требуется ручная проверка." >&2
                exit_code=1
            fi
        fi

        if [[ "$restore_ok" == true ]]; then
            echo "   Резервная копия сохранена: $LOCK_BACKUP"
        else
            echo "   Резервная копия сохранена (не удалялась): $LOCK_BACKUP" >&2
        fi
        echo "   Push не выполнялся."
    fi

    exit "$exit_code"
}
trap rollback_before_switch EXIT

# -----------------------------------------------------------------------------
# 3. Проверка инструментов и исходного состояния Git
# -----------------------------------------------------------------------------
for cmd in git nix nh date cp mv cmp mktemp flock; do
    command -v "$cmd" >/dev/null 2>&1 || fail "Не найдена необходимая команда: $cmd"
done

[[ -f "$LOCK_FILE" ]] || fail "Не найден файл $LOCK_FILE"

# Блокируем параллельные запуски до начала критического workflow.
acquire_upgrade_lock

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
    EXPECTED_COMMIT_SUBJECT="$COMMIT_MSG"
    EXPECTED_LOCK_BLOB=$(git hash-object -- "$LOCK_FILE") || \
        fail "Не удалось вычислить blob id для flake.lock перед commit."
    [[ -n "$EXPECTED_LOCK_BLOB" ]] || fail "Пустой blob id для flake.lock перед commit."

    echo
    echo "📝 Создаю локальный Git-коммит:"
    echo "   $COMMIT_MSG"

    git add -- flake.lock
    if git commit --only flake.lock -m "$COMMIT_MSG"; then
        COMMIT_CREATED=true
        echo "✅ Новый flake.lock сохранён локальным коммитом."
    else
        # Коммит мог быть создан, но команда вернула ошибку (например, hook/прерывание).
        # Решение о rollback принимается только по фактическому состоянию Git.
        current_head_after_commit=""
        current_head_after_commit=$(git rev-parse HEAD 2>/dev/null) || true
        if [[ -n "$current_head_after_commit" && "$current_head_after_commit" != "$PREVIOUS_HEAD" ]] && git_head_is_expected_upgrade_commit; then
            COMMIT_CREATED=true
            echo "⚠️ Команда git commit вернула ошибку, но найден ожидаемый upgrade-коммит этого запуска." >&2
            echo "   Коммит будет сохранён (rollback по фактическому состоянию Git не требуется)." >&2
        else
            fail "Не удалось создать локальный коммит flake.lock. Переключение отменено."
        fi
    fi
else
    echo "ℹ️ flake.lock не изменился — отдельный Git-коммит не нужен."
fi

# -----------------------------------------------------------------------------
# 9. Переключение системы
# -----------------------------------------------------------------------------
# Inputs уже обновлены, проверены и собраны. Поэтому nh запускается без --update.
# Явно указываем тот же flake и hostname, что и для предварительной сборки.
echo
echo "🚀 Переключаю систему..."
nh os switch -H "$HOST" .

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
