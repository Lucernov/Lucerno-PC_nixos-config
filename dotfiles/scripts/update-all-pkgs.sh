#!/usr/bin/env bash
# update-all-pkgs.sh — единый скрипт обновления пакетов.
#
# Часть 1: AUR / HTML / API → правит pkgs/versions.nix (9 пакетов).
# Часть 2: nix-update     → правит pkgs/pkg_*.nix     (9 пакетов).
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

for cmd in curl jq nix git; do
  command -v "$cmd" &>/dev/null || { echo "❌ Нет '$cmd'"; exit 1; }
done

declare -a OK=() FAIL=() SKIP=()

# ---------- GITHUB_TOKEN ----------
TOKEN=$(grep -oE '(ghp_[A-Za-z0-9]+|github_pat_[A-Za-z0-9_]+)' /run/agenix/github-token 2>/dev/null | head -1 || true)
if [[ -n "$TOKEN" ]]; then
  export GITHUB_TOKEN="$TOKEN"
  echo "🔑 GITHUB_TOKEN найден"
else
  echo "⚠️  GITHUB_TOKEN не найден — shortcircuit-xt пропустится"
fi

# ================================================================
#  ХЕЛПЕРЫ (из update-aur-pkgs.sh)
# ================================================================

# Разделитель sed: его нет ни в base64 (A-Za-z0-9+/=), ни в URL
SEP=$'\001'
esc() { printf '%s' "$1" | sed 's/[\\&]/\\&/g'; }
get_field() { sed -n "/^  $2 *= *{/,/^  };/{ s/.*$3 *= *\"\([^\"]*\)\".*/\1/p }" "$1" | head -1; }
set_field() { local s; s=$(esc "$4")
  sed -i "/^  $2 *= *{/,/^  };/ s${SEP}$3 *= *\"[^\"]*\";${SEP}$3 = \"${s}\";${SEP}" "$1"; }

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

remote_size() { curl -sfI "$1" | tr -d '\r' | awk 'tolower($1)=="content-length:"{print $2}' || true; }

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
      json=$(curl -sf "$src") || json=""
      [[ -n "$json" ]] || { echo "   ⚠️  API недоступен"
                            failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }
      version=$(printf '%s' "$json" | jq -r "$f3 // empty")
      url=$(printf '%s' "$json" | jq -r "$f4 // empty")
      [[ -n "$version" ]] && fresh=1
      echo "   🌐 API: ${version:-?}"
    elif [[ $mode == html ]]; then
      html=$(curl -sfL "$page") || html=""
      [[ -n "$html" ]] || { echo "   ⚠️  страница недоступна"
                            failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue; }
      [[ -n "$f3" ]] && version=$(html_match "$html" "$f3")
      if [[ -n "$version" ]]; then fresh=1; else version="$cur_v"; fi
      if [[ "$f4" == re:* ]]; then url=$(html_match "$html" "${f4#re:}"); else url="$f4"; fi
      echo "   🌐 страница: ${version:-?}"
    else
      info=$(curl -sf "https://aur.archlinux.org/rpc/?v=5&type=info&arg[]=$src") || info=""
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
      if pb=$(curl -sf "https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h=$base"); then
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

    backup=$(mktemp); cp "$VERSIONS_FILE" "$backup"
    set_field "$VERSIONS_FILE" "$nix_name" version "$version"
    set_field "$VERSIONS_FILE" "$nix_name" url     "$url"
    set_field "$VERSIONS_FILE" "$nix_name" hash    "$hash"
    if [[ "$(get_field "$VERSIONS_FILE" "$nix_name" version)" != "$version" \
       || "$(get_field "$VERSIONS_FILE" "$nix_name" url)"     != "$url" \
       || "$(get_field "$VERSIONS_FILE" "$nix_name" hash)"    != "$hash" ]]; then
      cp "$backup" "$VERSIONS_FILE"; rm -f "$backup"
      echo "   ❌ запись не подтвердилась — откат"
      failed=$((failed + 1)); FAILED_AUR+=("$nix_name"); continue
    fi
    rm -f "$backup"; echo "   📝 записано и проверено"; updated=$((updated + 1))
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

# shortcircuit-xt — кастомная логика через GitHub API
echo "🔄 shortcircuit-xt"
if [[ -z "${GITHUB_TOKEN:-}" ]]; then
  echo "  ⏭️  shortcircuit-xt: нет GITHUB_TOKEN"
  SKIP+=("shortcircuit-xt")
else
  SC_URL=$(curl -s -H "Authorization: Bearer $GITHUB_TOKEN" \
    https://api.github.com/repos/surge-synthesizer/shortcircuit-xt/releases/tags/Nightly \
    | grep -oE 'https://[^"]+shortcircuit-xt-linux-[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-f0-9]{7}\.zip' \
    | head -1 || true)
  if [[ -z "$SC_URL" ]]; then
    echo "  ⚠️  shortcircuit-xt: URL не найден в Nightly (rate-limit? API сменил формат?)"
    FAIL+=("shortcircuit-xt")
  else
    SC_VER=$(echo "$SC_URL" | sed -E 's/.*shortcircuit-xt-linux-(.*)\.zip/\1/')
    if nix-update shortcircuit-xt --flake --url "$SC_URL" --version "$SC_VER"; then
      OK+=("shortcircuit-xt")
    else
      FAIL+=("shortcircuit-xt")
    fi
  fi
fi

# tdr-nova — кастомный парсинг сайта
echo "🔄 tdr-nova"
TDR_VER=$(curl -s https://www.tokyodawn.net/tdr-nova/ \
  | grep -oE 'Nova/[0-9]+\.[0-9]+\.[0-9]+/' | head -1 | cut -d'/' -f2 || true)
if [[ -z "$TDR_VER" ]]; then
  echo "  ⚠️  tdr-nova: версия не найдена на странице"
  FAIL+=("tdr-nova")
else
  TDR_URL="https://www.tokyodawn.net/labs/Nova/$TDR_VER/TDR%20Nova.tar.gz"
  if nix-update tdr-nova --flake --url "$TDR_URL" --version "$TDR_VER"; then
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
