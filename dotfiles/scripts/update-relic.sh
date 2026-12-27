#!/usr/bin/env bash
# update-relic.sh — обновление пакета relic-clap через GitHub Releases
#
# Использование:
#   update-relic.sh [path/to/Relic-Linux-Folders-X.Y.Z.zip] [опции]
#
# Без аргумента — берёт самый свежий Relic-Linux-Folders-*.zip из /mnt/archiv/TEMP/.
#
# Опции:
#   --check                   только сверить набор .clap, ничего не публиковать
#   --dry-run                 показать шаги, ничего не делать
#   --allow-clap-set-mismatch продолжить при несовпадении набора .clap (не влияет на проверки релиза/тега/asset)
#   --no-commit               не коммитить pkg_relic-clap.nix (только правки на диске)
#   --push                    закоммитить и запушить (по умолчанию только commit)
#   --build                   после релиза собрать nix build .#relic-clap (включает --wait-cdn)
#   --wait-cdn                после релиза ждать, пока CDN отдаст 200 (таймаут 3 мин)
#
# Переменные окружения:
#   REPO_ROOT_OVERRIDE   — путь к репозиторию (по умолчанию $HOME/nixos-config)
#   TEMP_DIR_OVERRIDE    — куда смотреть за zip (по умолчанию /mnt/archiv/TEMP)
#   GH_TOKEN             — токен GitHub (по умолчанию из /run/agenix/github-token)
#
# Требования: unzip, zstd, tar, nix-hash, gh (GitHub CLI), bash.

set -euo pipefail

# ============ Конфиг ============
REPO_ROOT="${REPO_ROOT_OVERRIDE:-$HOME/nixos-config}"
TEMP_DIR="${TEMP_DIR_OVERRIDE:-/mnt/archiv/TEMP}"
PKG_FILE="$REPO_ROOT/pkgs/pkg_relic-clap.nix"
STAGE_DIR=""
PKG_TARGET_TMP=""
BASELINE_FILE=""
PKG_ORIG_MODE=""

# Префикс тега релиза и имени файла
RELEASE_PREFIX="relic-clap"
ASSET_PREFIX="Relic-Linux-CLAP"

# Ожидаемый набор .clap. Обновлять при изменениях у upstream.
EXPECTED_CLAP=(
  RF-16VU RF-1B RF-2A RF-55A RF-56 RF-67 RF-73 RF-76
  RF-A80 RF-AT12 RF-E RF-EQ1-A RF-MQ-5
)

# ============ Разбор аргументов ============
CHECK_ONLY=0
DRY_RUN=0
ALLOW_CLAP_SET_MISMATCH=0
NO_COMMIT=0
DO_PUSH=0
DO_BUILD=0
WAIT_CDN=0
ZIP_ARG=""
for arg in "$@"; do
  case "$arg" in
    --check)                   CHECK_ONLY=1 ;;
    --dry-run)                 DRY_RUN=1 ;;
    --allow-clap-set-mismatch) ALLOW_CLAP_SET_MISMATCH=1 ;;
    --force)
      echo "❌ Флаг --force больше не поддерживается." >&2
      echo "   Перезапись существующего Release/Git-тега запрещена." >&2
      echo "   Для несовпадения набора .clap используйте --allow-clap-set-mismatch." >&2
      exit 2
      ;;
    --no-commit)               NO_COMMIT=1 ;;
    --push)                    DO_PUSH=1 ;;
    --build)                   DO_BUILD=1; WAIT_CDN=1 ;;
    --wait-cdn)                WAIT_CDN=1 ;;
    -h|--help)
      sed -n '3,26p' "$0" | sed 's/^# \?//'
      exit 0
      ;;
    -*) echo "Неизвестный флаг: $arg" >&2; exit 1 ;;
    *)  ZIP_ARG="$arg" ;;
  esac
done

if [[ "$NO_COMMIT" -eq 1 && "$DO_PUSH" -eq 1 ]]; then
  echo "❌ Несовместимые флаги: --no-commit и --push нельзя использовать вместе." >&2
  echo "   --push подразумевает создание локального коммита." >&2
  exit 2
fi

# ============ Проверка окружения ============
if [[ ! -f "$PKG_FILE" ]]; then
  echo "❌ Деривация не найдена: $PKG_FILE" >&2
  echo "   Проверьте REPO_ROOT_OVERRIDE или что репозиторий в $HOME/nixos-config" >&2
  exit 1
