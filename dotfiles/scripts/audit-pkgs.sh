#!/usr/bin/env bash
# audit-pkgs.sh — аудит кастомных дериваций: структура архива vs installPhase + зависимости ELF.
# Запуск: audit-pkgs.sh [--fetch] [--dlopen] [--built] [имя-пакета ...]
# Ничего не скачивает без --fetch: проверяются только те src, что уже есть в /nix/store.
set -euo pipefail

FLAKE="${FLAKE:-$(git rev-parse --show-toplevel 2>/dev/null || echo "$HOME/nixos-config")}"
SYSTEM="${SYSTEM:-x86_64-linux}"
FETCH=0; DLOPEN=0; BUILT=0; FILTER=()
for a in "$@"; do case "$a" in
  --fetch)  FETCH=1 ;;
  --dlopen) DLOPEN=1 ;;
  --built)  BUILT=1 ;;
  -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
  -*) echo "неизвестный флаг: $a" >&2; exit 1 ;;
  *) FILTER+=("$a") ;;
esac; done

# Недостающие утилиты берём из nixpkgs на время работы — ставить в систему не нужно
NEED=()
for t in jq unzip tar xz zstd file patchelf; do command -v "$t" >/dev/null || NEED+=("nixpkgs#$t"); done
command -v dpkg-deb >/dev/null || NEED+=("nixpkgs#dpkg")

# [FIX] readelf — fallback в needed() (см. функцию ниже). Раньше binutils
# подтягивался только при --dlopen (для strings), и если patchelf по какой-то
# причине не читал ELF, то readelf в PATH отсутствовал → needed() возвращал
# пусто → пакет проходил проверку NEEDED как «чистый» (ложноположительный).
# Теперь readelf нужен всегда. binutils также даёт strings для --dlopen.
NEED_BINUTILS=0
command -v readelf >/dev/null || NEED_BINUTILS=1
(( DLOPEN )) && { command -v strings >/dev/null || NEED_BINUTILS=1; }
(( NEED_BINUTILS )) && NEED+=("nixpkgs#binutils")

(( ${#NEED[@]} == 0 )) || exec nix shell "${NEED[@]}" --command bash "$0" "$@"

# ELF чужих архитектур autoPatchelfHook пропускает — и мы тоже
case "$SYSTEM" in
  x86_64-*)  ARCH_TAG="x86-64" ;;
  aarch64-*) ARCH_TAG="ARM aarch64" ;;
  i686-*)    ARCH_TAG="Intel 80386" ;;
  *)         ARCH_TAG="ELF" ;;
esac

cd "$FLAKE"
mapfile -t ALL < <(nix eval ".#packages.$SYSTEM" --apply builtins.attrNames --json | jq -r '.[]')
PKGS=()
for p in "${ALL[@]}"; do
  if (( ${#FILTER[@]} == 0 )); then PKGS+=("$p"); else
    for f in "${FILTER[@]}"; do [[ "$p" == "$f" ]] && PKGS+=("$p"); done
  fi
done

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/prov"
ERR=0; WARN=0; OK=0; SKIP=0

# Токенизация строки bash с уважением к кавычкам (xargs умеет shell-quoting)
toks() { printf '%s\n' "$1" | xargs -n1 2>/dev/null || true; }
# Склейка переносов строк: 'cp a \' + '   b' → 'cp a b' (иначе xargs даёт пустые токены)
uncont() { sed ':a; /\\$/N; s/\\\n/ /; ta'; }

unpack() {  # файл каталог
  local f="$1" d="$2" kind
  if [[ -d "$f" ]]; then cp -a "$f/." "$d/"; return 0; fi   # fetchgit/fetchzip → каталог
  kind=$(file -b "$f")
  case "$kind" in
    *Zip*)              unzip -qq "$f" -d "$d" ;;
    *Debian*)           dpkg-deb -x "$f" "$d" ;;
    *Zstandard*)        tar --zstd -xf "$f" -C "$d" ;;
    *"XZ compressed"*)  tar -xf "$f" -C "$d" 2>/dev/null || xz -dc "$f" > "$d/$(basename "${f%.*}")" ;;
    *gzip*)             tar -xzf "$f" -C "$d" ;;
    *"tar archive"*)    tar -xf "$f" -C "$d" ;;
    *"shell script"*)   ( cd "$d" && sh "$f" --noexec --target . >/dev/null 2>&1 ) || cp "$f" "$d/" ;;
    *)                  cp "$f" "$d/" ;;
  esac
}

