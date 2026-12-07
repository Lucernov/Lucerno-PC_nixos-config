#!/usr/bin/env bash
# update-aur-pkgs.sh — обновление version/url/hash пакетов из AUR в pkgs/versions.nix
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || echo "${HOME:-$PWD}/nixos-config")"
VERSIONS_FILE="$REPO_ROOT/pkgs/versions.nix"
[[ -f "$VERSIONS_FILE" ]] || { echo "❌ Не найден $VERSIONS_FILE"; exit 1; }

for cmd in curl jq; do
  command -v "$cmd" &>/dev/null || { echo "❌ Нет утилиты '$cmd'"; exit 1; }
done

# ===== РЕЕСТР ПАКЕТОВ =====
# nix-имя | aur-имя | шаблон URL (%s = версия) | индекс в sha256sums
PACKAGES=(
  "numa-player|numaplayer|https://www.studiologic-music.com/api/get-files/NumaPlayer_%s.deb|0"
  # "tal-vocoder-2|tal-vocoder-2|https://tal-software.com/downloads/plugins/TAL-Vocoder-2_%s_linux.zip|0"
)

# sed-разделитель, которого не бывает ни в base64, ни в URL
SEP=$'\001'
esc() { printf '%s' "$1" | sed 's/[\\&]/\\&/g'; }

get_field() {  # file block key
  sed -n "/^  $2 = {/,/^  };/{ s/.*$3 *= *\"\([^\"]*\)\".*/\1/p }" "$1" | head -1
}
set_field() {  # file block key value
  local safe; safe=$(esc "$4")
  sed -i "/^  $2 = {/,/^  };/ s${SEP}$3 *= *\"[^\"]*\";${SEP}$3 = \"${safe}\";${SEP}" "$1"
}

extract_hash() {  # pkgbuild idx
  local flat sums
  flat=$(printf '%s' "$1" | tr '\n' ' ')
  sums=$(printf '%s' "$flat" | grep -oP 'sha256sums_x86_64\s*=\s*\(\K[^)]*' | head -1 || true)
  [[ -z "$sums" ]] && sums=$(printf '%s' "$flat" | grep -oP 'sha256sums\s*=\s*\(\K[^)]*' | head -1 || true)
  [[ -z "$sums" ]] && return 1
  local -a arr; read -r -a arr <<< "$(printf '%s' "$sums" | tr -d "'\"")"
  local h="${arr[$2]:-}"
  [[ "$h" =~ ^[a-fA-F0-9]{64}$ ]] || return 1   # отсекает SKIP и мусор
  printf '%s' "$h"
}

hex_to_sri() {
  if command -v nix &>/dev/null; then
    nix hash convert --hash-algo sha256 --from base16 --to sri "$1" 2>/dev/null && return 0
  fi
  printf 'sha256-%s' "$(printf '%s' "$1" | xxd -r -p | base64 | tr -d '\n')"
}

echo "🚀 Обновление пакетов из AUR..."
UPDATED=0

for entry in "${PACKAGES[@]}"; do
  IFS='|' read -r nix_name aur_name url_tpl hash_idx <<< "$entry"
  echo "🔍 $aur_name (Nix: $nix_name)"

  grep -q "^  $nix_name = {" "$VERSIONS_FILE" || { echo "   ⚠️  нет блока в versions.nix"; continue; }

  ver_raw=$(curl -sf "https://aur.archlinux.org/rpc/?v=5&type=info&arg[]=$aur_name" \
            | jq -r '.results[0].Version // empty') || ver_raw=""
  [[ -n "$ver_raw" ]] || { echo "   ⚠️  AUR недоступен/пакет не найден"; continue; }
  version="${ver_raw%%-[0-9]*}"          # отрезаем pkgrel: 2.2.5-1 → 2.2.5
  url="${url_tpl//%s/$version}"

  # хеш берём из PKGBUILD — БЕЗ скачивания самого файла (~2 КБ вместо 384 МБ)
  hash=""
  if pkgbuild=$(curl -sf "https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h=$aur_name"); then
    if hex=$(extract_hash "$pkgbuild" "$hash_idx"); then hash=$(hex_to_sri "$hex"); fi
  fi
  if [[ -z "$hash" ]]; then
    echo "   ⚠️  хеша нет в PKGBUILD → nix-prefetch-url (скачивание!)"
    hash=$(nix-prefetch-url "$url" 2>&1 | grep -oE 'sha256-[A-Za-z0-9+/=]+' | head -1) || hash=""
    [[ -n "$hash" ]] || { echo "   ❌ хеш не получен, пропускаем"; continue; }
  fi

  cur_v=$(get_field "$VERSIONS_FILE" "$nix_name" version)
  cur_u=$(get_field "$VERSIONS_FILE" "$nix_name" url)
  cur_h=$(get_field "$VERSIONS_FILE" "$nix_name" hash)
  if [[ "$cur_v" == "$version" && "$cur_u" == "$url" && "$cur_h" == "$hash" ]]; then
    echo "   ✅ актуально ($version)"; continue
  fi
  [[ "$cur_v" != "$version" ]] && echo "   📦 $cur_v → $version"
  [[ "$cur_h" != "$hash" ]] && echo "   🔑 hash: ${cur_h:0:20}… → ${hash:0:20}…"

  backup=$(mktemp); cp "$VERSIONS_FILE" "$backup"
  set_field "$VERSIONS_FILE" "$nix_name" version "$version"
  set_field "$VERSIONS_FILE" "$nix_name" url     "$url"
  set_field "$VERSIONS_FILE" "$nix_name" hash    "$hash"

  # Верификация: если хоть одно поле не записалось — откат
  if [[ "$(get_field "$VERSIONS_FILE" "$nix_name" version)" != "$version" \
     || "$(get_field "$VERSIONS_FILE" "$nix_name" url)"     != "$url" \
     || "$(get_field "$VERSIONS_FILE" "$nix_name" hash)"    != "$hash" ]]; then
    cp "$backup" "$VERSIONS_FILE"; rm -f "$backup"
    echo "   ❌ запись не подтвердилась — файл откачен"; continue
  fi
  rm -f "$backup"
  echo "   📝 записано и проверено"
  UPDATED=$((UPDATED + 1))
done

echo "🎉 Обновлено: $UPDATED"
[[ $UPDATED -gt 0 ]] && echo "👉 git diff pkgs/versions.nix → nix build .#<пакет> → local-up → sync"
