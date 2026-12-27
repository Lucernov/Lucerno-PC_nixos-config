#!/usr/bin/env bash
set -uo pipefail
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

OK_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

ok()   { echo -e "  ${GREEN}✓${NC} $1"; OK_COUNT=$((OK_COUNT + 1)); }
warn() { echo -e "  ${YELLOW}⚠${NC} $1"; WARN_COUNT=$((WARN_COUNT + 1)); }
fail() { echo -e "  ${RED}✗${NC} $1"; FAIL_COUNT=$((FAIL_COUNT + 1)); }

echo "=== 1. СИСТЕМА ==="
# is-system-running вернёт "degraded" при failed-юнитах → оба ✗ ниже
# сработают одновременно. Это ожидаемо (двойной индикатор одной проблемы).
system_state="$(systemctl is-system-running 2>/dev/null)" || system_state_rc=$?
system_state_rc=${system_state_rc:-0}
if [[ "$system_state_rc" -eq 0 && "$system_state" == "running" ]]; then
  ok "systemd running"
else
  fail "systemd: ${system_state:-unknown}"
fi

if failed_out=$(systemctl --failed --no-legend 2>/dev/null); then
  failed_count=$(printf '%s\n' "$failed_out" | awk 'NF {c++} END {print c+0}')
  if [[ "$failed_count" -eq 0 ]]; then
    ok "нет failed-юнитов"
  else
    fail "failed units: $failed_count"
  fi
else
  fail "не удалось проверить failed units (ошибка systemctl --failed)"
fi

echo "=== 2. NVIDIA ==="
[[ -c /dev/nvidia0 ]] && ok "nvidia0 device" || fail "/dev/nvidia0 missing"
drv=$(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null)
[[ -n "$drv" ]] && ok "driver $drv" || fail "nvidia-smi"

echo "=== 3. АУДИО ==="
pgrep -x pipewire >/dev/null && ok "pipewire" || fail "pipewire"
pgrep -x wireplumber >/dev/null && ok "wireplumber" || fail "wireplumber"
[[ -e /run/current-system/sw/bin/pw-jack ]] && ok "pw-jack доступен" || fail "pw-jack"
# Проверка текущего состояния UPower (для WirePlumber); наличие в конфигурации не означает, что служба активна сейчас.
if systemctl is-active --quiet upower; then
  ok "UPower активен"
else
  warn "UPower не активен (проверьте состояние службы; в конфигурации UPower уже включён)"
fi

echo "=== 4. СЕТЬ ==="
ping -c1 -W2 github.com >/dev/null 2>&1 && ok "DNS + github.com" || fail "нет связи с github"
if nm_state=$(nmcli -t -f STATE g 2>/dev/null); then
  if [[ "$nm_state" == "connected" ]]; then
    ok "NetworkManager connected"
  else
    warn "NM state: ${nm_state:-unknown}"
  fi
else
  warn "не удалось проверить состояние NetworkManager (ошибка nmcli)"
fi

echo "=== 5. ОБЛАКА (rclone) ==="
for s in rclone-gdrive rclone-onedrive rclone-yandex; do
  systemctl is-active --quiet "$s" && ok "$s" || fail "$s"
done
[[ -x /run/current-system/sw/bin/fusermount3 ]] && ok "fusermount3" || fail "fusermount3"

echo "=== 6. НЕЙРОСЕТИ ==="
systemctl --user is-active --quiet llamacpp-nanbeige && ok "llamacpp-nanbeige" || warn "llamacpp-nanbeige (не автозапускается)"
systemctl --user is-active --quiet llamacpp-qwen && ok "llamacpp-qwen" || warn "llamacpp-qwen (не автозапускается)"
systemctl --user is-active --quiet comfyui && ok "comfyui" || warn "comfyui (не автозапускается)"

echo "=== 7. BTRFS ==="
# [FIX] Раньше: `sudo btrfs | awk` без -n (мог зависнуть на пароле в /dev/tty,
# 2>/dev/null это не скрывает) и без проверки exit-code (awk на пустом вводе
# печатает 0 → ложное «✓ без ошибок» при провале sudo).
if btrfs_out=$(sudo -n btrfs device stats / 2>/dev/null); then
  errs=$(printf '%s\n' "$btrfs_out" | awk '{sum+=$NF} END{print sum+0}')
  [[ "$errs" == "0" ]] && ok "btrfs без ошибок" || warn "btrfs errors: $errs"
else
  warn "btrfs: нет доступа (нужен passwordless sudo для btrfs)"
fi

echo "=== 8. АГЕНИКС ==="
[[ -f /run/agenix/github-token ]] && ok "секреты расшифрованы" || fail "agenix"

echo "=== 9. ЛОГИ ЯДРА И СИСТЕМЫ (предупреждения) ==="
# Проверяем наличие конкретных известных проблем
if journal_err_log=$(journalctl -b -p err --no-pager 2>/dev/null); then
  if grep -Fq 'sched_base_slice_ns' <<<"$journal_err_log"; then
    warn "sysctl: sched_base_slice_ns не существует в этом ядре (удалите из sysctl)"
  else
    ok "sysctl: в журнале ошибок не найдено sched_base_slice_ns"
  fi

  if grep -Eq 'unsafe path transition.*SocialStream' <<<"$journal_err_log"; then
    warn "tmpfiles: небезопасный путь ~/.config/SocialStream (проверьте, что это не симлинк на /)"
  else
    ok "tmpfiles: в журнале ошибок не найдено unsafe path transition для SocialStream"
  fi

  if grep -Fq 'another mDNS stack' <<<"$journal_err_log"; then
    warn "avahi: дублирующий mDNS-стек (отключите MulticastDNS в systemd-resolved)"
  else
    ok "avahi: в журнале ошибок не найдено конфликтов mDNS"
  fi

  if grep -Fq 'Failed to get percentage from UPower' <<<"$journal_err_log"; then
    warn "wireplumber: в журнале есть ошибка UPower; UPower уже включён в конфигурации, проверьте состояние службы"
  else
    ok "wireplumber: в журнале ошибок не найдено сообщений об UPower"
  fi
else
  warn "не удалось прочитать journalctl -b -p err; проверки журнала пропущены"
fi

echo ""
echo "=== ИТОГ ==="
echo "  Успешно: $OK_COUNT"
echo "  Предупреждений: $WARN_COUNT"
echo "  Ошибок: $FAIL_COUNT"
if [[ "$FAIL_COUNT" -gt 0 ]]; then
  echo "Есть ошибки ($FAIL_COUNT). Разбираем по одной."
  exit 1
fi

if [[ "$WARN_COUNT" -gt 0 ]]; then
  echo "Ошибок нет, но есть предупреждения ($WARN_COUNT)."
  exit 0
fi

echo "Ошибок и предупреждений нет."
exit 0