fi

# ============ Trap ============
cleanup() {
  local code=$?
  # Временный файл в каталоге pkg удаляем только если это наш ожидаемый tmp.
  if [[ -n "${PKG_TARGET_TMP:-}" && -e "$PKG_TARGET_TMP" ]]; then
    local pkg_dir pkg_base tmp_base
    pkg_dir=$(dirname -- "$PKG_FILE")
    pkg_base=$(basename -- "$PKG_FILE")
    tmp_base=$(basename -- "$PKG_TARGET_TMP")
    if [[ "$PKG_TARGET_TMP" == "$pkg_dir/.$pkg_base.tmp."* && "$tmp_base" == ".$pkg_base.tmp."* ]]; then
      rm -f -- "$PKG_TARGET_TMP"
    fi
  fi

  # При успехе (включая --dry-run/--check) временный каталог удаляем.
  # При ошибке оставляем для отладки, но только если это каталог,
  # созданный этим запуском (mktemp -d под ${TMPDIR:-/tmp}/relic-stage.*).
  if [[ -n "${STAGE_DIR:-}" && -d "$STAGE_DIR" && "$STAGE_DIR" == "${TMPDIR:-/tmp}"/relic-stage.* ]]; then
    if [[ $code -eq 0 ]]; then
      rm -rf -- "$STAGE_DIR"
    else
      echo "⚠️  Стейджинг сохранён для отладки: $STAGE_DIR" >&2
    fi
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# ============ Шаг 1: найти zip ============
if [[ -n "$ZIP_ARG" ]]; then
  ZIP="$ZIP_ARG"
else
  if [[ ! -d "$TEMP_DIR" ]]; then
    echo "❌ Каталог $TEMP_DIR не существует (диск /mnt/archiv не смонтирован?)" >&2
    exit 1
  fi
  ZIP=$(find "$TEMP_DIR" -maxdepth 1 -name 'Relic-Linux-Folders-*.zip' \
          -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2- || true)
fi

if [[ -z "${ZIP:-}" || ! -f "$ZIP" ]]; then
  echo "❌ Zip не найден: ${ZIP:-<пусто>}" >&2
  echo "   Положите Relic-Linux-Folders-X.Y.Z.zip в $TEMP_DIR" >&2
  echo "   или передайте путь первым аргументом." >&2
  exit 1
fi
echo "📦 Исходник: $ZIP"

# ============ Шаг 2: определить версию ============
TOP=$(unzip -Z1 "$ZIP" | grep -m1 -oE '^[^/]+/CLAP/' | cut -d/ -f1 || true)
if [[ -z "$TOP" ]]; then
  echo "❌ В zip нет каталога */CLAP/" >&2
  exit 1
fi
VERSION=$(echo "$TOP" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
if [[ -z "$VERSION" ]]; then
  echo "❌ Не удалось определить версию из «$TOP»" >&2
  exit 1
fi
echo "🔖 Версия: $VERSION  (префикс в zip: «$TOP»)"

# ============ Шаг 3: определить owner/repo для URL ============
if [[ -n "${GITHUB_REPO_SLUG:-}" ]]; then
  REPO_SLUG="$GITHUB_REPO_SLUG"
else
  remote_url=$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)
  if [[ -z "$remote_url" ]]; then
    echo "❌ Не удалось определить git remote origin в $REPO_ROOT" >&2
    echo "   Установите GITHUB_REPO_SLUG=owner/repo" >&2
    exit 1
  fi
  # https://github.com/O/R.git, git@github.com:O/R.git, ssh://git@host:port/O/R.git
  # Сначала отрезаем .git$, потом берём последние две компоненты пути.
  REPO_SLUG=$(echo "$remote_url" \
    | sed -E 's#\.git$##' \
    | sed -E 's#.*[:/]([^/]+/[^/]+)$#\1#')
fi
echo "🏷️  Репозиторий: $REPO_SLUG"

RELEASE_TAG="${RELEASE_PREFIX}-${VERSION}"
ASSET_NAME="${ASSET_PREFIX}-${VERSION}.tar.zst"
RELEASE_URL="https://github.com/${REPO_SLUG}/releases/download/${RELEASE_TAG}/${ASSET_NAME}"

# ============ Шаг 4: извлечь CLAP ============
STAGE_DIR=$(mktemp -d "${TMPDIR:-/tmp}/relic-stage.XXXXXX")
chmod 700 -- "$STAGE_DIR"
echo "🗜️  Извлекаю ${TOP}/CLAP/..."
unzip -q "$ZIP" "${TOP}/CLAP/*" -d "$STAGE_DIR"

if [[ ! -d "$STAGE_DIR/${TOP}/CLAP" ]]; then
  echo "❌ После распаковки нет $STAGE_DIR/${TOP}/CLAP/" >&2
  exit 1
fi

mv "$STAGE_DIR/${TOP}/CLAP" "$STAGE_DIR/CLAP"
rm -rf "$STAGE_DIR/${TOP}"

if ! compgen -G "$STAGE_DIR/CLAP/*.clap" >/dev/null; then
  echo "❌ В CLAP/ нет .clap-файлов" >&2
  exit 1
fi

# ============ Шаг 5: сверить набор ============
actual=$(cd "$STAGE_DIR/CLAP" && ls *.clap | sed 's/\.clap$//' | sort)
expected=$(printf '%s\n' "${EXPECTED_CLAP[@]}" | sort)

if [[ "$actual" != "$expected" ]]; then
  echo "⚠️  Набор .clap отличается от EXPECTED_CLAP:"
  diff <(echo "$expected") <(echo "$actual") || true
  if [[ "$ALLOW_CLAP_SET_MISMATCH" -eq 1 ]]; then
    echo "   --allow-clap-set-mismatch задан, продолжаю."
  else
    read -p "Продолжить? [y/N] " ans
    [[ "$ans" =~ ^[Yy]$ ]] || { echo "Отмена."; exit 1; }
  fi
else
  echo "✅ Набор .clap совпадает (${#EXPECTED_CLAP[@]} файлов)"
fi

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  echo
  echo "🟢 --check: zip валиден, набор совпадает. Ничего не сделано."
  exit 0
fi

# ============ Шаг 6: перепаковать ============
TARGET="$STAGE_DIR/$ASSET_NAME"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo
  echo "🟡 --dry-run: дальнейшие шаги НЕ выполняются:"
  echo "   tar+ zstd → $TARGET"
  echo "   nix-hash → SRI-хеш"
  echo "   gh release create $RELEASE_TAG --title ... --notes ... $TARGET"
  echo "   sed по $PKG_FILE: version=$VERSION, url=$RELEASE_URL, hash=..."
  [[ "$NO_COMMIT" -eq 1 ]] || echo "   git add $PKG_FILE && git commit"
  [[ "$DO_PUSH" -eq 0 ]] || echo "   git push"
  [[ "$DO_BUILD" -eq 0 ]] || echo "   nix build .#relic-clap -L"
  exit 0
fi

echo "🗜️  Перепаковываю в tar.zst (zstd --ultra -22), ~1.5 мин..."
(cd "$STAGE_DIR" && \
  tar --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
      -c CLAP | zstd --ultra -22 -T0 -q -c > "$TARGET")

SIZE=$(du -h "$TARGET" | cut -f1)
SIZE_BYTES=$(stat -c %s "$TARGET")
echo "📦 Готово: $TARGET ($SIZE)"

if [[ "$SIZE_BYTES" -lt 50000000 || "$SIZE_BYTES" -gt 300000000 ]]; then
  echo "⚠️  Размер подозрительный ($SIZE_BYTES байт)." >&2
fi

# Sanity-check структуры
content=$(tar -tf "$TARGET")
if ! grep -qE '^CLAP/$' <<<"$content"; then
  echo "❌ Архив не содержит CLAP/ на верхнем уровне" >&2
  exit 1
fi
count=$(grep -c '\.clap$' <<<"$content")
if [[ "$count" -ne "${#EXPECTED_CLAP[@]}" ]]; then
  echo "❌ В архиве $count .clap, ожидалось ${#EXPECTED_CLAP[@]}" >&2
  exit 1
fi

# ============ Шаг 7: хеш ============
HASH=$(nix-hash --type sha256 --flat --sri "$TARGET")
echo "🔑 Хеш: $HASH"

# ============ Предварительная проверка Git ============
# Перед публикацией релиза и изменением pkg-файла убеждаемся, что состояние Git
# не приведёт к потере/подмешиванию чужих изменений.
preflight_git_state() {
  local pkg_rel
  pkg_rel="${PKG_FILE#"$REPO_ROOT"/}"

  git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
    echo "❌ $REPO_ROOT не является Git-репозиторием" >&2
    exit 1
  }

  # Целевой pkg-файл не должен иметь локальных staged/unstaged/untracked изменений.
  if [[ -n "$(git -C "$REPO_ROOT" status --porcelain -- "$pkg_rel")" ]]; then
    echo "❌ Целевой файл имеет локальные изменения: $pkg_rel" >&2
    echo "   Сначала разберись с ними вручную; скрипт не будет перезаписывать/коммитить чужие изменения." >&2
    git -C "$REPO_ROOT" status --short -- "$pkg_rel" >&2 || true
    exit 1
  fi

  # Для режима с коммитом дополнительно требуем отсутствие любых staged изменений,
  # чтобы автоматический коммит не захватил посторонние изменения.
  if [[ "$NO_COMMIT" -eq 0 ]]; then
    if ! git -C "$REPO_ROOT" diff --cached --quiet --; then
      echo "❌ В индексе Git есть staged-изменения." >&2
      echo "   Автоматический commit релизного обновления запрещён, чтобы не захватить посторонние изменения." >&2
      git -C "$REPO_ROOT" diff --cached --name-only -- >&2 || true
      exit 1
    fi
  fi

  # Сохраняем исходное состояние файла как эталон до сетевых операций/патча.
  PKG_ORIG_MODE=$(stat -c '%a' -- "$PKG_FILE")
  BASELINE_FILE=$(mktemp "$STAGE_DIR/pkg-baseline.XXXXXX.nix")
  cp -p -- "$PKG_FILE" "$BASELINE_FILE"
}

