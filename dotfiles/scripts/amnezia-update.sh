#!/usr/bin/env bash
# amnezia-update.sh — безопасное обновление AmneziaVPN-конфига через age + agenix.
#
# Сохраняет существующую схему шифрования:
#   age -r "$PUBKEY" ...                  (публичный PQ-ключ из keys.nix / $PQ_KEY)
#   age -d -i "$IDENTITY" ...             (приватный identity agenix)
#
# Перед установкой .age проверяет полный цикл шифрования/расшифровки.
# При ошибке до успешного switch восстанавливает прежний .age, Git HEAD
# и исходный тип конфига (симлинк/обычный файл).
#
# Важно: rm не гарантирует физическое стирание данных на SSD, Btrfs, CoW
# или в snapshots. Скрипт не использует shred как гарантию удаления.

set -Eeuo pipefail
umask 077

CONF="$HOME/.config/AmneziaVPN.ORG/AmneziaVPN.conf"
SECRET="$HOME/nixos-config/secrets/amneziavpn-conf.age"
KEYS_NIX="$HOME/nixos-config/secrets/keys.nix"
IDENTITY="$HOME/.config/agenix/keys-pq.txt"
REPO="$HOME/nixos-config"
HOST="Lucerno-PC"
EXPECTED_AGE_PATH="/run/agenix/amneziavpn-conf"

WORK_DIR=""
ORIGINAL_WAS_SYMLINK=false
ORIGINAL_LINK_TARGET=""
ORIGINAL_MODE=""
ORIGINAL_SECRET_MODE=""
PREVIOUS_HEAD=""
CREATED_COMMIT=""
EXPECTED_SECRET_BLOB=""
TRANSACTION_STARTED=false
SECRET_REPLACED=false
SYSTEM_SWITCHED=false
CANDIDATE=""
RESTORE_FAILED=false

log() { printf '%s\n' "$*"; }
die() { log "❌ $*" >&2; exit 1; }

restore_config() {
    [[ "$TRANSACTION_STARTED" == true ]] || return 0

    if [[ "$ORIGINAL_WAS_SYMLINK" == true ]]; then
        local link_tmp="${CONF}.restore.$$"
        rm -f -- "$link_tmp"
        ln -s -- "$ORIGINAL_LINK_TARGET" "$link_tmp" || {
            log "❌ Не удалось создать временный исходный симлинк." >&2
            return 1
        }
        mv -Tf -- "$link_tmp" "$CONF" || {
            rm -f -- "$link_tmp"
            log "❌ Не удалось восстановить исходный симлинк: $CONF" >&2
            return 1
        }
    else
        local file_tmp
        file_tmp=$(mktemp "${CONF}.restore.XXXXXX") || return 1
        if ! install -m "$ORIGINAL_MODE" -- "$WORK_DIR/original.conf" "$file_tmp"; then
            rm -f -- "$file_tmp"
            return 1
        fi
        if ! mv -fT -- "$file_tmp" "$CONF"; then
            rm -f -- "$file_tmp"
            return 1
        fi
    fi
}

restore_secret() {
    [[ "$SECRET_REPLACED" == true ]] || return 0
    local secret_tmp
    [[ -n "$ORIGINAL_SECRET_MODE" ]] || return 1
    secret_tmp=$(mktemp "${SECRET}.restore.XXXXXX") || return 1
    if ! install -m "$ORIGINAL_SECRET_MODE" -- "$WORK_DIR/original.age" "$secret_tmp"; then
        rm -f -- "$secret_tmp"
        return 1
    fi
    if ! mv -fT -- "$secret_tmp" "$SECRET"; then
        rm -f -- "$secret_tmp"
        return 1
    fi
    SECRET_REPLACED=false
}

