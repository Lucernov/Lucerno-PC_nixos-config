# modules/nx_agenix.nix
# Управление секретами через agenix.
#
# При активации системы agenix расшифровывает секреты из secrets/*.age
# и кладёт их в /run/agenix/<имя> (tmpfs, доступно только указанному owner).
#
# Использование в других модулях:
#   config.age.secrets."имя".path   →   /run/agenix/имя
#
# ─────────────────────────────────────────────────────────────────────────
# ⚠️  ВАЖНО: секреты зашифрованы постквантовыми (PQ) ключами age
# ─────────────────────────────────────────────────────────────────────────
# С версии age 1.3.0 поддерживаются гибридные постквантовые ключи
# (ML-KEM-768 + X25519). Все секреты в secrets/*.age перешифрованы на
# такой ключ, публичная часть которого лежит в secrets/keys.nix
# (импортируется в secrets/secrets.nix), а приватная — локально
# в ~/.config/agenix/keys-pq.txt (НЕ в git).
#
# ragenix пока НЕ умеет работать с PQ-ключами (ошибка "non-identity
# data" при попытке `ragenix -e` или `ragenix -r`). Поэтому для ручного
# редактирования секретов используется напрямую `age`.
#
# ─────────────────────────────────────────────────────────────────────────
# Полезные команды для работы с секретами
# ─────────────────────────────────────────────────────────────────────────
#
# Переменная $PQ_KEY с публичным PQ-ключом уже экспортируется в ~/.zshenv
# (генерируется в modules/nx_zsh.nix из secrets/keys.nix) и доступна во всех
# zsh-контекстах: интерактив, скрипты, nix-shell -c. Копировать ключ вручную
# в .bashrc/.zshrc больше не нужно. Проверка:
#   echo "$PQ_KEY" | head -c 30    # → age1pq1kusn74fxfxzljymvge0...
#
# Посмотреть / отредактировать существующий секрет:
#   cd ~/nixos-config/secrets
#   age -d -i ~/.config/agenix/keys-pq.txt github-token.age > /tmp/github-token
#   $EDITOR /tmp/github-token
#   age -e -r "$PQ_KEY" -o github-token.age < /tmp/github-token
#   shred -u /tmp/github-token
#
# Добавить новый секрет:
#   1. Добавить в secrets/secrets.nix строку "имя.age".publicKeys = [ admin ];
#   2. Создать файл с содержимым и зашифровать:
#        echo -n "СОДЕРЖИМОЕ" | age -e -r "$PQ_KEY" -o имя.age
#   3. Объявить секрет ниже в блоке secrets = { ... }
#
# Сменить GitHub-токен:
#   age -d -i ~/.config/agenix/keys-pq.txt github-token.age > /tmp/gh
#   # заменить содержимое на: access-tokens = github.com=ghp_НОВЫЙ_ТОКЕН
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
#        cd ~/nixos-config/secrets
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
#
# ─────────────────────────────────────────────────────────────────────────
# Резервная копия приватного ключа
# ─────────────────────────────────────────────────────────────────────────
# Приватный PQ-ключ можно зашифровать паролем (симметричное шифрование):
#   age -p ~/.config/agenix/keys-pq.txt > ~/agenix-keys-pq-backup.age
#   # спросит пароль дважды, создаст зашифрованный файл
#
# Восстановить:
#   age -d ~/agenix-keys-pq-backup.age > /tmp/restored-keys-pq.txt
#   # спросит пароль, восстановит файл
#
# Посмотреть содержимое без создания файла:
#   age -d ~/agenix-keys-pq-backup.age | head -3
#
# Старый (до-PQ) ключ ~/.config/agenix/keys.txt пока НЕ удаляйте —
# он может пригодиться, если придётся откатиться на старые .age-файлы
# или если какой-то инструмент (ragenix, старая версия age) его запросит.

{ myLib, ... }:

{
  age = {
    identityPaths = [ "/home/${myLib.userName}/.config/agenix/keys-pq.txt" ];    # Приватный PQ-ключ для расшифровки (локально, не в git). Создан через: age-keygen -pq -o ~/.config/agenix/keys-pq.txt

    secrets = {
      "wifi-password" = {                              # Пароль от Wi-Fi (используется в nx_network.nix)
        file  = ../secrets/wifi-password.age;
        owner = "root";
        group = "root";
        mode  = "0400";
      };

      "github-token" = {                               # GitHub-токен (используется в nx_git.nix → nix.conf)
        file  = ../secrets/github-token.age;
        owner = myLib.userName;
        mode  = "0400";
      };

      "git-credentials" = {                            # Git credentials (используется в nx_git.nix → ~/.git-credentials)
        file  = ../secrets/git-credentials.age;
        owner = myLib.userName;
        mode  = "0400";
      };

      "lucerno-password.hash" = {                      # Хеш пароля пользователя (используется в default.nix → hashedPasswordFile)
        file  = ../secrets/lucerno-password.hash.age;
        owner = "root";
        group = "root";
        mode  = "0400";
      };


      "rclone-conf" = {                                # Конфиг rclone (используется в nx_rclone.nix)
        file  = ../secrets/rclone-conf.age;
        owner = myLib.userName;
        mode  = "0400";
      };

      "amneziavpn-conf" = {                            # Конфиг AmneziaVPN (используется в hi_links.nix и kde plasma)
        file  = ../secrets/amneziavpn-conf.age;
        owner = myLib.userName;
        mode  = "0400";
      };

      "searxng-env" = {                                # Секреты SearXNG (SEARXNG_SECRET), используется в nx_searxng.nix
        file  = ../secrets/searxng-env.age;
        owner = "root";
        group = "root";
        mode  = "0400";
      };

      "gpt2giga-env" = {                               # .env для gpt2giga (ключ/настройки), используется в nx_gpt2giga.nix
        file  = ../secrets/gpt2giga-env.age;
        owner = myLib.userName;
        mode  = "0400";
      };

      "sandbase-api-key" = {                           # API-ключ SandBase (для opencode, используется в nx_zsh.nix / hi_links.nix)
        file  = ../secrets/sandbase-api-key.age;
        owner = myLib.userName;
        mode  = "0400";
      };

      "context7-api-key" = {                           # API-ключ Context7 MCP (для opencode, используется в nx_zsh.nix / hi_links.nix)
        file  = ../secrets/context7-api-key.age;
        owner = myLib.userName;
        mode  = "0400";
      };

      "github-mcp-token" = {                           # Отдельный GitHub PAT для GitHub MCP в opencode (сырой токен, одна строка)
        file  = ../secrets/github-mcp-token.age;
        owner = myLib.userName;
        mode  = "0400";
      };
    };
  };
}