preflight_git_state

# ============ Шаг 8: подготовить gh и токен ============
if ! command -v gh &>/dev/null; then
  echo "❌ gh (GitHub CLI) не найден в PATH" >&2
  echo "   Установите: nix profile install nixpkgs#gh" >&2
  echo "   или запустите скрипт из nix shell nixpkgs#gh" >&2
  exit 1
fi

if [[ -z "${GH_TOKEN:-}" ]]; then
  if [[ -r /run/agenix/github-token ]]; then
    GH_TOKEN=$(grep -oE 'ghp_[A-Za-z0-9]+|github_pat_[A-Za-z0-9_]+' /run/agenix/github-token | head -1 || true)
    export GH_TOKEN
  fi
fi
if [[ -z "${GH_TOKEN:-}" ]]; then
  echo "❌ GH_TOKEN не задан и не удалось прочитать /run/agenix/github-token" >&2
  echo "   export GH_TOKEN=ghp_..." >&2
  exit 1
fi

if ! gh auth status &>/dev/null; then
  echo "❌ gh не авторизован. Проверьте GH_TOKEN:" >&2
  gh auth status 2>&1 | sed 's/^/   /' >&2
  exit 1
fi

# ============ Шаг 9: запрет перезаписи существующего релиза/тега ============
# Проверяем и Release, и удалённый Git-тег. Любая неопределённость = безопасный отказ.
release_check_err="$STAGE_DIR/gh-release-check.err"
release_check_out="$STAGE_DIR/gh-release-check.out"
: >"$release_check_err"
: >"$release_check_out"