# Библиотеки, доступные сборке: всё замыкание входа, а не только $p/lib.
# buildInputs в деривации — это DEV-выводы: там libfoo.so, а libfoo.so.N — в out/lib.
#
# ВАЖНО: кэшируется РЕЗУЛЬТАТ сканирования (список имён в файле), а не факт
# «уже обработано». PROV у каждого пакета свой, и его надо наполнять заново
# каждый раз — иначе первый пакет «съедает» покрытие всех последующих.
provide() {  # store-путь → наполняет PROV всем замыканием
  local root="$1"
  local c="$WORK/prov/${root##*/}"   # отдельно: в одном local $root ещё не задан
  local p d n
  if [[ ! -f "$c" ]]; then
    : > "$c"
    while IFS= read -r p; do
      [[ -n "$p" ]] || continue
      for d in "$p/lib" "$p/lib64"; do
        [[ -d "$d" ]] || continue
        find "$d" -maxdepth 1 -name '*.so*' -printf '%f\n' >> "$c" 2>/dev/null || true
      done
    done < <(nix-store -qR "$root" 2>/dev/null || printf '%s\n' "$root")
    sort -u -o "$c" "$c"
  fi
  while IFS= read -r n; do [[ -z "$n" ]] || PROV["$n"]=1; done < "$c"
  return 0
}

elfs() {  # каталог → ELF целевой архитектуры
  find "$1" -type f -size +8k -print0 2>/dev/null | xargs -0 -r file -N -F'|' -- 2>/dev/null \
    | grep -E '\|[[:space:]]*ELF' | grep -F "$ARCH_TAG" | cut -d'|' -f1
}

needed() { patchelf --print-needed "$1" 2>/dev/null \
           || readelf -d "$1" 2>/dev/null | grep -oP 'NEEDED.*\[\K[^]]+' || true; }

