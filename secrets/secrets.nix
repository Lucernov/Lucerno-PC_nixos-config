# secrets/secrets.nix
# Карта секретов для agenix.
#
# Здесь перечислены все секреты и публичные age-ключи, которыми их можно
# расшифровать. Сами публичные ключи вынесены в secrets/keys.nix, чтобы
# их можно было импортировать и в другие модули (например, nx_zsh.nix
# экспортирует admin как $PQ_KEY).
#
# Приватный PQ-ключ лежит в ~/.config/agenix/keys-pq.txt (локально, НЕ в git).
# Старый до-PQ ключ ~/.config/agenix/keys.txt пока не удалён — на случай
# отката или если старый инструмент его запросит.
#
# ─────────────────────────────────────────────────────────────────────────
# ⚠️  ragenix пока НЕ умеет работать с PQ-ключами (ошибка "non-identity
# data" при `ragenix -e` / `ragenix -r`). Для ручного редактирования
# используется напрямую `age`. $PQ_KEY доступен в zsh из ~/.zshenv.
# ─────────────────────────────────────────────────────────────────────────
#
# Как добавить новый секрет:
#   1. Добавить строку "имя.age".publicKeys = [ admin ];
#   2. Зашифровать:
#        cd ~/nixos-config/secrets
#        echo -n "СОДЕРЖИМОЕ" | age -e -r "$PQ_KEY" -o имя.age
#   3. Объявить в modules/nx_agenix.nix
#
# Посмотреть / отредактировать существующий секрет:
#   cd ~/nixos-config/secrets
#   age -d -i ~/.config/agenix/keys-pq.txt github-token.age > /tmp/f
#   $EDITOR /tmp/f
#   age -e -r "$PQ_KEY" -o github-token.age < /tmp/f && shred -u /tmp/f
#
# Конкретные примеры
# Сменить GitHub-токен:
#   age -d -i ~/.config/agenix/keys-pq.txt github-token.age > /tmp/gh
#   # заменить на: access-tokens = github.com=ghp_НОВЫЙ_ТОКЕН
#   age -e -r "$PQ_KEY" -o github-token.age < /tmp/gh && shred -u /tmp/gh
#
# Сменить git credentials:
#   age -d -i ~/.config/agenix/keys-pq.txt git-credentials.age > /tmp/gc
#   # заменить на: https://Lucernov:НОВЫЙ_ТОКЕН@github.com
#   age -e -r "$PQ_KEY" -o git-credentials.age < /tmp/gc && shred -u /tmp/gc
#
# Сменить пароль пользователя:
#   1. Сгенерировать новый хеш:  mkpasswd -m yescrypt
#      (ввести пароль дважды, скопировать $y$j9T$...)
#   2. Обновить секрет:
#        age -d -i ~/.config/agenix/keys-pq.txt lucerno-password.hash.age > /tmp/pw
#        # вставить новый хеш
#        age -e -r "$PQ_KEY" -o lucerno-password.hash.age < /tmp/pw && shred -u /tmp/pw
#
# Обновить rclone.conf (например, после `rclone config reconnect`):
#   age -d -i ~/.config/agenix/keys-pq.txt rclone-conf.age > /tmp/rc
#   # заменить содержимое на новый ~/.config/rclone/rclone.conf
#   age -e -r "$PQ_KEY" -o rclone-conf.age < /tmp/rc && shred -u /tmp/rc
#
# Обновить AmneziaVPN.conf:
#   age -d -i ~/.config/agenix/keys-pq.txt amneziavpn-conf.age > /tmp/av
#   # вставить новый конфиг целиком
#   age -e -r "$PQ_KEY" -o amneziavpn-conf.age < /tmp/av && shred -u /tmp/av

let
  keys = import ./keys.nix;
  admin = keys.admin;
in
{
  "wifi-password.age".publicKeys         = [ admin ];
  "github-token.age".publicKeys          = [ admin ];
  "git-credentials.age".publicKeys       = [ admin ];
  "lucerno-password.hash.age".publicKeys = [ admin ];
  "rclone-conf.age".publicKeys           = [ admin ];
  "amneziavpn-conf.age".publicKeys       = [ admin ];
}
