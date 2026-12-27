#!/usr/bin/env bash
# audit-pkgs.sh — эвристический аудит публичных кастомных Nix-пакетов Flake.
#
# Безопасность:
#   * Не запускает src, builder, unpackPhase, installPhase и shell-скрипты пакета.
#   * Архивы только распаковываются системными утилитами.
#   * ELF анализируются статически через readelf; ldd не используется.
#   * Проверка installPhase — текстовая эвристика, не интерпретатор Bash.
#   * Это диагностика, а не sandbox и не доказательство безопасности.
#
# Использование:
#   audit-pkgs.sh [--fetch] [--dlopen] [--built] [имя ...]
#   Имена: ostirus, packages.ostirus, lucerno-packages.ostirus,
#          pkg_ostirus.nix или путь к pkg_ostirus.nix.
#
# --fetch  разрешает nix build для получения derivation.src (без substitute).
# --dlopen ищет строки, похожие на имена динамически загружаемых библиотек.
# --built  дополнительно проверяет уже собранный output, если он существует.

set -Eeuo pipefail
umask 077

FLAKE="${FLAKE:-$(git rev-parse --show-toplevel 2>/dev/null || printf '%s' "$HOME/nixos-config")}"
SYSTEM="${SYSTEM:-x86_64-linux}"
FETCH=0
DLOPEN=0
BUILT=0
FILTER=()

usage() {
  sed -n '2,25p' "$0"
}

for arg in "$@"; do
  case "$arg" in
    --fetch) FETCH=1 ;;
    --dlopen) DLOPEN=1 ;;
    --built) BUILT=1 ;;
    -h|--help) usage; exit 0 ;;
    -*)
      printf 'Неизвестный флаг: %s\n' "$arg" >&2
      exit 2
      ;;
    *) FILTER+=("$arg") ;;
  esac
done

# Правильные nixpkgs-атрибуты: readelf/strings поставляются binutils,
# dpkg-deb — dpkg, tar — gnutar. Не существует nixpkgs#readelf.
declare -A TOOL_ATTR=(
  [jq]="nixpkgs#jq"
  [file]="nixpkgs#file"
  [tar]="nixpkgs#gnutar"
  [unzip]="nixpkgs#unzip"
  [gzip]="nixpkgs#gzip"
  [bzip2]="nixpkgs#bzip2"
  [xz]="nixpkgs#xz"
  [zstd]="nixpkgs#zstd"
  [readelf]="nixpkgs#binutils"
  [strings]="nixpkgs#binutils"
  [dpkg-deb]="nixpkgs#dpkg"
)
REQUIRED=(jq file tar unzip gzip bzip2 xz readelf dpkg-deb)
(( DLOPEN )) && REQUIRED+=(strings)
NEED=()
declare -A ADDED_ATTR=()
for tool in "${REQUIRED[@]}"; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    attr="${TOOL_ATTR[$tool]}"
    if [[ -z "${ADDED_ATTR[$attr]+x}" ]]; then
      NEED+=("$attr")
      ADDED_ATTR["$attr"]=1
    fi
  fi