if gh api -H "Accept: application/vnd.github+json" "repos/${REPO_SLUG}/releases/tags/${RELEASE_TAG}" >"$release_check_out" 2>"$release_check_err"; then
  echo "❌ GitHub Release для тега $RELEASE_TAG уже существует." >&2
  echo "   Перезапись существующей версии запрещена. Создайте новую версию или выполните ручное восстановление." >&2
  exit 1
else
  gh_rc=$?
  stderr_http_status=""
  stderr_statuses=$(grep -Eo 'HTTP [0-9]{3}' "$release_check_err" | awk '{print $2}' | sort -u || true)
  if [[ -n "$stderr_statuses" ]]; then
    if echo "$stderr_statuses" | grep -qx '404' && [[ "$(echo "$stderr_statuses" | wc -l | tr -d ' ')" -eq 1 ]]; then
      stderr_http_status="404"
    elif echo "$stderr_statuses" | grep -qx '404'; then
      # Одновременно найден 404 и другой HTTP статус — неоднозначность.
      stderr_http_status="conflict"
    else
      stderr_http_status=$(echo "$stderr_statuses" | head -n1)
    fi
  fi

  stdout_json_status=""
  stdout_json_invalid=false
  if [[ -s "$release_check_out" ]]; then
    if jq -e . "$release_check_out" >/dev/null 2>&1; then
      stdout_json_status=$(jq -r '.status | if . == null then "" elif (type == "number") then tostring else . end' "$release_check_out" 2>/dev/null || true)
    else
      stdout_json_invalid=true
    fi
  fi

  release_absent_confirmed=false
  release_status_conflict=false

  if [[ "$stdout_json_invalid" == true ]]; then
    release_status_conflict=true
  elif [[ "$stderr_http_status" == "404" && -n "$stdout_json_status" && "$stdout_json_status" != "404" ]]; then
    release_status_conflict=true
  elif [[ "$stdout_json_status" == "404" && -n "$stderr_http_status" && "$stderr_http_status" != "404" ]]; then
    release_status_conflict=true
  elif [[ "$stderr_http_status" == "404" || "$stdout_json_status" == "404" ]]; then
    release_absent_confirmed=true
  fi

  if [[ "$release_absent_confirmed" == true ]]; then
    :
  elif [[ "$release_status_conflict" == true ]]; then
    echo "❌ Противоречивый ответ при проверке GitHub Release для $RELEASE_TAG (stderr=${stderr_http_status:-none}, json=${stdout_json_status:-none})." >&2
    echo "   Скрипт останавливается, чтобы не трактовать неоднозначность как отсутствие релиза." >&2
    sed -n '1,5p' "$release_check_err" >&2 || true
    sed -n '1,5p' "$release_check_out" >&2 || true
    exit 1
  else
    echo "❌ Не удалось подтвердить отсутствие GitHub Release для $RELEASE_TAG (rc=$gh_rc)." >&2
    echo "   Скрипт останавливается, чтобы не трактовать неопределённость как отсутствие релиза." >&2
    sed -n '1,5p' "$release_check_err" >&2 || true
    sed -n '1,5p' "$release_check_out" >&2 || true
    exit 1
  fi
