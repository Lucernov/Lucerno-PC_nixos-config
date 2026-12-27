#!/usr/bin/env bash
# update-all-pkgs.sh — единый скрипт обновления пакетов.
#
# Часть 1: AUR / HTML / API → правит pkgs/versions.nix (9 пакетов).
# Часть 2: nix-update     → правит pkgs/pkg_*.nix     (10 пакетов).
#
# НЕ используем set -e: хотим продолжать после ошибок отдельных пакетов.
# Критичные ошибки (нет файла, нет утилиты) → явный exit 1.
#
# Все инкременты счётчиков — в форме x=$((x + 1)), а не (( x++ )),
# потому что post-increment возвращает СТАРОЕ значение: при x=0 это
# exit-код 1, и если когда-нибудь будет включён `set -e`, скрипт упадёт
# на первом же успешном обновлении.
#
# ─────────────────────────────────────────────────────────────────
# ВАЖНО про пакеты с общими хелперами (lib/mk-*.nix):
# ─────────────────────────────────────────────────────────────────
# Часть пакетов собрана через хелперы в pkgs/lib/ (je8086, ostirus,
# drumlabooh, drumlabooh-multi). В их "тонких" файлах pkg_<name>.nix
# лежит ТОЛЬКО конфиг хелпера (version/hash/product), а сам
# stdenv.mkDerivation — в lib/mk-*.nix.
#
# `nix-update <name> --flake` без флагов следует за позицией атрибута
# до lib/mk-*.nix, не находит там литерал `version = "..."` (там это
# параметр функции), и молча завершается с "No changes detected".
#
# Решение — `--override-filename pkgs/pkg_<name>.nix`: nix-update
# резолвит пакет через flake как обычно, но version/hash ищет и
# записывает в УКАЗАННЫЙ файл. Это работает и не путает пары
# je8086/ostirus и drumlabooh/drumlabooh-multi (у каждого — свой файл).
#
# Пакеты БЕЗ хелперов (pitchnet, tape-echo-2, music-pattern-generator,
# shortcircuit-xt, tdr-nova) — плоские, --override-filename им не нужен.

set -uo pipefail

# ---------- аргументы: [--force] [repo_root] ----------
FORCE=0
REPO_ARG=""
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    -h|--help)
      echo "Usage: $0 [--force] [repo_root]"
      echo "  --force      всегда перекачивать файл (даже если версия совпадает)"
      echo "  repo_root    путь к репозиторию (по умолчанию — git toplevel или \$PWD)"
      exit 0 ;;
    -*) echo "❌ Неизвестный флаг: $arg"; exit 1 ;;
    *)  REPO_ARG="$arg" ;;
  esac
done

REPO_ROOT="${REPO_ARG:-$(git rev-parse --show-toplevel 2>/dev/null || echo "$PWD")}"
cd "$REPO_ROOT" || { echo "❌ Не могу перейти в $REPO_ROOT"; exit 1; }

VERSIONS_FILE="$REPO_ROOT/pkgs/versions.nix"
[[ -f "$VERSIONS_FILE" ]] || { echo "❌ Не найден $VERSIONS_FILE"; exit 1; }

for cmd in curl jq nix git nix-update nix-instantiate xxd base64; do
  command -v "$cmd" &>/dev/null || { echo "❌ Нет '$cmd'"; exit 1; }
done

declare -a OK=() FAIL=() SKIP=()

# Общие таймауты curl (connect / общий). HTTP-ошибки считаются ошибкой там,
# где используется -f; сетевые таймауты не должны вешать скрипт.
CURL_CONNECT_TIMEOUT=10
CURL_MAX_TIME=60
curl_net() {
  curl --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" "$@"
}

# ---------- GITHUB_TOKEN ----------
TOKEN=$(grep -oE '(ghp_[A-Za-z0-9]+|github_pat_[A-Za-z0-9_]+)' /run/agenix/github-token 2>/dev/null | head -1 || true)
if [[ -n "$TOKEN" ]]; then
  export GITHUB_TOKEN="$TOKEN"
  echo "🔑 GITHUB_TOKEN найден"
else
  echo "⚠️  GITHUB_TOKEN не найден — shortcircuit-xt пропустится"
fi

# ================================================================
#  PREFLIGHT (до любых мутаций)
# ================================================================
# Не требуем чистоты всего репозитория: проверяем только файлы, которые
# этот скрипт может изменить.
git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
  echo "❌ $REPO_ROOT не является Git-репозиторием" >&2
  exit 1
}