echo "🔎 Аудит дериваций: ${#PKGS[@]} шт.  (флаги: fetch=$FETCH dlopen=$DLOPEN built=$BUILT)"
for p in "${PKGS[@]}"; do
  attr=".#packages.$SYSTEM.$p"
  json=$(nix derivation show "$attr" 2>/dev/null) || json=""
  [[ -n "$json" ]] || { echo "⏭  $p — нет деривации (не mkDerivation?)"; SKIP=$((SKIP+1)); continue; }
  # envget замыкается на $json из текущей итерации, поэтому определён внутри
  # цикла. Выносить наружу без передачи $json параметром нельзя.
  envget() { printf '%s' "$json" | jq -r --arg k "$1" '.derivations|to_entries[0].value.env[$1] // empty'; }

  ip=$(envget installPhase); up=$(envget unpackPhase)
  src=$(envget src); [[ -n "$src" ]] || src=$(envget srcs)
  ign=" $(envget autoPatchelfIgnoreMissingDeps) "
  problems=(); notes=(); declare -A PROV=()

  # ---------- 1. СТРУКТУРА ----------
  read -r -a SRCS <<< "$src"
  have=0
  for s in "${SRCS[@]}"; do [[ -e "$s" ]] && have=1; done
  if (( ! have )) && (( FETCH )); then
    nix build --no-link --option substitute false --option connect-timeout 10 \
      "$attr.src" >/dev/null 2>&1 \
      || nix build --no-link --option substitute false --option connect-timeout 10 \
           "$attr.srcs" >/dev/null 2>&1 || true
    have=0; for s in "${SRCS[@]}"; do [[ -e "$s" ]] && have=1; done
  fi
  if (( ! have )); then
    notes+=("src не в store → nix build $attr.src (или --fetch)")
  else
    tmp="$WORK/$p"; mkdir -p "$tmp"
    for s in "${SRCS[@]}"; do [[ -e "$s" ]] && unpack "$s" "$tmp"; done

    # Каталоги, которые installPhase создаёт сам (extracted/ и т.п.) — их не проверяем
    declare -A CREATED=()
    while IFS= read -r l; do
      mapfile -t t < <(toks "$l")
      for ((i=0;i<${#t[@]};i++)); do
        case "${t[i]}" in
          mkdir) [[ "${t[i+1]:-}" == -p && -n "${t[i+2]:-}" && "${t[i+2]:-}" != \$* ]] && CREATED["${t[i+2]%%/*}"]=1 ;;
          -C|-d|--target) [[ -n "${t[i+1]:-}" && "${t[i+1]:-}" != \$* ]] && CREATED["${t[i+1]%%/*}"]=1 ;;
          dpkg-deb) [[ -n "${t[-1]:-}" && "${t[-1]:-}" != \$* ]] && CREATED["${t[-1]%%/*}"]=1 ;;
        esac
      done
    done < <(printf '%s\n' "$ip" "$up" | uncont)
    [[ "$ip" == *'cd "'* || "$ip" == *'cd $'* ]] && notes+=("installPhase делает cd в переменную → проверка неполная")

    checked=0
    while IFS= read -r l; do
      mapfile -t t < <(toks "$l")
      (( ${#t[@]} >= 3 )) || continue
      ops=(); for x in "${t[@]:1}"; do
        case "$x" in '||'|'&&'|';'|'|'|'#'*) break ;; -*) continue ;; esac
        [[ -n "$x" ]] && ops+=("$x")          # пустые токены от xargs отброшены
      done
      (( ${#ops[@]} >= 2 )) || continue
      ops=("${ops[@]:0:${#ops[@]}-1}")        # последний операнд — назначение ($out/...)
      optional=0; [[ "$l" == *'|| true'* ]] && optional=1
      for s in "${ops[@]}"; do
        [[ -z "$s" || "$s" == \$* || "$s" == /nix/store/* ]] && continue
        k="${s%%/*}"
        [[ -n "$k" && -n "${CREATED[$k]:-}" ]] && continue
        checked=$((checked+1))
        if [[ "$s" == *'*'* ]]; then
          n=$( cd "$tmp" && shopt -s nullglob && a=( $s ) && echo "${#a[@]}" )
          (( n > 0 )) || problems+=("НЕТ по маске: $s")
        elif [[ ! -e "$tmp/$s" ]]; then
          if (( optional )); then notes+=("нет (|| true): $s"); else problems+=("НЕТ: $s"); fi
        fi
      done
    done < <(printf '%s\n' "$ip" | uncont | grep -E '^[[:space:]]*(cp|install|mv)[[:space:]]' || true)
    (( checked == 0 )) && notes+=("статических путей в installPhase нет")

    # ---------- 2. ЗАВИСИМОСТИ ----------
    for sp in $(envget buildInputs) $(envget propagatedBuildInputs) $(envget runtimeDependencies) $(envget appendRunpaths); do
      [[ "$sp" == /* ]] || continue
      provide "$sp"
    done
    mapfile -t ELFS < <(elfs "$tmp")
    for e in "${ELFS[@]}"; do
      while IFS= read -r n; do
        [[ -n "$n" ]] || continue
        case "$n" in libc.so.*|libm.so.*|libpthread.so.*|libdl.so.*|librt.so.*|libresolv.so.*|libutil.so.*|ld-linux-*) continue ;; esac
        [[ "$ign" == *" $n "* ]] && continue
        [[ -n "${PROV[$n]:-}" ]] && continue
        problems+=("NEEDED не покрыт: $n  ($(basename "$e"))")
      done < <(needed "$e")
      if (( DLOPEN )); then
        while IFS= read -r n; do
          [[ -n "${PROV[$n]:-}" || "$ign" == *" $n "* ]] && continue
          needed "$e" | grep -qx "$n" && continue
          notes+=("dlopen-кандидат не в rpath: $n  ($(basename "$e"))")
        done < <(strings -a "$e" | grep -oE '\blib[A-Za-z0-9_.+-]+\.so(\.[0-9]+)*\b' | sort -u)
      fi
    done
  fi

  # ---------- 3. УЖЕ СОБРАННОЕ ----------
  if (( BUILT )); then
    out=$(nix path-info "$attr" 2>/dev/null || true)
    if [[ -n "$out" && -d "$out" ]]; then
      while IFS= read -r e; do
        miss=$(ldd "$e" 2>/dev/null | grep 'not found' || true)
        [[ -n "$miss" ]] && problems+=("ldd: $(basename "$e"): $(echo "$miss" | tr -s ' \t' ' ' | tr '\n' ';')")
      done < <(elfs "$out")
    else notes+=("не собран → --built после nix build"); fi
  fi

  if (( ${#problems[@]} )); then
    echo "❌ $p"; printf '     %s\n' "${problems[@]}"; ERR=$((ERR+1))
  elif (( ${#notes[@]} )); then
    echo "⚠️  $p"; printf '     %s\n' "${notes[@]}"; WARN=$((WARN+1))
  else echo "✅ $p"; OK=$((OK+1)); fi
  unset CREATED PROV
done
echo "──────────────────────────────────────────"
echo "✅ $OK   ⚠️  $WARN   ❌ $ERR   ⏭  $SKIP"
(( ERR == 0 ))
