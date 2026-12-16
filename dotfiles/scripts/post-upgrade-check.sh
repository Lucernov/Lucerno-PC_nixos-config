#!/usr/bin/env bash
set -uo pipefail
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
ok()   { echo -e "  ${GREEN}✓${NC} $1"; }
fail() { echo -e "  ${RED}✗${NC} $1"; }
warn() { echo -e "  ${YELLOW}⚠${NC} $1"; }

echo "=== 1. СИСТЕМА ==="
# is-system-running вернёт "degraded" при failed-юнитах → оба ✗ ниже
# сработают одновременно. Это ожидаемо (двойной индикатор одной проблемы).
[[ "$(systemctl is-system-running)" == "running" ]] && ok "systemd running" || fail "systemd: $(systemctl is-system-running)"
failed=$(systemctl --failed --no-legend | wc -l)
[[ $failed -eq 0 ]] && ok "нет failed-юнитов" || fail "failed: $failed"

echo "=== 2. NVIDIA ==="
[[ -c /dev/nvidia0 ]] && ok "nvidia0 device" || fail "/dev/nvidia0 missing"
drv=$(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null)
[[ -n "$drv" ]] && ok "driver $drv" || fail "nvidia-smi"

echo "=== 3. АУДИО ==="
pgrep -x pipewire >/dev/null && ok "pipewire" || fail "pipewire"
pgrep -x wireplumber >/dev/null && ok "wireplumber" || fail "wireplumber"
[[ -e /run/current-system/sw/bin/pw-jack ]] && ok "pw-jack доступен" || fail "pw-jack"
# Проверка, что UPower запущен (для корректной работы WirePlumber)
systemctl is-active --quiet upower && ok "UPower" || warn "UPower не запущен (не критично для звука)"

echo "=== 4. СЕТЬ ==="
ping -c1 -W2 github.com >/dev/null 2>&1 && ok "DNS + github.com" || fail "нет связи с github"
nmcli -t -f STATE g | grep -q connected && ok "NetworkManager connected" || warn "NM не connected"

echo "=== 5. ОБЛАКА (rclone) ==="
for s in rclone-gdrive rclone-onedrive rclone-yandex; do
  systemctl is-active --quiet $s && ok "$s" || fail "$s"
done
[[ -x /run/current-system/sw/bin/fusermount3 ]] && ok "fusermount3" || fail "fusermount3"

echo "=== 6. НЕЙРОСЕТИ ==="
systemctl --user is-active --quiet ollama && ok "ollama" || warn "ollama (не автозапускается)"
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
if journalctl -b -p err | grep -q 'SystemMaxRetentionSec'; then
  warn "journald: неверный ключ SystemMaxRetentionSec (замените на MaxRetentionSec)"
else
  ok "journald: конфигурация корректна"
fi

if journalctl -b -p err | grep -q 'sched_base_slice_ns'; then
  warn "sysctl: sched_base_slice_ns не существует в этом ядре (удалите из sysctl)"
else
  ok "sysctl: параметры ядра записаны без ошибок"
fi

if journalctl -b -p err | grep -q 'unsafe path transition.*SocialStream'; then
  warn "tmpfiles: небезопасный путь ~/.config/SocialStream (проверьте, что это не симлинк на /)"
else
  ok "tmpfiles: путей с небезопасными переходами не найдено"
fi

if journalctl -b -p err | grep -q 'another mDNS stack'; then
  warn "avahi: дублирующий mDNS-стек (отключите MulticastDNS в systemd-resolved)"
else
  ok "avahi: конфликтов mDNS не обнаружено"
fi

if journalctl -b -p err | grep -q 'Failed to get percentage from UPower'; then
  warn "wireplumber: UPower не запущен (можно включить services.upower.enable)"
else
  ok "wireplumber: UPower доступен"
fi

echo ""
echo "Готово. Если есть ✗ — разбираем по одному."
