#!/usr/bin/env bash
# dotfiles/scripts/upgrade.sh
set -euo pipefail
cd "$HOME/nixos-config"

ts() { date '+%Y-%m-%d %H:%M:%S'; }
push_or_warn() { git push || echo "⚠️  git push не удался (сеть?). Запушь позже через sync"; }

git add -A
git commit -m "pre-upgrade: $(ts)" || true
push_or_warn

if nh os switch --update; then
  git add flake.lock
  git commit -m "upgrade: $(ts)" || true
  push_or_warn
  echo "✅ Апгрейд применён. Если менялись ядро/systemd/драйвер — нужен ребут."
else
  echo "❌ Сборка или активация упала. flake.lock НЕ откатан — правь конфиг и повтори 'nh os switch'."
  echo "   Откат поколения: sudo nixos-rebuild switch --rollback --flake .#Lucerno-PC"
  exit 1
fi