fi

# Проверяем удалённый Git-тег отдельно: release может отсутствовать, а тег остаться.
tag_ls_err="$STAGE_DIR/git-tag-ls.err"
tag_ls_out="$STAGE_DIR/git-tag-ls.out"
: >"$tag_ls_err"
: >"$tag_ls_out"
if git -C "$REPO_ROOT" ls-remote --exit-code --tags origin "refs/tags/${RELEASE_TAG}" >"$tag_ls_out" 2>"$tag_ls_err"; then
  echo "❌ Удалённый Git-тег $RELEASE_TAG уже существует (даже если Release отсутствует)." >&2
  echo "   Перезапись/повторная публикация этой версии запрещена." >&2
  exit 1
else
  git_ls_rc=$?
  # git ls-remote --exit-code возвращает 2, если refs не найдены; другие коды — ошибка связи/доступа.
  if [[ "$git_ls_rc" -eq 2 ]]; then
    :
  else
    echo "❌ Не удалось проверить существование удалённого Git-тега $RELEASE_TAG (rc=$git_ls_rc)." >&2
    echo "   Скрипт останавливается, чтобы не трактовать неопределённость как отсутствие тега." >&2
    sed -n '1,5p' "$tag_ls_err" >&2 || true
    exit 1
  fi
fi

# ============ Шаг 10: создать релиз ============
echo "🚀 Создаю релиз $RELEASE_TAG (загрузка $SIZE)..."
gh release create "$RELEASE_TAG" \
  --title "Relic CLAP $VERSION" \
  --notes "Relic Free Audio Plugin Suite — ${#EXPECTED_CLAP[@]} CLAP plugins.