git_state_is_safe_to_reset() {
    # Разрешаем reset только если HEAD сдвинулся ровно на один коммит этой транзакции.
    local current_head parent changed_paths head_blob
    [[ -n "$PREVIOUS_HEAD" ]] || return 1
    current_head=$(git -C "$REPO" rev-parse HEAD) || return 1
    [[ "$current_head" != "$PREVIOUS_HEAD" ]] || return 1

    if [[ -n "$CREATED_COMMIT" && "$current_head" != "$CREATED_COMMIT" ]]; then
        return 1
    fi

    parent=$(git -C "$REPO" rev-parse "${current_head}^" 2>/dev/null) || return 1
    [[ "$parent" == "$PREVIOUS_HEAD" ]] || return 1

    changed_paths=$(git -C "$REPO" diff-tree --no-commit-id --name-only -r "$current_head" --) || return 1
    [[ "$changed_paths" == "secrets/amneziavpn-conf.age" ]] || return 1

    [[ -n "$EXPECTED_SECRET_BLOB" ]] || return 1
    head_blob=$(git -C "$REPO" rev-parse "${current_head}:secrets/amneziavpn-conf.age" 2>/dev/null) || return 1
    [[ "$head_blob" == "$EXPECTED_SECRET_BLOB" ]] || return 1

    return 0
}

rollback_git() {
    local current_head
    [[ -n "$PREVIOUS_HEAD" ]] || return 0

    current_head=$(git -C "$REPO" rev-parse HEAD) || {
        log "❌ Не удалось определить текущий Git HEAD для rollback." >&2
        return 1
    }

    if [[ "$current_head" == "$PREVIOUS_HEAD" ]]; then
        CREATED_COMMIT=""
        return 0
    fi

    # HEAD изменился относительно PREVIOUS_HEAD. Сбрасываем только однозначно наш коммит.
    if git_state_is_safe_to_reset; then
        git -C "$REPO" reset --mixed "$PREVIOUS_HEAD" || {
            log "❌ Не удалось выполнить безопасный reset к $PREVIOUS_HEAD." >&2
            return 1
        }
        CREATED_COMMIT=""
        return 0
    fi

    log "⚠️ HEAD изменился относительно предыдущего состояния, но автоматический reset небезопасен или неоднозначен." >&2
    log "   Требуется ручная проверка Git-истории и secrets/amneziavpn-conf.age." >&2
    return 1
}