done
if (( ${#NEED[@]} )); then
  command -v nix >/dev/null 2>&1 || {
    echo "Ошибка: отсутствует nix, невозможно подключить зависимости." >&2
    exit 1
  }
  if [[ "${AUDIT_PKGS_NIX_SHELL_TRIED:-0}" == "1" ]]; then
    echo "Ошибка: после nix shell всё ещё отсутствуют необходимые команды:" >&2
    for tool in "${REQUIRED[@]}"; do
      if ! command -v "$tool" >/dev/null 2>&1; then
        printf '  - %s (%s)\n' "$tool" "${TOOL_ATTR[$tool]:-unknown}" >&2
      fi
    done
    exit 1
  fi
  export AUDIT_PKGS_NIX_SHELL_TRIED=1
  exec nix shell "${NEED[@]}" --command bash "$0" "$@"
fi
if [[ "${AUDIT_PKGS_NIX_SHELL_TRIED:-0}" == "1" ]]; then
  # Повторный запуск после nix shell: убедиться, что команды действительно доступны.
  MISSING_AFTER=()
  for tool in "${REQUIRED[@]}"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      MISSING_AFTER+=("$tool")
    fi
  done
  if (( ${#MISSING_AFTER[@]} )); then
    echo "Ошибка: после nix shell всё ещё отсутствуют необходимые команды:" >&2
    for tool in "${MISSING_AFTER[@]}"; do
      printf '  - %s (%s)\n' "$tool" "${TOOL_ATTR[$tool]:-unknown}" >&2
    done
    exit 1
  fi
fi

case "$SYSTEM" in
  x86_64-*)  ARCH_TAG="x86-64" ;;
  aarch64-*) ARCH_TAG="ARM aarch64" ;;
  i686-*)    ARCH_TAG="Intel 80386" ;;
  *)         ARCH_TAG="" ;;
esac

cd "$FLAKE"
PACKAGE_ROOT=".#packages.$SYSTEM"

# Получаем фактический публичный экспорт pkgsModule.export.
if ! ALL_JSON=$(nix eval "$PACKAGE_ROOT" --apply builtins.attrNames --json); then
  echo "Ошибка: не удалось прочитать $PACKAGE_ROOT из Flake." >&2
  exit 1
fi
mapfile -t ALL < <(jq -r '.[]' <<<"$ALL_JSON")

if (( ${#ALL[@]} == 0 )); then
  echo "Ошибка: $PACKAGE_ROOT не экспортирует ни одного пакета." >&2
  exit 1
fi

# Нормализуем введённые имена:
# - lucerno-packages.ostirus -> ostirus
# - packages.ostirus / x86_64-linux.ostirus -> ostirus
# - /path/pkg_ostirus.nix -> ostirus
normalize_name() {
  local name="$1" base
  if [[ "$name" == */* ]]; then
    base="${name##*/}"
    if [[ "$base" =~ ^pkg_(.+)\.nix$ ]]; then
      name="${BASH_REMATCH[1]}"
    elif [[ "$base" =~ ^wrap_(.+)\.nix$ ]]; then
      name="${BASH_REMATCH[1]}"
    else
      name="$base"
    fi
  fi
  name="${name#lucerno-packages.}"
  name="${name#packages.}"
  name="${name#"$SYSTEM".}"
  printf '%s' "$name"
}

PKGS=()
if (( ${#FILTER[@]} == 0 )); then
  PKGS=("${ALL[@]}")
else
  declare -A SELECTED=()
  declare -A KNOWN=()
  for known in "${ALL[@]}"; do
    KNOWN["$known"]=1
  done
  for raw in "${FILTER[@]}"; do
    name="$(normalize_name "$raw")"
    if [[ -z "${SELECTED[$name]+x}" ]]; then
      if [[ -n "${KNOWN[$name]+x}" ]]; then
        PKGS+=("$name")
        SELECTED["$name"]=1
      else
        printf 'Ошибка: пакет "%s" не найден в %s.\n' "$raw" "$PACKAGE_ROOT" >&2
        printf 'Доступные имена можно посмотреть командой:\n  nix eval %q --apply builtins.attrNames\n' "$PACKAGE_ROOT" >&2
        exit 2
      fi
    fi
  done
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/audit-pkgs.XXXXXX")"
chmod 700 "$WORK"
trap 'rm -rf -- "$WORK"' EXIT

WARN=0
INFO=0
OK=0
SKIP=0
TOTAL=0

info() { printf 'ℹ️  %s\n' "$*"; INFO=$((INFO + 1)); }
warn() { printf '⚠️  %s\n' "$*"; WARN=$((WARN + 1)); }
ok()   { printf '✓ %s\n' "$*"; OK=$((OK + 1)); }
skip() { printf '⏭ %s\n' "$*"; SKIP=$((SKIP + 1)); }

# nix derivation show возвращает { "derivations": { "<drv-name>": {...} } }.
# Учитываем также structuredAttrs, где атрибуты могут лежать в env.__json.
get_drv_field() {
  local json="$1" drv="$2" key="$3"
  jq -r --arg drv_name "${drv##*/}" --arg k "$key" '
    (.derivations // .) as $all
    | ($all[$drv_name] // ($all | to_entries[0].value) // {}) as $d
    | ($d.env // {}) as $env
    | (
        if ($env.__json? | type) == "string" then
          (try ($env.__json | fromjson) catch {}) as $structured
          | ($env[$k] // $structured[$k] // empty)
        else
          ($env[$k] // empty)
        end
      )
    | if type == "string" then . else empty end
  ' <<<"$json"
}

# Возвращает значения поля по одному на строку.
# Поддерживает строку и JSON-массив строк (в env или structuredAttrs).
# Отсутствующее/null/пустой список/пустая строка -> нет вывода.
get_drv_field_values() {
  local json="$1" drv="$2" key="$3"
  jq -r --arg drv_name "${drv##*/}" --arg k "$key" '
    (.derivations // .) as $all
    | ($all[$drv_name] // ($all | to_entries[0].value) // {}) as $d
    | ($d.env // {}) as $env
    | (if ($env.__json? | type) == "string" then (try ($env.__json | fromjson) catch {}) else {} end) as $structured
    | (if $env | has($k) then $env[$k]
       elif $structured | has($k) then $structured[$k]
       else null end) as $v
    | if ($v | type) == "string" then
        ($v | split("[[:space:]]+"; "g")[]? | select(. != ""))
      elif ($v | type) == "array" then
        $v[]? | select(type == "string" and . != "")
      else
        empty
      end
  ' <<<"$json"
}

get_drv_input_srcs() {
  local json="$1" drv="$2"
  jq -r --arg drv_name "${drv##*/}" '
    (.derivations // .) as $all
    | ($all[$drv_name] // ($all | to_entries[0].value) // {})
    | (.inputSrcs // [])[]?
    | select(type == "string" and . != "")
  ' <<<"$json"
}

UNPACK_SKIP_MSG=""

unpack_one() {
  local src="$1" dest="$2" kind base out
  UNPACK_SKIP_MSG=""
  mkdir -p "$dest"

  if [[ -d "$src" ]]; then
    cp -a --no-preserve=ownership "$src/." "$dest/"
    return 0
  fi
  if [[ ! -f "$src" ]]; then
    UNPACK_SKIP_MSG="источник не найден или не является обычным файлом: $src"
    return 2
  fi

  kind="$(file -b -- "$src" 2>/dev/null || true)"
  base="${src##*/}"
  case "$kind" in
    *"Debian binary package"*)
      dpkg-deb --extract "$src" "$dest"
      ;;
    *"Zip archive"*|*"Java archive"*)
      unzip -qq "$src" -d "$dest"
      ;;
    *"POSIX tar archive"*|*"GNU tar archive"*|*"tar archive"*)
      tar --no-same-owner --no-same-permissions -xf "$src" -C "$dest"
      ;;
    *"gzip compressed data"*)
      if tar -tzf "$src" >/dev/null 2>&1; then
        tar --no-same-owner --no-same-permissions -xzf "$src" -C "$dest"
      else
        out="${base%.gz}"; [[ "$out" != "$base" ]] || out="decompressed-$base"
        gzip -dc -- "$src" > "$dest/$out"
      fi
      ;;
    *"bzip2 compressed data"*)
      if tar -tjf "$src" >/dev/null 2>&1; then
        tar --no-same-owner --no-same-permissions -xjf "$src" -C "$dest"
      else
        out="${base%.bz2}"; [[ "$out" != "$base" ]] || out="decompressed-$base"
        bzip2 -dc -- "$src" > "$dest/$out"
      fi
      ;;
    *"XZ compressed data"*)
      if tar -tJf "$src" >/dev/null 2>&1; then
        tar --no-same-owner --no-same-permissions -xJf "$src" -C "$dest"
      else
        out="${base%.xz}"; [[ "$out" != "$base" ]] || out="decompressed-$base"
        xz -dc -- "$src" > "$dest/$out"
      fi
      ;;
    *"Zstandard compressed data"*)
      if tar --zstd -tf "$src" >/dev/null 2>&1; then
        tar --zstd --no-same-owner --no-same-permissions -xf "$src" -C "$dest"
      else
        if command -v zstd >/dev/null 2>&1; then
          out="${base%.zst}"; [[ "$out" != "$base" ]] || out="decompressed-$base"
          zstd -q -d -c -- "$src" > "$dest/$out"
        else
          UNPACK_SKIP_MSG="zstd-файл пропущен: zstd отсутствует."
          return 2
        fi
      fi
      ;;
    *"RPM"*|*"Microsoft Cabinet"*|*"7-zip archive"*|*"RAR archive"*)
      UNPACK_SKIP_MSG="формат не поддерживается: $base ($kind)"
      return 2
      ;;
    *)
      # Shell-скрипты, бинарники неизвестного формата и прочее только копируются.
      cp -- "$src" "$dest/"
      ;;
  esac
}

elf_list() {
  local root="$1" path desc
  while IFS= read -r -d '' path; do
    desc="$(file -b -- "$path" 2>/dev/null || true)"
    [[ "$desc" == ELF* ]] || continue
    if [[ -z "$ARCH_TAG" || "$desc" == *"$ARCH_TAG"* ]]; then
      printf '%s\0' "$path"
    fi
  done < <(find "$root" -type f -print0 2>/dev/null)
}

audit_tree() {
  local root="$1" label="$2" elf needed_libs lib
  local count=0
  while IFS= read -r -d '' elf; do
    count=$((count + 1))
    needed_libs="$(readelf -d -- "$elf" 2>/dev/null |
      sed -n 's/.*(NEEDED).*Shared library: \[\([^]]*\)\].*/\1/p' || true)"
    if [[ -n "$needed_libs" ]]; then
      while IFS= read -r lib; do
        [[ -n "$lib" ]] || continue
        case "$lib" in
          libc.so*|libm.so*|libpthread.so*|libdl.so*|librt.so*|\
          ld-linux*.so*|libgcc_s.so*|libstdc++.so*|libresolv.so*|\
          libutil.so*|libcrypt.so*|libnix*.so*)
            ;;
          *)
            info "$label: ELF $(basename -- "$elf") требует $lib (проверь runtime-путь/обёртку)."
            ;;
        esac
      done <<<"$needed_libs"
    fi

    if (( DLOPEN )); then
      local strings_out
      strings_out="$(strings -- "$elf" 2>/dev/null |
        grep -Eo 'lib[A-Za-z0-9_.+-]+\.so(\.[0-9]+)*' | sort -u || true)"
      if [[ -n "$strings_out" ]]; then
        while IFS= read -r lib; do
          info "$label: возможная dlopen-зависимость $lib ($(basename -- "$elf"))."
        done <<<"$strings_out"
      fi
    fi
  done < <(elf_list "$root")

  if (( count == 0 )); then
    info "$label: ELF-файлы не найдены (или не совпала архитектура $SYSTEM)."
  else
    ok "$label: проверено ELF-файлов: $count"
  fi
}

audit_install_phase() {
  local phase="$1" pname="$2" line
  [[ -n "$phase" ]] || {
    info "$pname: явный installPhase не найден в env (может использоваться фаза stdenv по умолчанию)."
    return
  }

  # Намеренно не выполняем Bash. Ищем лишь распространённые признаки
  # копирования/установки файлов и потенциально пропущенных runtime deps.
  if grep -Eq '(^|[;&|[:space:]])(install|cp|make[[:space:]]+install|cmake[[:space:]]+--install)([[:space:]]|$)' <<<"$phase"; then
    ok "$pname: installPhase содержит типичные команды установки (эвристика)."
  else
    info "$pname: installPhase не распознан простой эвристикой."
  fi

  if grep -Eq '(^|[;&|[:space:]])(curl|wget|git[[:space:]]+clone)([[:space:]]|$)' <<<"$phase"; then
    warn "$pname: installPhase, похоже, обращается к сети."
  fi
  if grep -Eq '(^|[;&|[:space:]])(sudo|su|systemctl)([[:space:]]|$)' <<<"$phase"; then
    warn "$pname: installPhase содержит необычную системную команду."
  fi
}

printf '🔎 Эвристический аудит: %d дериваций\n' "${#PKGS[@]}"
printf '   Flake: %s\n   Экспорт: %s\n' "$FLAKE" "$PACKAGE_ROOT"
printf '   Исполнение исходников и shell-фаз отключено; ELF анализируются статически.\n'
printf '   Результаты не являются доказательством безопасности или корректности.\n'
printf '%s\n' '────────────────────────────────────────────────────────'

for pname in "${PKGS[@]}"; do
  TOTAL=$((TOTAL + 1))
  attr="$PACKAGE_ROOT.$pname"
  printf '\n📦 %s\n' "$pname"

  if ! drv="$(nix eval --raw "$attr.drvPath" 2>/dev/null)"; then
    warn "$pname: не удалось получить drvPath ($attr)."
    continue
  fi

  env_json="$(nix derivation show "$drv" 2>/dev/null)" || {
    warn "$pname: nix derivation show завершился ошибкой."
    continue
  }

  install_phase="$(get_drv_field "$env_json" "$drv" installPhase)"

  # Поддерживаем src/srcs (строка или JSON-массив строк, в т.ч. structuredAttrs).
  sources=()
  source_origins=()
  while IFS= read -r s; do
    [[ -n "$s" ]] || continue
    sources+=("$s")
    source_origins+=("src")
  done < <(get_drv_field_values "$env_json" "$drv" src)
  while IFS= read -r s; do
    [[ -n "$s" ]] || continue
    sources+=("$s")
    source_origins+=("srcs")
  done < <(get_drv_field_values "$env_json" "$drv" srcs)

  # Резервный вариант: inputSrcs — входные источники derivation, но не
  # каждый элемент обязательно является основным архивом src.
  if (( ${#sources[@]} == 0 )); then
    while IFS= read -r s; do
      [[ -n "$s" ]] || continue
      sources+=("$s")
      source_origins+=("inputSrcs")
    done < <(get_drv_input_srcs "$env_json" "$drv")
    if (( ${#sources[@]} )); then
      info "$pname: src/srcs не найдены в env; анализируются inputSrcs как кандидаты."
    fi
  fi

  if (( ${#sources[@]} == 0 )); then
    info "$pname: в derivation не найдены src/srcs и inputSrcs."
  else
    src_index=0
    for i in "${!sources[@]}"; do
      source="${sources[$i]}"
      origin="${source_origins[$i]:-unknown}"
      src_index=$((src_index + 1))
      # --fetch поддерживается только для однозначного одиночного src.
      # Для srcs/multiple/inputSrcs/неоднозначных случаев не строим неверный атрибут.
      if [[ ! -e "$source" && "$FETCH" -eq 1 ]]; then
        if [[ "$origin" == "src" && ${#sources[@]} -eq 1 ]]; then
          printf '  Получение source %d через nix build %s.src...\n' "$src_index" "$attr"
          fetched="$(nix build "$attr.src" --no-link --no-substitute --print-out-paths 2>/dev/null | tail -n1 || true)"
          [[ -n "$fetched" && -e "$fetched" ]] && source="$fetched"
        else
          skip "$pname: source#$src_index ($origin) недоступен локально; --fetch поддерживается только для одиночного src, этот вариант пропущен."
          continue
        fi
      fi
      if [[ ! -e "$source" ]]; then
        if [[ "$FETCH" -eq 1 && "$origin" == "src" && ${#sources[@]} -eq 1 ]]; then
          skip "$pname: source#$src_index ($origin) недоступен локально после попытки --fetch: $source"
        else
          skip "$pname: source#$src_index ($origin) недоступен локально: $source (для одиночного src можно указать --fetch)."
        fi
        continue
      fi

      source_dir="$WORK/${pname//[^A-Za-z0-9_.-]/_}-$src_index"
      mkdir -p "$source_dir"
      if unpack_one "$source" "$source_dir"; then
        audit_tree "$source_dir" "$pname source#$src_index"
      else
        if [[ -n "$UNPACK_SKIP_MSG" ]]; then
          skip "$pname: source#$src_index $UNPACK_SKIP_MSG"
        else
          skip "$pname: source#$src_index не удалось распаковать."
        fi
      fi
    done
  fi

  audit_install_phase "$install_phase" "$pname"

  if (( BUILT )); then
    out="$(nix eval --raw "$attr.outPath" 2>/dev/null || true)"
    if [[ -n "$out" && -d "$out" ]]; then
      audit_tree "$out" "$pname output"
    else
      skip "$pname: output ещё не собран/недоступен; --built не запускает сборку."
    fi
  fi
done

printf '\n%s\n' '────────────────────────────────────────────────────────'
printf 'Пакетов: %d | ✓ %d   ⚠️  %d   ℹ️  %d   ⏭ %d\n' \
  "$TOTAL" "$OK" "$WARN" "$INFO" "$SKIP"
printf '%s\n' 'Это диагностический анализ, не доказательство безопасности или корректности.'
exit 0