Обновление из архива апстрима \`${ZIP##*/}\` — извлечены только CLAP-плагины, VST3 и документация не включены. Перепаковано в tar.zst (zstd --ultra -22), воспроизводимо." \
  "$TARGET"

echo "✅ Релиз создан: https://github.com/${REPO_SLUG}/releases/tag/${RELEASE_TAG}"

# ============ Шаг 10b: обязательная проверка опубликованного asset ============
# Не патчим pkg, пока не убедились, что GitHub Release и asset опубликованы корректно.
release_view_err="$STAGE_DIR/gh-release-view.err"
release_view_json="$STAGE_DIR/gh-release-view.json"
if ! gh release view "$RELEASE_TAG" --repo "$REPO_SLUG" --json tagName,isDraft,assets >"$release_view_json" 2>"$release_view_err"; then
  echo "❌ Не удалось проверить созданный GitHub Release $RELEASE_TAG." >&2
  echo "   Nix-файл не будет изменён. Проверьте состояние релиза вручную." >&2
  sed -n '1,5p' "$release_view_err" >&2 || true
  exit 1
fi

release_tag_actual=$(jq -r '.tagName // empty' "$release_view_json")
release_is_draft=$(jq -r 'if .isDraft == null then "null" else (.isDraft|tostring) end' "$release_view_json")
asset_name_actual=$(jq -r --arg name "$ASSET_NAME" '.assets[]? | select(.name == $name) | .name // empty' "$release_view_json" | head -n1)
asset_size_actual=$(jq -r --arg name "$ASSET_NAME" '.assets[]? | select(.name == $name) | if .size == null then "null" else (.size|tostring) end' "$release_view_json" | head -n1)
asset_state_actual=$(jq -r --arg name "$ASSET_NAME" '.assets[]? | select(.name == $name) | .state // empty' "$release_view_json" | head -n1)
asset_digest_actual=$(jq -r --arg name "$ASSET_NAME" '.assets[]? | select(.name == $name) | .digest // empty' "$release_view_json" | head -n1)
asset_count=$(jq -r --arg name "$ASSET_NAME" '[.assets[]? | select(.name == $name)] | length' "$release_view_json")

if [[ "$release_tag_actual" != "$RELEASE_TAG" ]]; then
  echo "❌ Проверка релиза не пройдена: tagName='$release_tag_actual', ожидался '$RELEASE_TAG'." >&2
  exit 1
fi
if [[ "$release_is_draft" != "false" ]]; then
  echo "❌ Проверка релиза не пройдена: релиз $RELEASE_TAG является draft или состояние isDraft неизвестно." >&2
  exit 1
fi
if [[ "$asset_count" != "1" ]]; then
  echo "❌ Проверка релиза не пройдена: ожидался ровно 1 asset с именем $ASSET_NAME, найдено: $asset_count." >&2
  exit 1
fi
if [[ "$asset_name_actual" != "$ASSET_NAME" ]]; then
  echo "❌ Проверка релиза не пройдена: имя asset не совпадает (получено '$asset_name_actual')." >&2
  exit 1
fi
if [[ "$asset_size_actual" != "$SIZE_BYTES" ]]; then
  echo "❌ Проверка релиза не пройдена: размер asset=$asset_size_actual байт, локальный=$SIZE_BYTES байт." >&2
  exit 1
fi
if [[ -n "$asset_state_actual" && "$asset_state_actual" != "uploaded" ]]; then
  echo "❌ Проверка релиза не пройдена: состояние asset='$asset_state_actual' (ожидалось uploaded)." >&2
  exit 1
fi

# Digest проверяем только при достоверно сопоставимом формате sha256:<hex>.
if [[ -n "$asset_digest_actual" ]]; then
  if [[ "$asset_digest_actual" == sha256:* ]] && command -v sha256sum >/dev/null 2>&1; then
    local_sha256_hex=$(sha256sum "$TARGET" | awk '{print $1}')
    if [[ "$asset_digest_actual" != "sha256:${local_sha256_hex}" ]]; then
      echo "❌ Проверка релиза не пройдена: digest asset не совпадает с локальным SHA-256." >&2
      exit 1
    fi
    echo "✅ Asset проверен: имя, размер и SHA-256 digest совпадают."
  else
    echo "✅ Asset проверен: имя и размер совпадают (digest не сравнивался: формат/инструмент несопоставим)."
  fi
else
  echo "✅ Asset проверен: имя и размер совпадают (digest не предоставлен GitHub API)."
fi

# ============ Шаг 11: дождаться CDN ============
if [[ "$WAIT_CDN" -eq 1 ]]; then
  echo "⏳ Жду, пока CDN отдаст $RELEASE_URL..."
  deadline=$(( $(date +%s) + 180 ))
  while (( $(date +%s) < deadline )); do
    code=$(curl -sIL -o /dev/null -w '%{http_code}' "$RELEASE_URL" || echo 000)
    if [[ "$code" == "200" ]]; then
      echo "✅ CDN готов"
      break
    fi
    sleep 5
  done
  if [[ "$code" != "200" ]]; then
    echo "⚠️  CDN не отдал 200 за 3 минуты (последний код: $code)" >&2
    echo "   Попробуйте nix build позже — объект в S3 уже точно есть." >&2
  fi
fi

# ============ Шаг 12: пропатчить деривацию ============
echo "✏️  Обновляю $PKG_FILE..."

# Не перезаписываем исходный файл, если он изменился после preflight/baseline.
if [[ -z "${BASELINE_FILE:-}" || ! -f "$BASELINE_FILE" ]]; then
  echo "❌ Внутренняя ошибка: baseline-копия pkg-файла не создана." >&2
  exit 1
fi
if ! cmp -s -- "$BASELINE_FILE" "$PKG_FILE"; then
  echo "❌ Исходный pkg-файл изменился после предварительной проверки." >&2
  echo "   Обновление отменено, чтобы не перезаписать чужие изменения." >&2
  exit 1
fi

pkg_tmp=$(mktemp "$STAGE_DIR/pkg_relic-clap.XXXXXX.nix")
cp -- "$PKG_FILE" "$pkg_tmp"

sed -i -E \
  -e "s|^([[:space:]]*version = )\"[^\"]*\"|\\1\"$VERSION\"|" \
  -e "s|^([[:space:]]*url = )\"[^\"]*\"|\\1\"$RELEASE_URL\"|" \
  -e "s|^([[:space:]]*hash = )\"sha256-[^\"]*\"|\\1\"$HASH\"|" \
  "$pkg_tmp"

# Проверяем, что все три поля обновлены и имеют ожидаемые значения.
version_line=$(grep -E '^[[:space:]]*version = "[^"]*";$' "$pkg_tmp" || true)
url_line=$(grep -E '^[[:space:]]*url = "[^"]*";$' "$pkg_tmp" || true)
hash_line=$(grep -E '^[[:space:]]*hash = "sha256-[^"]*";$' "$pkg_tmp" || true)

[[ "$(printf '%s\n' "$version_line" | grep -c .)" -eq 1 ]] || { echo "❌ Не удалось однозначно обновить version в $PKG_FILE" >&2; exit 1; }
[[ "$(printf '%s\n' "$url_line" | grep -c .)" -eq 1 ]] || { echo "❌ Не удалось однозначно обновить url в $PKG_FILE" >&2; exit 1; }
[[ "$(printf '%s\n' "$hash_line" | grep -c .)" -eq 1 ]] || { echo "❌ Не удалось однозначно обновить hash в $PKG_FILE" >&2; exit 1; }

[[ "$version_line" == *"\"$VERSION\";" ]] || { echo "❌ version в pkg не соответствует ожидаемому значению: $VERSION" >&2; exit 1; }
[[ "$url_line" == *"\"$RELEASE_URL\";" ]] || { echo "❌ url в pkg не соответствует ожидаемому значению" >&2; exit 1; }
[[ "$hash_line" == *"\"$HASH\";" ]] || { echo "❌ hash в pkg не соответствует ожидаемому значению" >&2; exit 1; }

# Разрешаем только ожидаемые изменения трёх полей.
pkg_diff=$(diff -u -- "$PKG_FILE" "$pkg_tmp" || true)
if [[ -z "$pkg_diff" ]]; then
  echo "❌ После патча pkg-файл не изменился (ожидались обновления version/url/hash)." >&2
  exit 1
fi

unexpected_diff_lines=$(printf '%s\n' "$pkg_diff" | grep -E '^[+-]' | grep -vE '^[+-]{3} ' | grep -vE '^[+-][[:space:]]*version = "' | grep -vE '^[+-][[:space:]]*url = "' | grep -vE '^[+-][[:space:]]*hash = "sha256-' || true)
if [[ -n "$unexpected_diff_lines" ]]; then
  echo "❌ Обнаружены неожиданные изменения в pkg-файле; замена отменена." >&2
  printf '%s\n' "$unexpected_diff_lines" >&2
  exit 1
fi

echo
echo "=== diff $PKG_FILE ==="
printf '%s\n' "$pkg_diff"

[[ -n "${PKG_ORIG_MODE:-}" ]] || { echo "❌ Внутренняя ошибка: не сохранён исходный режим pkg-файла." >&2; exit 1; }

pkg_dir=$(dirname -- "$PKG_FILE")
pkg_base=$(basename -- "$PKG_FILE")
PKG_TARGET_TMP=$(mktemp -- "$pkg_dir/.$pkg_base.tmp.XXXXXX")
install -m "$PKG_ORIG_MODE" -- "$pkg_tmp" "$PKG_TARGET_TMP"
mv -f -- "$PKG_TARGET_TMP" "$PKG_FILE"
PKG_TARGET_TMP=""

# Проверяем, что режим после атомарной замены сохранён.
new_mode=$(stat -c '%a' -- "$PKG_FILE")
if [[ "$new_mode" != "$PKG_ORIG_MODE" ]]; then
  echo "❌ После замены режим файла изменился: ожидался $PKG_ORIG_MODE, получен $new_mode" >&2
  exit 1
fi

# ============ Шаг 13: commit / push ============
if [[ "$NO_COMMIT" -eq 0 ]]; then
  pkg_rel="${PKG_FILE#"$REPO_ROOT"/}"

  # Повторная проверка перед commit: состояние Git могло измениться во время работы.
  if [[ -z "$(git -C "$REPO_ROOT" status --porcelain -- "$pkg_rel")" ]]; then
    echo "❌ После патча целевой файл не выглядит изменённым: $pkg_rel" >&2
    echo "   Коммит отменён; проверь состояние репозитория вручную." >&2
    exit 1
  fi
  if ! git -C "$REPO_ROOT" diff --cached --quiet --; then
    echo "❌ Перед commit в индексе появились staged-изменения." >&2
    echo "   Коммит отменён, чтобы не захватить посторонние изменения." >&2
    git -C "$REPO_ROOT" diff --cached --name-only -- >&2 || true
    exit 1
  fi

  # Сравниваем текущий файл с проверенным эталоном патча перед commit.
  if [[ -z "${pkg_tmp:-}" || ! -f "$pkg_tmp" ]]; then
    echo "❌ Внутренняя ошибка: отсутствует эталон проверенного pkg-патча." >&2
    exit 1
  fi
  if ! cmp -s -- "$pkg_tmp" "$PKG_FILE"; then
    echo "❌ Целевой pkg-файл изменился после проверки патча." >&2
    echo "   Коммит отменён, чтобы не зафиксировать непроверенное содержимое." >&2
    exit 1
  fi

  # Коммитим только целевой pkg-файл. --only не захватывает другие staged изменения,
  # но не защищает от подмены содержимого рабочего файла; поэтому выше есть cmp-проверка.
  git -C "$REPO_ROOT" commit --only -m "${RELEASE_PREFIX}: ${VERSION} через GitHub Releases" -- "$pkg_rel"
  echo "✅ Закоммичено: ${RELEASE_PREFIX}: ${VERSION}"

  if [[ "$DO_PUSH" -eq 1 ]]; then
    git -C "$REPO_ROOT" push
    echo "✅ Запушено"
  fi
fi

# ============ Шаг 14: build ============
if [[ "$DO_BUILD" -eq 1 ]]; then
  cd "$REPO_ROOT"
  echo "🔨 nix build .#relic-clap -L"
  nix build .#relic-clap -L
  ls -la result/lib/clap/
fi

# ============ Финал ============
echo
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Готово."
echo "  📦 Релиз:       https://github.com/${REPO_SLUG}/releases/tag/${RELEASE_TAG}"
echo "  🔗 URL в nix:   $RELEASE_URL"
echo "  🔑 Хеш:         $HASH"
if [[ "$NO_COMMIT" -eq 0 && "$DO_PUSH" -eq 0 ]]; then
  echo "  📝 Дальше:      git push"
fi
if [[ "$DO_BUILD" -eq 0 ]]; then
  echo "  🔨 Проверка:    nix build .#relic-clap -L"
fi
echo "  🚀 Установка:   sudo nixos-rebuild switch --flake .#Lucerno-PC"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