[[ -r "$VERSIONS_FILE" && -w "$VERSIONS_FILE" ]] || {
  echo "❌ $VERSIONS_FILE недоступен для чтения/записи" >&2
  exit 1
}

VERSIONS_REL="${VERSIONS_FILE#"$REPO_ROOT"/}"
if [[ -n "$(git -C "$REPO_ROOT" status --porcelain -- "$VERSIONS_REL" 2>/dev/null)" ]]; then
  echo "❌ $VERSIONS_REL уже имеет локальные изменения (staged/unstaged/untracked)." >&2
  echo "   Скрипт не будет перезаписывать его поверх чужих правок." >&2
  exit 1
fi

# Целевые tracked-файлы пакетов, которые обрабатываются через nix-update.
# Список фиксирован под текущую архитектуру скрипта.
declare -a NIX_UPDATE_TARGET_FILES=(
  "pkgs/pkg_je8086.nix"
  "pkgs/pkg_ostirus.nix"
  "pkgs/pkg_drumlabooh.nix"
  "pkgs/pkg_drumlabooh-multi.nix"
  "pkgs/pkg_pitchnet.nix"
  "pkgs/pkg_tape-echo-2.nix"
  "pkgs/pkg_music-pattern-generator.nix"
  "pkgs/pkg_shortcircuit-xt.nix"
  "pkgs/pkg_tdr-nova.nix"
  "pkgs/pkg_linux-mcp.nix"
)

for rel in "${NIX_UPDATE_TARGET_FILES[@]}"; do
  local_path="$REPO_ROOT/$rel"
  [[ -e "$local_path" ]] || { echo "❌ Целевой файл не найден: $rel" >&2; exit 1; }
  [[ -w "$local_path" ]] || { echo "❌ Целевой файл недоступен для записи: $rel" >&2; exit 1; }
  if [[ -n "$(git -C "$REPO_ROOT" status --porcelain -- "$rel" 2>/dev/null)" ]]; then
    echo "❌ $rel уже имеет локальные изменения (staged/unstaged/untracked)." >&2
    echo "   Скрипт не будет перезаписывать целевой pkg-файл поверх чужих правок." >&2
    exit 1
  fi
done

# ================================================================
#  ХЕЛПЕРЫ (из update-aur-pkgs.sh)
# ================================================================

# Разделитель sed: его нет ни в base64 (A-Za-z0-9+/=), ни в URL
SEP=$'\001'
esc() { printf '%s' "$1" | sed 's/[\\&]/\\&/g'; }
get_field() { sed -n "/^  $2 *= *{/,/^  };/{ s/.*$3 *= *\"\([^\"]*\)\".*/\1/p }" "$1" | head -1; }
set_field() { local s; s=$(esc "$4")
  sed -i "/^  $2 *= *{/,/^  };/ s${SEP}$3 *= *\"[^\"]*\";${SEP}$3 = \"${s}\";${SEP}" "$1"; }

# ---------------- валидация внешних данных ----------------
# Значения должны быть безопасны для Nix-строки "..." и для sed replacement.
# Управляющие символы/переводы строк запрещены.
has_unsafe_chars() {
  local v="$1"
  [[ "$v" == *$'\n'* || "$v" == *$'\r'* || "$v" == *$'\t'* ]] && return 0
  [[ "$v" == *"$SEP"* ]] && return 0
  # Запрещаем управляющие ASCII (0x00-0x1F, 0x7F)
  if printf '%s' "$v" | LC_ALL=C grep -q '[[:cntrl:]]'; then
    return 0
  fi
  return 1
}