cleanup() {
    local status=$?
    trap - EXIT INT TERM HUP

    if [[ "$status" -ne 0 && "$SYSTEM_SWITCHED" != true ]]; then
        log ""
        log "⚠️ Ошибка до подтверждённого успешного switch. Восстанавливаю исходное состояние..."

        local current_head=""
        local head_moved=false
        local head_state_known=false
        if [[ -z "$PREVIOUS_HEAD" ]]; then
            head_state_known=true
        elif current_head=$(git -C "$REPO" rev-parse HEAD 2>/dev/null); then
            head_state_known=true
            if [[ "$current_head" != "$PREVIOUS_HEAD" ]]; then
                head_moved=true
            fi
        fi

        if [[ "$head_state_known" != true ]]; then
            log "❌ Не удалось однозначно определить состояние Git HEAD; .age и Git оставлены без автоматического отката." >&2
            RESTORE_FAILED=true
        elif [[ "$head_moved" == true ]]; then
            # HEAD изменился: сначала решаем вопрос с Git, чтобы не усиливать рассогласование.
            if rollback_git; then
                if ! restore_secret; then
                    log "❌ Не удалось восстановить прежний .age после rollback Git: $SECRET" >&2
                    RESTORE_FAILED=true
                fi
            else
                log "❌ Автоматический Git rollback не выполнен; .age и Git оставлены без дополнительных изменений." >&2
                log "   Нужна ручная проверка состояния HEAD и secrets/amneziavpn-conf.age." >&2
                RESTORE_FAILED=true
            fi
        else
            # Коммит этой транзакции не подтверждён: безопасно вернуть файл и снять staged.
            if ! restore_secret; then
                log "❌ Не удалось восстановить прежний .age: $SECRET" >&2
                RESTORE_FAILED=true
            fi

            if [[ "$TRANSACTION_STARTED" == true ]] && \
               git -C "$REPO" diff --cached --quiet -- secrets/amneziavpn-conf.age 2>/dev/null; then
                :
            elif [[ "$TRANSACTION_STARTED" == true ]]; then
                # До начала транзакции проверено, что этот путь не имел staged-изменений.
                if ! git -C "$REPO" restore --staged -- secrets/amneziavpn-conf.age; then
                    log "❌ Не удалось очистить staged-состояние секрета." >&2
                    RESTORE_FAILED=true
                fi
            fi
        fi

        if ! restore_config; then
            log "❌ Не удалось восстановить исходный конфиг/симлинк: $CONF" >&2
            RESTORE_FAILED=true
        fi

        if [[ "$RESTORE_FAILED" == false ]]; then
            log "✓ Исходный конфиг, симлинк, .age и Git-состояние восстановлены."
        else
            log "❗ Автоматическое восстановление завершилось не полностью; нужна ручная проверка." >&2
        fi
    fi

    if [[ -n "$CANDIDATE" && -e "$CANDIDATE" ]]; then
        rm -f -- "$CANDIDATE"
    fi
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf -- "$WORK_DIR"
    fi

    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# ---------- Предварительные проверки ----------
for cmd in age nix git nh pgrep mktemp install stat readlink cmp cp mv; do
    command -v "$cmd" >/dev/null 2>&1 || die "Не найдена обязательная команда: $cmd"
done

[[ -d "$REPO/.git" || -f "$REPO/.git" ]] || die "Не найден Git-репозиторий: $REPO"
[[ -f "$SECRET" ]] || die "Зашифрованный секрет не найден: $SECRET"
[[ -r "$IDENTITY" ]] || die "Не найден/недоступен приватный identity agenix: $IDENTITY"
[[ -e "$CONF" || -L "$CONF" ]] || die "Конфиг не найден: $CONF"
[[ -f "$KEYS_NIX" ]] || die "Не найден файл публичных ключей: $KEYS_NIX"

if pgrep -x "AmneziaVPN" >/dev/null 2>&1; then
    die "AmneziaVPN GUI запущена. Полностью выйди через трей → Quit и повтори."
fi

# Тот же способ получения публичного ключа, что и в исходном скрипте.
if [[ -n "${PQ_KEY:-}" ]]; then
    PUBKEY="$PQ_KEY"
    log "🔑 Публичный PQ-ключ получен из переменной PQ_KEY."
else
    PUBKEY=$(nix eval --raw --file "$KEYS_NIX" admin) ||
        die "Не удалось получить публичный ключ admin из $KEYS_NIX"
    log "🔑 Публичный PQ-ключ получен из $KEYS_NIX."
fi
[[ -n "$PUBKEY" ]] || die "Публичный ключ пуст."

# Временный каталог с закрытыми правами; предпочтительно XDG_RUNTIME_DIR (обычно tmpfs).
if [[ -n "${XDG_RUNTIME_DIR:-}" && -d "$XDG_RUNTIME_DIR" && -w "$XDG_RUNTIME_DIR" ]]; then
    TMP_BASE="$XDG_RUNTIME_DIR"
else
    TMP_BASE="$HOME/.cache"
    install -d -m 700 "$TMP_BASE"
fi
WORK_DIR=$(mktemp -d "$TMP_BASE/amnezia-update.XXXXXX")
chmod 700 "$WORK_DIR"

# Сохраняем исходную структуру и содержимое до любых изменений.
if [[ -L "$CONF" ]]; then
    ORIGINAL_WAS_SYMLINK=true
    ORIGINAL_LINK_TARGET=$(readlink -- "$CONF") ||
        die "Не удалось прочитать исходную цель симлинка."
else
    ORIGINAL_MODE=$(stat -c '%a' -- "$CONF") ||
        die "Не удалось прочитать права исходного конфига."
fi

cp -L -- "$CONF" "$WORK_DIR/original.conf" ||
    die "Не удалось сохранить исходный конфиг."
ORIGINAL_SECRET_MODE=$(stat -c '%a' -- "$SECRET") ||
    die "Не удалось прочитать права исходного .age: $SECRET"
cp -- "$SECRET" "$WORK_DIR/original.age" ||
    die "Не удалось сохранить исходный .age."
chmod 600 "$WORK_DIR/original.conf" "$WORK_DIR/original.age"

PREVIOUS_HEAD=$(git -C "$REPO" rev-parse HEAD) ||
    die "Не удалось определить текущий Git HEAD."

# Не вмешиваемся в уже существующие изменения именно этого секрета.
if ! git -C "$REPO" diff --quiet -- secrets/amneziavpn-conf.age ||
   ! git -C "$REPO" diff --cached --quiet -- secrets/amneziavpn-conf.age; then
    die "В Git уже есть изменения secrets/amneziavpn-conf.age. Сначала разберись с ними вручную."
fi

TRANSACTION_STARTED=true

# ---------- Временное снятие симлинка и импорт ----------
if [[ "$ORIGINAL_WAS_SYMLINK" == true ]]; then
    log "🔓 Временно снимаю симлинк AmneziaVPN..."
    rm -- "$CONF"
    install -m 600 -- "$WORK_DIR/original.conf" "$CONF"

    log ""
    log "Импортируй сервер в AmneziaVPN, проверь соединение и полностью выйди"
    log "из приложения через трей → Quit."
    read -rp "Нажми Enter после завершения импорта и выхода из AmneziaVPN..."

    [[ -f "$CONF" && ! -L "$CONF" ]] ||
        die "После импорта конфиг отсутствует или снова стал симлинком."
    if cmp -s -- "$CONF" "$WORK_DIR/original.conf"; then
        die "Конфиг не изменился — новый секрет создавать не из чего."
    fi
else
    log "⚠️ Конфиг уже обычный файл, не симлинк."
    log "Убедись, что импорт завершён и AmneziaVPN полностью закрыта."
    read -rp "Продолжить с текущим конфигом? [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || die "Отменено пользователем."
fi

[[ -s "$CONF" ]] || die "Новый конфиг пуст."
cp -- "$CONF" "$WORK_DIR/new.conf"
chmod 600 "$WORK_DIR/new.conf"
log "✓ Конфиг готов ($(stat -c '%s' "$CONF") байт)."

# ---------- Шифрование тем же age/PQ-ключом и проверка расшифровкой ----------
CANDIDATE=$(mktemp "$(dirname "$SECRET")/.amneziavpn-conf.age.XXXXXX")
DECRYPTED="$WORK_DIR/decrypted.conf"
chmod 600 "$CANDIDATE"

log "🔐 Шифрую во временный .age-файл тем же публичным PQ-ключом..."
age -r "$PUBKEY" -o "$CANDIDATE" "$WORK_DIR/new.conf" ||
    die "age не смог зашифровать конфиг."
[[ -s "$CANDIDATE" ]] || die "Получен пустой зашифрованный файл."

log "🔎 Проверяю расшифровку приватным identity agenix..."
age -d -i "$IDENTITY" -o "$DECRYPTED" "$CANDIDATE" ||
    die "Новый .age не расшифровывается приватным identity agenix."

cmp -s -- "$WORK_DIR/new.conf" "$DECRYPTED" ||
    die "Расшифрованный результат отличается от исходного конфига."
log "✓ Шифрование и обратная расшифровка проверены; содержимое совпадает."

# ---------- Атомарная установка проверенного секрета ----------
log "📦 Атомарно устанавливаю проверенный секрет..."
[[ -n "$ORIGINAL_SECRET_MODE" ]] || die "Не сохранён исходный режим .age."
chmod -- "$ORIGINAL_SECRET_MODE" "$CANDIDATE" ||
    die "Не удалось установить исходные права на новый .age."
SECRET_REPLACED=true
mv -fT -- "$CANDIDATE" "$SECRET"
CANDIDATE=""

# ---------- Коммит только нужного файла ----------
log "📝 Коммичу только secrets/amneziavpn-conf.age..."
EXPECTED_SECRET_BLOB=$(git -C "$REPO" hash-object -- "$SECRET") ||
    die "Не удалось вычислить Git blob id для нового .age; commit отменён."
[[ -n "$EXPECTED_SECRET_BLOB" ]] || die "Пустой Git blob id для нового .age; commit отменён."
git -C "$REPO" add -- secrets/amneziavpn-conf.age

COMMIT_MSG="chore(secrets): update AmneziaVPN config $(date '+%Y-%m-%d %H:%M:%S')"
if git -C "$REPO" diff --cached --quiet -- secrets/amneziavpn-conf.age; then
    die "Git не видит изменений секрета после установки; проверь файл и .gitignore."
fi

if git -C "$REPO" commit --only secrets/amneziavpn-conf.age -m "$COMMIT_MSG"; then
    CREATED_COMMIT=$(git -C "$REPO" rev-parse HEAD) ||
        die "Не удалось определить созданный коммит."
else
    current_head=$(git -C "$REPO" rev-parse HEAD) || true
    if [[ -n "${current_head:-}" && "$current_head" != "$PREVIOUS_HEAD" ]]; then
        CREATED_COMMIT="$current_head"
    fi
    die "Не удалось создать локальный коммит секрета."
fi

# ---------- Пересборка/активация ----------
log ""
log "🔨 Пересобираю систему..."
(
    cd "$REPO" &&
    nh os switch ".#$HOST"
) || die "nh os switch завершился с ошибкой. Скрипт попробует восстановить файлы и Git."

# С этого момента система уже переключена: не откатываем новый секрет автоматически.
SYSTEM_SWITCHED=true
SECRET_REPLACED=false
TRANSACTION_STARTED=false

# ---------- Проверка восстановления симлинка после switch ----------
log "🔗 Проверяю восстановление симлинка и активацию нового секрета..."
if [[ ! -L "$CONF" ]]; then
    log "⚠️ После switch конфиг не стал симлинком."
    log "Восстанавливаю ожидаемый симлинк на $EXPECTED_AGE_PATH."
    link_tmp="${CONF}.restore.$$"
    rm -f -- "$link_tmp"
    if ln -s -- "$EXPECTED_AGE_PATH" "$link_tmp" && mv -Tf -- "$link_tmp" "$CONF"; then
        log "✓ Симлинк создан."
    else
        rm -f -- "$link_tmp"
        log "❌ Не удалось восстановить симлинк автоматически: $CONF" >&2
    fi
elif [[ "$(readlink -- "$CONF")" != "$EXPECTED_AGE_PATH" ]]; then
    log "⚠️ Симлинк указывает не на ожидаемый путь. Исправляю его на $EXPECTED_AGE_PATH."
    link_tmp="${CONF}.restore.$$"
    rm -f -- "$link_tmp"
    if ln -s -- "$EXPECTED_AGE_PATH" "$link_tmp" && mv -Tf -- "$link_tmp" "$CONF"; then
        log "✓ Цель симлинка исправлена."
    else
        rm -f -- "$link_tmp"
        log "❌ Не удалось исправить цель симлинка автоматически." >&2
    fi
fi

if [[ ! -L "$CONF" ]]; then
    log "❌ После switch конфиг не является симлинком: $CONF" >&2
    log "   Switch уже выполнен; автоматический rollback Git/.age/системы не выполняется." >&2
    log "   Проверь $EXPECTED_AGE_PATH и симлинк вручную." >&2
    exit 1
fi

if [[ "$(readlink -- "$CONF")" != "$EXPECTED_AGE_PATH" ]]; then
    log "❌ Симлинк указывает не на ожидаемый путь: $(readlink -- "$CONF")" >&2
    log "   Ожидался: $EXPECTED_AGE_PATH" >&2
    log "   Switch уже выполнен; автоматический rollback Git/.age/системы не выполняется." >&2
    exit 1
fi

if [[ ! -r "$CONF" ]]; then
    log "❌ Симлинк существует, но новый секрет недоступен для чтения: $CONF" >&2
    log "   Switch уже выполнен; автоматический rollback Git/.age/системы не выполняется." >&2
    log "   Проверь agenix и $EXPECTED_AGE_PATH вручную." >&2
    exit 1
fi

if ! cmp -s -- "$WORK_DIR/new.conf" "$CONF"; then
    log "❌ Новый секрет через симлинк не совпадает с импортированным конфигом." >&2
    log "   Switch уже выполнен; автоматический rollback Git/.age/системы не выполняется." >&2
    log "   Проверь agenix и $EXPECTED_AGE_PATH вручную." >&2
    exit 1
fi

log "✓ Симлинк восстановлен, новый секрет доступен и совпадает с импортированным конфигом."

# ---------- Push после успешной активации ----------
log "🚀 Отправляю локальный коммит в remote..."
if ! git -C "$REPO" push; then
    log "⚠️ Push не удался. Система обновлена, коммит остался локально."
    log "Позже выполни: cd ~/nixos-config && git push"
fi

log ""
log "✅ Обновление AmneziaVPN завершено; switch выполнен."
