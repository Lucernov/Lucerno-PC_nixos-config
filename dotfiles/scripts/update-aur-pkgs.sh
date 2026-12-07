#!/usr/bin/env bash
# update-aur-pkgs.sh — version/url/hash из AUR, API вендора или HTML-страницы в pkgs/versions.nix
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || echo "${HOME:-$PWD}/nixos-config")"
VERSIONS_FILE="$REPO_ROOT/pkgs/versions.nix"
[[ -f "$VERSIONS_FILE" ]] || { echo "❌ Не найден $VERSIONS_FILE"; exit 1; }
FORCE=0; [[ "${1:-}" == "--force" ]] && FORCE=1
for cmd in curl jq nix; do command -v "$cmd" &>/dev/null || { echo "❌ Нет '$cmd'"; exit 1; }; done

# ===== РЕЕСТР (режим определяется по 2-му полю автоматически) =====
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
  flat=$(printf '%s' "$1" | tr '\n\t' '  ')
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

echo "🚀 Обновление пакетов (AUR / API / HTML)..."
UPDATED=0
for entry in "${PACKAGES[@]}"; do
  IFS='|' read -r nix_name src f3 f4 <<< "$entry"
  case "$src" in
    html:*) mode=html; page="${src#html:}" ;;
    http*)  mode=api ;;
    *)      mode=aur ;;
  esac
  echo "🔍 $nix_name [$mode]"
  grep -q "^  $nix_name *= *{" "$VERSIONS_FILE" || { echo "   ⚠️  нет блока в versions.nix"; continue; }

  cur_v=$(get_field "$VERSIONS_FILE" "$nix_name" version)
  cur_u=$(get_field "$VERSIONS_FILE" "$nix_name" url)
  cur_h=$(get_field "$VERSIONS_FILE" "$nix_name" hash)

  # ---------- 1. version + url ----------
  version=""; url=""; fresh=0
  if [[ $mode == api ]]; then
    json=$(curl -sf "$src") || json=""
    [[ -n "$json" ]] || { echo "   ⚠️  API недоступен"; continue; }
    version=$(printf '%s' "$json" | jq -r "$f3 // empty")
    url=$(printf '%s' "$json" | jq -r "$f4 // empty")
    [[ -n "$version" ]] && fresh=1
    echo "   🌐 API: ${version:-?}"
  elif [[ $mode == html ]]; then
    html=$(curl -sfL "$page") || html=""
    [[ -n "$html" ]] || { echo "   ⚠️  страница недоступна"; continue; }
    [[ -n "$f3" ]] && version=$(html_match "$html" "$f3")
    if [[ -n "$version" ]]; then fresh=1; else version="$cur_v"; fi
    if [[ "$f4" == re:* ]]; then url=$(html_match "$html" "${f4#re:}"); else url="$f4"; fi
    echo "   🌐 страница: ${version:-?}"
  else
    info=$(curl -sf "https://aur.archlinux.org/rpc/?v=5&type=info&arg[]=$src") || info=""
    [[ -n "$info" ]] || { echo "   ⚠️  AUR недоступен"; continue; }
    raw=$(printf '%s' "$info" | jq -r '.results[0].Version // empty')
    base=$(printf '%s' "$info" | jq -r '.results[0].PackageBase // empty')
    [[ -n "$raw" ]] || { echo "   ⚠️  пакет не найден в AUR"; continue; }
    [[ -n "$base" ]] || base="$src"
    v="${raw#*:}"; version="${v%-*}"          # epoch и pkgrel долой
    url="${f3//%s/$version}"
  fi
  [[ -n "$version" && -n "$url" ]] || { echo "   ⚠️  не получены version/url"; continue; }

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
    [[ -n "$hash" ]] || { echo "   ❌ хеш не получен"; continue; }
    echo "   🔑 $hash"
  fi

  # ---------- 3. сравнение и запись ----------
  if [[ "$cur_v" == "$version" && "$cur_u" == "$url" && -n "$cur_h" && "${cur_h%%-*}" != "${hash%%-*}" ]]; then
    echo "   ✅ актуально ($version), хеш оставлен ${cur_h%%-*}"; continue
  fi
  if [[ "$cur_v" == "$version" && "$cur_u" == "$url" && "$cur_h" == "$hash" ]]; then
    echo "   ✅ актуально ($version)"; continue
  fi
  [[ "$cur_v" != "$version" ]] && echo "   📦 версия: $cur_v → $version"
  [[ "$cur_u" != "$url" ]] && echo "   🔗 URL изменён"
  [[ "$cur_h" != "$hash" ]] && echo "   🔑 хеш: ${cur_h:0:24}… → ${hash:0:24}…"

  backup=$(mktemp); cp "$VERSIONS_FILE" "$backup"
  set_field "$VERSIONS_FILE" "$nix_name" version "$version"
  set_field "$VERSIONS_FILE" "$nix_name" url     "$url"
  set_field "$VERSIONS_FILE" "$nix_name" hash    "$hash"
  if [[ "$(get_field "$VERSIONS_FILE" "$nix_name" version)" != "$version" \
     || "$(get_field "$VERSIONS_FILE" "$nix_name" url)"     != "$url" \
     || "$(get_field "$VERSIONS_FILE" "$nix_name" hash)"    != "$hash" ]]; then
    cp "$backup" "$VERSIONS_FILE"; rm -f "$backup"; echo "   ❌ запись не подтвердилась — откат"; continue
  fi
  rm -f "$backup"; echo "   📝 записано и проверено"; UPDATED=$((UPDATED + 1))
done

echo "🎉 Обновлено: $UPDATED"
if [[ $UPDATED -gt 0 ]]; then
  echo "👉 git diff pkgs/versions.nix → nix build .#<пакет> (онлайн) → local-up → sync"
fi