validate_version() {
  local v="$1"
  [[ -n "$v" ]] || return 1
  has_unsafe_chars "$v" && return 1
  # Не допускаем кавычку/обратный слэш/интерполяцию Nix ${ в строковом значении.
  [[ "$v" == *'"'* || "$v" == *'\'* || "$v" == *'${'* ]] && return 1
  # Разрешаем типичные символы версий/дат/коммитов, включая epoch (1:2.3.4-1).
  # Формат: необязательный epoch <digits>:
  #         затем сегмент, начинающийся с буквы/цифры,
  #         затем безопасные символы версии.
  [[ "$v" =~ ^([0-9]+:)?[A-Za-z0-9][A-Za-z0-9._+~-]*$ ]]
}

validate_url() {
  local u="$1"
  [[ -n "$u" ]] || return 1
  has_unsafe_chars "$u" && return 1
  [[ "$u" == *'"'* || "$u" == *'\'* || "$u" == *'${'* ]] && return 1
  [[ "$u" =~ ^https?://[^[:space:]]+$ ]]
}

validate_sri_hash() {
  local h="$1" algo b64 decoded_len expected_len
  [[ -n "$h" ]] || return 1
  has_unsafe_chars "$h" && return 1
  [[ "$h" == *'"'* || "$h" == *'\'* || "$h" == *'${'* ]] && return 1
  # SRI: <algo>-<base64>. Поддерживаем алгоритмы, реально используемые/допустимые
  # для nix hash / fetchurl в текущей экосистеме.
  [[ "$h" =~ ^(sha256|sha512|sha1)-([A-Za-z0-9+/]+={0,2})$ ]] || return 1
  algo="${BASH_REMATCH[1]}"
  b64="${BASH_REMATCH[2]}"
  case "$algo" in
    sha256) expected_len=32 ;;
    sha512) expected_len=64 ;;
    sha1)   expected_len=20 ;;
    *) return 1 ;;
  esac
  # Проверяем корректность Base64 и реальную длину digest.
  decoded_len=$(printf '%s' "$b64" | base64 -d 2>/dev/null | wc -c | tr -d ' ') || return 1
  [[ "$decoded_len" == "$expected_len" ]]
}

# ---------------- безопасное обновление versions.nix ----------------
CURRENT_VERSIONS_BACKUP=""
CURRENT_VERSIONS_TMP=""

cleanup_versions_tmp() {
  # Удаляем только рабочий tmp. Backup удаляется отдельно и только после
  # подтверждённого успеха или после успешного rollback.
  if [[ -n "$CURRENT_VERSIONS_TMP" && -f "$CURRENT_VERSIONS_TMP" ]]; then
    rm -f -- "$CURRENT_VERSIONS_TMP" || true
  fi
  CURRENT_VERSIONS_TMP=""
}

cleanup_versions_on_exit() {
  cleanup_versions_tmp
  # Backup намеренно НЕ удаляем автоматически: удаление разрешено только после
  # подтверждённого успеха конкретной операции.
  if [[ -n "$CURRENT_VERSIONS_BACKUP" && -f "$CURRENT_VERSIONS_BACKUP" ]]; then
    echo "⚠️  Временная резервная копия осталась: $CURRENT_VERSIONS_BACKUP" >&2
  fi
}

cleanup_versions_on_signal() {
  cleanup_versions_tmp
  if [[ -n "$CURRENT_VERSIONS_BACKUP" && -f "$CURRENT_VERSIONS_BACKUP" ]]; then
    echo "⚠️  Прервано. Резервная копия сохранена: $CURRENT_VERSIONS_BACKUP" >&2
  fi
  exit 130
}

trap cleanup_versions_on_exit EXIT
trap cleanup_versions_on_signal INT TERM

copy_preserving_mode() {
  local src="$1" dst="$2"
  cp -- "$src" "$dst" || return 1
  chmod --reference="$src" "$dst" 2>/dev/null || chmod "$(stat -c '%a' "$src")" "$dst" || return 1
}

atomic_replace_file() {
  local tmp="$1" target="$2"
  mv -f -- "$tmp" "$target"
}

count_field_in_block() {
  local file="$1" name="$2" field="$3"
  sed -n "/^  ${name} = {/,/^  };/{ /^[[:space:]]*${field} = \".*\";[[:space:]]*$/p; }" "$file" | wc -l | tr -d ' '
}

verify_versions_block() {
  local file="$1" name="$2" version="$3" url="$4" hash="$5"
  local cv cu ch nv nu nh
  cv=$(get_field "$file" "$name" version)
  cu=$(get_field "$file" "$name" url)
  ch=$(get_field "$file" "$name" hash)
  nv=$(count_field_in_block "$file" "$name" version)
  nu=$(count_field_in_block "$file" "$name" url)
  nh=$(count_field_in_block "$file" "$name" hash)

  [[ "$nv" == "1" && "$nu" == "1" && "$nh" == "1" ]] || return 1
  [[ "$cv" == "$version" && "$cu" == "$url" && "$ch" == "$hash" ]] || return 1
  return 0
}

parse_nix_file() {
  local file="$1"
  nix-instantiate --parse "$file" >/dev/null 2>&1
}

restore_versions_from_backup() {
  local backup="$1" target="$2"
  local tmp_restore="" backup_mode target_mode
  backup_mode=$(stat -c '%a' "$backup" 2>/dev/null) || return 1
  tmp_restore=$(mktemp "${target}.restore.XXXXXX") || return 1
  if ! copy_preserving_mode "$backup" "$tmp_restore"; then
    rm -f -- "$tmp_restore" || true
    return 1
  fi
  if ! atomic_replace_file "$tmp_restore" "$target"; then
    rm -f -- "$tmp_restore" || true
    return 1
  fi
  if ! cmp -s "$backup" "$target"; then
    return 1
  fi
  target_mode=$(stat -c '%a' "$target" 2>/dev/null) || return 1
  [[ "$backup_mode" == "$target_mode" ]] || return 1
  return 0
}

# Первая группа захвата из HTML (perl-regex, \K и lookahead работают)
html_match() { printf '%s' "$1" | tr '\n' ' ' | grep -oP "$2" | head -1 || true; }

# Хеш из PKGBUILD: sha256/sha512, обычный и _x86_64, многострочный, SKIP отсекается
extract_hash() {  # pkgbuild idx -> "algo hex"
  local flat sums algo suffix h want
  # [FIX] Раньше комментарии в PKGBUILD попадали в arr[] и сдвигали индексы.
  # Пример «ловушки»:
  #   sha256sums=('aaa...'
  #               # fallback
  #               'bbb...')
  #   → read -r -a arr давал [aaa..., #, fallback, bbb...], и $2 брал "#"
  #   вместо "bbb...". Молчаливо, без ошибки.
  #
  # sed 's/#.*//' построчно режет комментарии. Хеши никогда не содержат '#'
  # (только hex), так что безопасно. URL в source=() тоже не путает — мы
  # грепаем только sha*sums-строки, до которых URL-строки с # не доживают.
  flat=$(printf '%s' "$1" | sed 's/#.*//' | tr '\n\t' '  ')
  for algo in sha256 sha512; do
    [[ "$algo" == sha256 ]] && want=64 || want=128
    for suffix in _x86_64 ''; do
      sums=$(printf '%s' "$flat" | grep -oP "${algo}sums${suffix}\s*=\s*\(\K[^)]*" | head -1 || true)
      [[ -n "$sums" ]] || continue
      local -a arr; read -r -a arr <<< "$(printf '%s' "$sums" | tr -d "'\"")"
      h="${arr[$2]:-}"
      if [[ "${#h}" -eq "$want" && "$h" =~ ^[a-fA-F0-9]+$ ]]; then
        printf '%s %s' "$algo" "$h"; return 0
      fi
    done
  done
  return 1
}

hex_to_sri() {  # algo hex
  nix hash convert --hash-algo "$1" --from base16 --to sri "$2" 2>/dev/null \
    || printf '%s-%s' "$1" "$(printf '%s' "$2" | xxd -r -p | base64 | tr -d '\n')"
}

# SRI-хеш скачиванием. nix-prefetch-url печатает base32, а НЕ SRI — берём --json
prefetch_sha256() {  # url -> sha256-...
  local err h; err=$(mktemp)
  h=$(nix store prefetch-file --json \
        --option substitute false --option connect-timeout 10 \
        "$1" 2>"$err" | jq -r '.hash // empty') || h=""
  if [[ -z "$h" ]]; then
    echo "      ↳ причина:" >&2; tail -3 "$err" | sed 's/^/        /' >&2
  fi
  rm -f "$err"; printf '%s' "$h"
}

remote_size() { curl_net -fsSI "$1" | tr -d '\r' | awk 'tolower($1)=="content-length:"{print $2}' || true; }

# ================================================================
#  РЕЕСТР AUR / API / HTML
# ================================================================
# AUR : nix-имя | имя-в-AUR              | шаблон URL (%s = версия) | индекс в sha*sums
# API : nix-имя | https://…JSON          | jq-фильтр версии         | jq-фильтр URL
# HTML: nix-имя | html:https://…страница | regex версии (\K)        | re:regex URL  или  готовый URL
PACKAGES=(
  "numa-player|numaplayer|https://www.studiologic-music.com/api/get-files/NumaPlayer_%s.deb|0"
  "sforzando|plogue-sforzando|https://sforzando.s3.us-east-1.amazonaws.com/LINUX_plogue-sforzando_%s_x86_64.zip|2"
  "tal-vocoder-2|tal-vocoder-clap-bin|https://tal-software.com/downloads/plugins/TAL-Vocoder-2_64_linux.zip|0"
  "mtpdk|https://www.powerdrumkit.com/API_linux_AUR.php?product=mtpdk2_free&format_and_os=VST3-64bit-Linux|.latest_version|.source_url"
  "amp-locker|html:https://audioassault.mx/downloadAudioAssault|Amp Locker v\K[0-9.]+|https://audioassaultdownloads.s3.amazonaws.com/AmpLocker/AmpLocker109/AmpLockerLinux.zip"
  "drum-locker|html:https://audioassault.mx/downloadAudioAssault|Drum Locker v\K[0-9.]+|https://audioassaultdownloads.s3.amazonaws.com/AmpLocker/AmpLocker109/DrumLockerLinux.zip"
  "lostSamplers|html:https://superflydsp.com/index.php/lost-sampler-freeware/|LostSamplers_\K[0-9.]+(?=_Linux)|re:https://superflydsp\.com/wp-content/uploads/[A-Za-z0-9/._-]*Linux\.zip"
  "lostVinyls|html:https://superflydsp.com/index.php/lost-vinyls-freeware/|Lost-vinyls_v\K[0-9.]+(?=_Linux)|re:https://superflydsp\.com/wp-content/uploads/[A-Za-z0-9/._-]*Linux\.zip"
  "lostTapes|html:https://superflydsp.com/index.php/lost-tapes-freeware/||re:https://superflydsp\.com/wp-content/uploads/[A-Za-z0-9/._-]*Linux\.zip"
)

# ================================================================
#  [1/2] ОБНОВЛЕНИЕ versions.nix (AUR / HTML / API)
# ================================================================
update_via_versions_nix() {
  local entry nix_name src f3 f4 mode page
  local cur_v cur_u cur_h version url fresh versioned trust hash
  local json html info raw base v pb hs algo hex backup
  local updated=0 failed=0
  # Накапливаем имена проваленных пакетов, чтобы в конце положить
  # их в глобальный FAIL одной записью "aur:pkg1 pkg2 …". Так итоговая
  # сводка показывает не абстрактный "aur-batch", а конкретный список.
  local -a FAILED_AUR=()

  echo "🚀 Обновление пакетов (AUR / API / HTML)..."

  for entry in "${PACKAGES[@]}"; do
    IFS='|' read -r nix_name src f3 f4 <<< "$entry"
    case "$src" in
      html:*) mode=html; page="${src#html:}" ;;
      http*)  mode=api ;;
      *)      mode=aur ;;
    esac
    echo "🔍 $nix_name [$mode]"
    grep -q "^  $nix_name *= *{" "$VERSIONS_FILE" \
      || { echo "   ⚠️  нет блока в versions.nix"
           failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }

    cur_v=$(get_field "$VERSIONS_FILE" "$nix_name" version)
    cur_u=$(get_field "$VERSIONS_FILE" "$nix_name" url)
    cur_h=$(get_field "$VERSIONS_FILE" "$nix_name" hash)

    # ---------- 1. version + url ----------
    version=""; url=""; fresh=0
    if [[ $mode == api ]]; then
      json=$(curl_net -fsS "$src") || json=""
      [[ -n "$json" ]] || { echo "   ⚠️  API недоступен"
                            failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }
      version=$(printf '%s' "$json" | jq -r "$f3 // empty")
      url=$(printf '%s' "$json" | jq -r "$f4 // empty")
      [[ -n "$version" ]] && fresh=1
      echo "   🌐 API: ${version:-?}"
    elif [[ $mode == html ]]; then
      html=$(curl_net -fsSL "$page") || html=""
      [[ -n "$html" ]] || { echo "   ⚠️  страница недоступна"
                            failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }
      [[ -n "$f3" ]] && version=$(html_match "$html" "$f3")
      if [[ -n "$version" ]]; then fresh=1; else version="$cur_v"; fi
      if [[ "$f4" == re:* ]]; then url=$(html_match "$html" "${f4#re:}"); else url="$f4"; fi
      echo "   🌐 страница: ${version:-?}"
    else
      info=$(curl_net -fsS "https://aur.archlinux.org/rpc/?v=5&type=info&arg[]=$src") || info=""
      [[ -n "$info" ]] || { echo "   ⚠️  AUR недоступен"
                            failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }
      raw=$(printf '%s' "$info" | jq -r '.results[0].Version // empty')
      base=$(printf '%s' "$info" | jq -r '.results[0].PackageBase // empty')
      [[ -n "$raw" ]] || { echo "   ⚠️  пакет не найден в AUR"
                           failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }
      [[ -n "$base" ]] || base="$src"
      v="${raw#*:}"; version="${v%-*}"          # epoch и pkgrel долой
      url="${f3//%s/$version}"
    fi
    [[ -n "$version" && -n "$url" ]] \
      || { echo "   ⚠️  не получены version/url"
           failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }

    # Версия внутри URL → смена версии гарантированно меняет файл
    versioned=0; [[ "$url" == *"$version"* ]] && versioned=1
    # Доверяем номеру версии? Вендор (API/HTML) — да, если версия реально прочитана.
    # AUR — только если URL версионный (осиротевший AUR может отставать).
    if [[ $mode == aur ]]; then trust=$versioned; else trust=$fresh; fi

    # ---------- 2. хеш ----------
    hash=""
    # Дешёвый путь: хеш из PKGBUILD, без скачивания (только AUR + версионный URL)
    if [[ $mode == aur ]] && (( versioned )); then
      if pb=$(curl_net -fsS "https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h=$base"); then
        if hs=$(extract_hash "$pb" "$f4") && [[ -n "$hs" ]]; then
          read -r algo hex <<< "$hs"
          hash=$(hex_to_sri "$algo" "$hex") || hash=""
          [[ "$hash" =~ ^sha(256|512)-[A-Za-z0-9+/=]+$ ]] || hash=""
          [[ -n "$hash" ]] && echo "   🔑 $algo из PKGBUILD [$f4] (pkgbase: $base)"
        fi
      fi
    fi
    # Дорогой путь: сверяем сам файл
    if [[ -z "$hash" ]]; then
      if (( trust && ! FORCE )) && [[ "$cur_v" == "$version" && "$cur_u" == "$url" && -n "$cur_h" ]]; then
        echo "   ✅ актуально ($version)"; continue
      fi
      echo "   ⏳ качаем файл ($(remote_size "$url") байт)"
      hash=$(prefetch_sha256 "$url") || hash=""
      [[ -n "$hash" ]] || { echo "   ❌ хеш не получен"
                            failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }
      echo "   🔑 $hash"
    fi

    # ---------- 2.1. валидация внешних данных ----------
    if ! validate_version "$version"; then
      echo "   ❌ Некорректная версия (пустая/небезопасная): $version" >&2
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi
    if ! validate_url "$url"; then
      echo "   ❌ Некорректный URL (пустой/небезопасный): $url" >&2
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi
    if ! validate_sri_hash "$hash"; then
      echo "   ❌ Некорректный SRI hash (неподдерживаемый/небезопасный): $hash" >&2
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi

    # ---------- 3. сравнение и запись ----------
    # [КОММЕНТАРИЙ] Особый случай: version и url совпадают, но алгоритм хеша
    # другой. Возможные причины:
    #   (a) апстрим перешёл на другой алгоритм БЕЗ смены версии (редистрибуция);
    #   (b) миграция nix-конфига (мы сами решили sha256→sha512).
    # В случае (a) оставляем старый хеш: файл не менялся, значит sha256
    # всё ещё валиден; пересчитывать через --force — если сомневаешься.
    # В случае (b) пользователь обновит вручную через --force.
    if [[ "$cur_v" == "$version" && "$cur_u" == "$url" && -n "$cur_h" && "${cur_h%%-*}" != "${hash%%-*}" ]]; then
      echo "   ✅ актуально ($version), хеш оставлен ${cur_h%%-*}"
      echo "      (алгоритм в new-хеше: ${hash%%-*}, оставляем старый; --force перезапишет)"
      continue
    fi
    if [[ "$cur_v" == "$version" && "$cur_u" == "$url" && "$cur_h" == "$hash" ]]; then
      echo "   ✅ актуально ($version)"; continue
    fi
    [[ "$cur_v" != "$version" ]] && echo "   📦 версия: $cur_v → $version"
    [[ "$cur_u" != "$url" ]]     && echo "   🔗 URL изменён"
    [[ "$cur_h" != "$hash" ]]    && echo "   🔑 хеш: ${cur_h:0:24}… → ${hash:0:24}…"

    # Безопасная схема записи: backup + tmp в каталоге versions.nix + проверки + atomic mv.
    CURRENT_VERSIONS_BACKUP=""
    CURRENT_VERSIONS_TMP=""

    backup=$(mktemp "${VERSIONS_FILE}.backup.XXXXXX") || {
      echo "   ❌ Не удалось создать backup для $nix_name — оригинал не изменён" >&2
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    }
    CURRENT_VERSIONS_BACKUP="$backup"

    if ! copy_preserving_mode "$VERSIONS_FILE" "$backup"; then
      echo "   ❌ Не удалось скопировать $VERSIONS_FILE в backup — оригинал не изменён" >&2
      rm -f -- "$backup" || true
      CURRENT_VERSIONS_BACKUP=""
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi

    tmp_versions=$(mktemp "${VERSIONS_FILE}.tmp.XXXXXX") || {
      echo "   ❌ Не удалось создать временный файл — оригинал не изменён" >&2
      rm -f -- "$backup" || true
      CURRENT_VERSIONS_BACKUP=""
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    }
    CURRENT_VERSIONS_TMP="$tmp_versions"

    if ! copy_preserving_mode "$VERSIONS_FILE" "$tmp_versions"; then
      echo "   ❌ Не удалось подготовить временный файл — оригинал не изменён" >&2
      cleanup_versions_tmp
      rm -f -- "$backup" || true
      CURRENT_VERSIONS_BACKUP=""
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi

    set_field "$tmp_versions" "$nix_name" version "$version"
    set_field "$tmp_versions" "$nix_name" url     "$url"
    set_field "$tmp_versions" "$nix_name" hash    "$hash"

    if ! verify_versions_block "$tmp_versions" "$nix_name" "$version" "$url" "$hash"; then
      echo "   ❌ Проверка полей во временном файле не прошла — оригинал не изменён" >&2
      cleanup_versions_tmp
      rm -f -- "$backup" || true
      CURRENT_VERSIONS_BACKUP=""
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi

    if ! parse_nix_file "$tmp_versions"; then
      echo "   ❌ Проверка Nix-синтаксиса временного файла не прошла — оригинал не изменён" >&2
      cleanup_versions_tmp
      rm -f -- "$backup" || true
      CURRENT_VERSIONS_BACKUP=""
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi

    if ! atomic_replace_file "$tmp_versions" "$VERSIONS_FILE"; then
      echo "   ❌ Не удалось атомарно заменить $VERSIONS_FILE — оригинал мог остаться прежним" >&2
      cleanup_versions_tmp
      rm -f -- "$backup" || true
      CURRENT_VERSIONS_BACKUP=""
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi
    CURRENT_VERSIONS_TMP=""

    if ! verify_versions_block "$VERSIONS_FILE" "$nix_name" "$version" "$url" "$hash"; then
      echo "   ❌ Post-check после замены не прошёл — пробую восстановление" >&2
      if restore_versions_from_backup "$backup" "$VERSIONS_FILE"; then
        if verify_versions_block "$VERSIONS_FILE" "$nix_name" "$cur_v" "$cur_u" "$cur_h"; then
          echo "   ↩️  Оригинал восстановлен из backup" >&2
          rm -f -- "$backup" || true
          CURRENT_VERSIONS_BACKUP=""
          failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
        fi
      fi
      echo "   ❌ Восстановление не удалось. Backup сохранён: $backup" >&2
      CURRENT_VERSIONS_BACKUP=""
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi

    if ! rm -f -- "$backup"; then
      echo "   ⚠️  Обновление записано успешно, но не удалось удалить временный backup: $backup" >&2
      echo "      Удалите его вручную после проверки." >&2
      CURRENT_VERSIONS_BACKUP=""
    else
      CURRENT_VERSIONS_BACKUP=""
    fi
    echo "   📝 записано и проверено"; updated=$((updated + 1))
  done

  echo "🎉 AUR/HTML/API: обновлено $updated, провалено $failed"

  # Регистрируем провалы в глобальном FAIL одной записью со списком имён.
  # Так итоговая сводка покажет "aur:pkg1 pkg2 …" вместо безликого "aur-batch".
  if (( failed > 0 )); then
    FAIL+=("aur:${FAILED_AUR[*]}")
  fi

  # success, если хоть что-то обновилось ИЛИ нечего было обновлять (все up-to-date)
  (( updated > 0 || failed == 0 ))
}

# ================================================================
#  [2/2] nix-update
# ================================================================
run_pkg() {
  local pkg="$1"; shift
  echo "🔄 $pkg"
  if nix-update "$pkg" --flake "$@"; then
    OK+=("$pkg")
  else
    echo "  ⚠️  $pkg: пропущен"
    FAIL+=("$pkg")
  fi
}

echo ""
echo "🔄 [1/2] AUR / HTML / API (versions.nix)..."
# Функция сама добавляет FAIL при провалах; здесь — только OK на успех,
# чтобы не было двойного учёта при частичном провале (часть обновилась,
# часть упала: OK=("aur-batch"), FAIL=("aur:…")).
if update_via_versions_nix; then
  OK+=("aur-batch")
fi

echo ""
echo "🔄 [2/2] nix-update (pkg_*.nix)..."

# ── Пакеты с общими хелперами в pkgs/lib/ ──────────────────────────
# Их "тонкие" файлы pkg_<name>.nix содержат только конфиг хелпера;
# сам stdenv.mkDerivation лежит в lib/mk-*.nix. Без --override-filename
# nix-update проваливается в lib/mk-*.nix, не находит там литерал
# version = "..." (это параметр функции) и молча выходит с
# "No changes detected". Флаг указывает, где именно искать version/hash.
run_pkg je8086           --override-filename pkgs/pkg_je8086.nix
run_pkg ostirus          --override-filename pkgs/pkg_ostirus.nix
run_pkg drumlabooh       --override-filename pkgs/pkg_drumlabooh.nix
run_pkg drumlabooh-multi --override-filename pkgs/pkg_drumlabooh-multi.nix

# ── Плоские пакеты (обычные nix-update) ────────────────────────────
run_pkg pitchnet
run_pkg tape-echo-2 --version-regex 'tape-echo-2-v(.*)'
run_pkg music-pattern-generator --version-regex 'v(.*)'
run_pkg linux-mcp

# shortcircuit-xt — кастомная логика через GitHub API
echo "🔄 shortcircuit-xt"
if [[ -z "${GITHUB_TOKEN:-}" ]]; then
  echo "  ⏭️  shortcircuit-xt: нет GITHUB_TOKEN"
  SKIP+=("shortcircuit-xt")
else
  SC_API_JSON=""
  if ! SC_API_JSON=$(curl_net -fsS -H "Authorization: Bearer $GITHUB_TOKEN" \
    https://api.github.com/repos/surge-synthesizer/shortcircuit-xt/releases/tags/Nightly); then
    SC_API_JSON=""
  fi
  SC_URL=""
  if [[ -n "$SC_API_JSON" ]]; then
    SC_URL=$(printf '%s' "$SC_API_JSON" \
      | grep -oE 'https://[^"]+shortcircuit-xt-linux-[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-f0-9]{7}\.zip' \
      | head -1 || true)
  fi
  if [[ -z "$SC_URL" ]]; then
    echo "  ⚠️  shortcircuit-xt: URL не найден в Nightly (HTTP-ошибка/rate-limit? API сменил формат?)"
    FAIL+=("shortcircuit-xt")
  else
    SC_VER=$(echo "$SC_URL" | sed -E 's/.*shortcircuit-xt-linux-(.*)\.zip/\1/')
    if ! validate_url "$SC_URL" || ! validate_version "$SC_VER"; then
      echo "  ⚠️  shortcircuit-xt: получены некорректные URL/version"
      FAIL+=("shortcircuit-xt")
    elif nix-update shortcircuit-xt --flake --url "$SC_URL" --version "$SC_VER"; then
      OK+=("shortcircuit-xt")
    else
      FAIL+=("shortcircuit-xt")
    fi
  fi
fi

# tdr-nova — кастомный парсинг сайта
echo "🔄 tdr-nova"
TDR_HTML=""
if ! TDR_HTML=$(curl_net -fsSL https://www.tokyodawn.net/tdr-nova/); then
  TDR_HTML=""
fi
TDR_VER=""
if [[ -n "$TDR_HTML" ]]; then
  TDR_VER=$(printf '%s' "$TDR_HTML" \
    | grep -oE 'Nova/[0-9]+\.[0-9]+\.[0-9]+/' | head -1 | cut -d'/' -f2 || true)
fi
if [[ -z "$TDR_VER" ]]; then
  echo "  ⚠️  tdr-nova: версия не найдена на странице (или HTTP-ошибка/таймаут)"
  FAIL+=("tdr-nova")
else
  TDR_URL="https://www.tokyodawn.net/labs/Nova/$TDR_VER/TDR%20Nova.tar.gz"
  if ! validate_version "$TDR_VER" || ! validate_url "$TDR_URL"; then
    echo "  ⚠️  tdr-nova: получены некорректные URL/version"
    FAIL+=("tdr-nova")
  elif nix-update tdr-nova --flake --url "$TDR_URL" --version "$TDR_VER"; then
    OK+=("tdr-nova")
  else
    FAIL+=("tdr-nova")
  fi
fi

# ================================================================
#  ИТОГ
# ================================================================
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "✅ Успешно:    ${#OK[@]}   ${OK[*]:-—}"
echo "⚠️  С ошибкой: ${#FAIL[@]}   ${FAIL[*]:—}"
echo "⏭️  Пропущено: ${#SKIP[@]}   ${SKIP[*]:—}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "📝 Что изменилось:"
git diff --stat pkgs/ || true
echo ""
echo "Следующие шаги:"
echo "  • Посмотреть детали:   git diff pkgs/"
echo "  • Собрать и применить: local-up"
echo "  • Закоммитить:         sync"

[[ ${#FAIL[@]} -eq 0 ]] || exit 1
