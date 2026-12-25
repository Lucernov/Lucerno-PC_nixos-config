# modules/nx_zsh.nix
{ config, pkgs, myLib, lib, ... }:

let
  configDir = myLib.configDirName;

  # Публичный постквантовый age-ключ (единый источник — secrets/secrets.nix)
  # Экспортируется в .zshenv как $PQ_KEY...
  pqKey = (import ../secrets/secrets.nix)._admin;

  # Получить алиасы из модуля aliases.nix (они определены как programs.zsh.shellAliases)
  aliases = config.programs.zsh.shellAliases or {};
  # Превратить атрибуты в строки alias
  aliasLines = lib.mapAttrsToList (name: value: "alias ${name}=${lib.escapeShellArg value}") aliases;
  aliasString = builtins.concatStringsSep "\n" aliasLines;

  # Генерация .zshrc без системного файла
  zshrcContent = pkgs.writeText ".zshrc" ''
    # ====== PATH ======
    # В этом файле PATH НЕ задаётся. Источники PATH в системе:
    #   1. ~/.zshenv                                    — ~/.local/bin для ВСЕХ zsh
    #   2. ~/.config/plasma-workspace/env/path.sh      — ~/.local/bin для всех KDE приложений
    #   3. NixOS PAM (/etc/pam/environment)            — базовые системные пути
    #   4. kitty wrapper nixpkgs                        — хвост nix-store внутри kitty
    # (см. modules/nx_kitty.nix) Проверка:  echo $PATH | tr ':' '\n'

    # ====== Oh My Zsh ======
    export ZSH="${pkgs.oh-my-zsh}/share/oh-my-zsh"
    ZSH_THEME=""   # Отключаем тему Oh My Zsh, используем Powerlevel10k отдельно
    plugins=(
      git
      sudo
      extract
      web-search
      command-not-found
      colored-man-pages
      history
      npm
      node
      python
    # docker
    )
    source $ZSH/oh-my-zsh.sh

    # ====== Nix окружение: zsh внутри nix-shell / nix develop ======
    # Для корректного zsh внутри nix-shell используется nix-your-shell
    if command -v nix-your-shell >/dev/null 2>&1; then
      nix-your-shell zsh | source /dev/stdin
    fi

    # ====== Powerlevel10k ======
    source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/powerlevel10k.zsh-theme
    [[ -f ~/.p10k.zsh ]] && source ~/.p10k.zsh

    # ====== zoxide ======
    eval "$(zoxide init zsh)"

    # ====== Виджет fzf+zoxide (Ctrl+F) ======
    fzf-zoxide-widget() {
      local selected=$(zoxide query -l | fzf --preview 'tree -C {} | head -200')
      if [ -n "$selected" ]; then
        LBUFFER="cd $selected"
        zle accept-line
      fi
    }
    zle -N fzf-zoxide-widget
    bindkey '^F' fzf-zoxide-widget

    # ====== Настройки истории ======
    setopt EXTENDED_HISTORY
    setopt HIST_EXPIRE_DUPS_FIRST
    setopt HIST_IGNORE_DUPS
    setopt HIST_IGNORE_SPACE
    setopt HIST_VERIFY
    setopt SHARE_HISTORY
    setopt HIST_FCNTL_LOCK
    HISTFILE=$HOME/.zsh_history
    SAVEHIST=10000
    HISTSIZE=10000

    # ====== Цвета для стандартных утилит (ls, grep, tree) ======
    # Использует GNU dircolors. Не влияет на lsd/eza/bat — у них свои цвета
    eval "$(dircolors -b)"

    # ====== Автодополнение ======
    autoload -Uz compinit && compinit

    # ====== Подсветка синтаксиса ======
    source ${pkgs.zsh-syntax-highlighting}/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

    # ====== Автоподсказки ======
    source ${pkgs.zsh-autosuggestions}/share/zsh-autosuggestions/zsh-autosuggestions.zsh

    # ====== Алиасы (из aliases.nix) ======
    ${aliasString}
  '';

  # Генерация ~/.zshenv: отключает глобальные rc-файлы и добавляет ~/.local/bin в PATH
  # Читается ВСЕМИ zsh-шеллами (login и non-login), поэтому покрывает TTY/SSH
  zshenvContent = pkgs.writeText ".zshenv" ''
    setopt no_global_rcs

    # Идемпотентное добавление ~/.local/bin в PATH
    if [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
      export PATH="$HOME/.local/bin:$PATH"
    fi

    # ====== Постквантовый публичный ключ age ======
    # Единый источник — secrets/keys.nix. Доступен во ВСЕХ zsh-шеллах (интерактивных, скриптах, nix-shell -c), т.к. .zshenv читается всегда
    #   age -d -i ~/.config/agenix/keys-pq.txt имя.age > /tmp/f
    #   $EDITOR /tmp/f
    #   age -e -r "$PQ_KEY" -o имя.age < /tmp/f && shred -u /tmp/f
    export PQ_KEY="${pqKey}"

    # ====== uv: только системный Python, не качать предсобранный ======
    # На NixOS динамически слинкованный Python от uv не запускается (нет /lib64/ld-linux-x86-64.so.2). Запрещаем uv скачивать свой Python — он будет использовать python3 из /nix/store
    export UV_PYTHON_DOWNLOADS=never
    export UV_PYTHON_PREFERENCE=only-system

    # ====== API-ключ SandBase (для opencode) ======
    # Секрет расшифровывается agenix в /run/agenix/sandbase-api-key (не в git)
    # Экспорт только если файл доступен, чтобы не ломать shell вне активированной системы
    if [ -r /run/agenix/sandbase-api-key ]; then
      export SANDBASE_API_KEY="$(cat /run/agenix/sandbase-api-key)"
    fi

    # ====== API-ключ Context7 MCP (для opencode) ======
    # Секрет расшифровывается agenix в /run/agenix/context7-api-key (не в git)
    if [ -r /run/agenix/context7-api-key ]; then
      export CONTEXT7_API_KEY="$(cat /run/agenix/context7-api-key)"
    fi

    # ====== GitHub PAT для GitHub MCP (opencode) ======
    # Отдельный секрет (сырой токен) имеет приоритет. Если его нет — fallback на github-token
    # (формат nix.conf: access-tokens = github.com=<token>).
    if [ -z "''${GITHUB_PERSONAL_ACCESS_TOKEN:-}" ] && [ -r /run/agenix/github-mcp-token ]; then
      export GITHUB_PERSONAL_ACCESS_TOKEN="$(cat /run/agenix/github-mcp-token)"
    fi
    if [ -z "''${GITHUB_PERSONAL_ACCESS_TOKEN:-}" ] && [ -r /run/agenix/github-token ]; then
      _gh_pat="$(sed -n 's/^access-tokens *= *github\.com=//p' /run/agenix/github-token)"
      if [ -n "$_gh_pat" ]; then
        export GITHUB_PERSONAL_ACCESS_TOKEN="$_gh_pat"
      fi
      unset _gh_pat
    fi
  '';

in

{
  systemd.tmpfiles.rules = [
    (myLib.mkLink "${myLib.home}/.zshrc" zshrcContent)                                                  # Симлинк на .zshrc
    (myLib.mkLink "${myLib.home}/.zshenv" zshenvContent)                                                # Симлинк на .zshenv (отключает системные файлы)
    (myLib.mkLink "${myLib.home}/.p10k.zsh" "${myLib.home}/${configDir}/dotfiles/config/zsh/.p10k.zsh") # Симлинк для пользовательского .p10k.zsh
  ];
}

