{ config, pkgs, myLib, ... }:

let
  inherit (myLib) home;
  configDir = myLib.configDirName;
in
{
  systemd.tmpfiles.rules = [
    # ── PATH для KDE Plasma (влияет на .desktop и все KDE-приложения) ──
    (myLib.mkDir "${home}/.config/plasma-workspace/env")
    (myLib.mkLink "${home}/.config/plasma-workspace/env/path.sh" (pkgs.writeText "path.sh" ''
      #!/bin/sh
      # Идемпотентное добавление ~/.local/bin в PATH.
      case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) export PATH="$HOME/.local/bin:$PATH" ;;
      esac
    ''))
    (myLib.mkLink "${home}/.config/plasma-workspace/env/sandbase-api-key.sh" (pkgs.writeText "sandbase-api-key.sh" ''
      #!/bin/sh
      # API-ключ SandBase для opencode (секрет из agenix, не в git/ни в nix store).
      if [ -r /run/agenix/sandbase-api-key ]; then
        export SANDBASE_API_KEY="$(cat /run/agenix/sandbase-api-key)"
      fi
    ''))
    (myLib.mkLink "${home}/.config/plasma-workspace/env/context7-api-key.sh" (pkgs.writeText "context7-api-key.sh" ''
      #!/bin/sh
      # API-ключ Context7 MCP для opencode (секрет из agenix, не в git/ни в nix store).
      if [ -r /run/agenix/context7-api-key ]; then
        export CONTEXT7_API_KEY="$(cat /run/agenix/context7-api-key)"
      fi
    ''))
    (myLib.mkLink "${home}/.config/plasma-workspace/env/github-mcp-token.sh" (pkgs.writeText "github-mcp-token.sh" ''
      #!/bin/sh
      # GitHub PAT для GitHub MCP в opencode.
      # Отдельный секрет (сырой токен) имеет приоритет; fallback — github-token (формат nix.conf).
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
    ''))

    # ---------- Переопределение путей домашних папок ----------
    (myLib.mkLink "${home}/.config/user-dirs.dirs" (pkgs.writeText "user-dirs.dirs" ''
      XDG_DESKTOP_DIR="$HOME/Desktop"
      XDG_DOWNLOAD_DIR="$HOME/Загрузки"
      XDG_TEMPLATES_DIR="$HOME/Templates"
      XDG_PUBLICSHARE_DIR="$HOME/Public"
      XDG_DOCUMENTS_DIR="/mnt/docs"
      XDG_MUSIC_DIR="/mnt/music"
      XDG_PICTURES_DIR="/mnt/images"
      XDG_VIDEOS_DIR="/mnt/video"
    ''))

    # ---------- Директории ----------
    (myLib.mkDir "${home}/${configDir}")
    (myLib.mkDir "${home}/.local/bin")
    (myLib.mkDir "${home}/.local/share")
    (myLib.mkDir "${home}/.local/share/applications")
    (myLib.mkDir "${home}/.local/share/Steam/config")
    (myLib.mkDir "${home}/.config")
    (myLib.mkDir "${home}/.config/autostart")
    "d ${home}/${configDir}/secrets 0750 ${myLib.userName} ${myLib.userName} -"

    # ---------- Симлинки конфигов ----------
    # Папка KDE содержит конфиги (kunifiedpush, qrca, UserFeedback), которые не управляются plasma-manager
    (myLib.mkLink "${home}/.config/KDE" "${home}/${configDir}/dotfiles/config/KDE")

    (myLib.mkLink "${home}/.config/btop" "${home}/${configDir}/dotfiles/config/btop")
    (myLib.mkLink "${home}/.config/fastfetch" "${home}/${configDir}/dotfiles/config/fastfetch")
    (myLib.mkLink "${home}/.config/MangoHud" "${home}/${configDir}/dotfiles/config/MangoHud")
    (myLib.mkLink "${home}/.config/mc" "${home}/${configDir}/dotfiles/config/mc")
    (myLib.mkLink "${home}/.config/obs-studio" "${home}/${configDir}/dotfiles/config/obs-studio")
    (myLib.mkLink "${home}/.config/qmmp" "${home}/${configDir}/dotfiles/config/qmmp")
    (myLib.mkLink "${home}/.config/TeamSpeak" "${home}/${configDir}/dotfiles/config/TeamSpeak")

    # ---------- Amnezia ----------
    (myLib.mkDir "${home}/.config/AmneziaVPN.ORG")
    (myLib.mkLink "${home}/.config/AmneziaVPN.ORG/AmneziaVPN.conf" config.age.secrets."amneziavpn-conf".path)

    # ---------- Authenticator ----------
    (myLib.mkLink "${home}/.local/share/authenticator" "${home}/${configDir}/dotfiles/config/authenticator")

    # ---------- Cliamp ----------
    (myLib.mkDir "${home}/.config/cliamp")
    (myLib.mkLink "${home}/.config/cliamp/playlists" "${home}/${configDir}/dotfiles/config/cliamp/playlists")
    (myLib.mkLink "${home}/.config/cliamp/config.toml" "${home}/${configDir}/dotfiles/config/cliamp/config.toml")
    (myLib.mkLink "${home}/.config/cliamp/radio_favorites.toml" "${home}/${configDir}/dotfiles/config/cliamp/radio_favorites.toml")

    # ---------- kate-agent-rust ----------
    (myLib.mkDir "${home}/.config/kate-agent-rust")
    (myLib.mkLink "${home}/.config/kate-agent-rust/config.json" "${home}/${configDir}/dotfiles/config/kate-agent-rust/config.json")

    # ---------- Kdenlive ----------
    (myLib.mkLink "${home}/.config/kdenlive-layoutsrc" "${home}/${configDir}/dotfiles/config/kdenlive/kdenlive-layoutsrc")
    (myLib.mkLink "${home}/.config/kdenliverc" "${home}/${configDir}/dotfiles/config/kdenlive/kdenliverc")
    (myLib.mkDir "${home}/.local/share/kdenlive")
    (myLib.mkLink "${home}/.local/share/kdenlive/export" "${home}/${configDir}/dotfiles/config/kdenlive/export")
    (myLib.mkLink "${home}/.local/share/kdenlive/layouts" "${home}/${configDir}/dotfiles/config/kdenlive/layouts")

    # ---------- OpenCode ----------
    (myLib.mkDir "${home}/.config/opencode")
    (myLib.mkLink "${home}/.config/opencode/opencode.json" "${home}/${configDir}/dotfiles/config/opencode/opencode.json")
    (myLib.mkLink "${home}/.config/opencode/AGENTS.md" "${home}/${configDir}/dotfiles/config/opencode/AGENTS.md")

    # ---------- SocialStream ----------
    (myLib.mkDir "${home}/.config/SocialStream")
    (myLib.mkLink "${home}/.config/SocialStream/config.json" "${home}/${configDir}/dotfiles/config/SocialStream/config.json")
    (myLib.mkLink "${home}/.config/SocialStream/savedSync.json" "${home}/${configDir}/dotfiles/config/SocialStream/savedSync.json")
    (myLib.mkLink "${home}/.local/bin/socialstreamninja" "/mnt/sys_archiv/pkgs/AppImages/socialstreamninja.AppImage") # v0.4.28

    # ---------- Vesktop ----------
    (myLib.mkDir "${home}/.config/vesktop")
    (myLib.mkLink "${home}/.config/vesktop/themes" "${home}/${configDir}/dotfiles/config/vesktop/themes")
    (myLib.mkLink "${home}/.config/vesktop/settings" "${home}/${configDir}/dotfiles/config/vesktop/settings")
    (myLib.mkLink "${home}/.config/vesktop/settings.json" "${home}/${configDir}/dotfiles/config/vesktop/settings.json")

    # ---------- Автозапуск ----------
    (myLib.mkLink "${home}/.config/autostart/amneziavpn.desktop" (pkgs.writeText "amneziavpn.desktop" ''
      [Desktop Entry]
      Type=Application
      Name=AmneziaVPN
      Exec=amnezia-vpn
      Icon=amnezia-vpn
      X-KDE-autostart-after=panel
      StartupNotify=false
      Terminal=false
    ''))

    # ========== .desktop файлы ==========

    # --- Ярлык REAPER в меню KDE ---
    (myLib.mkLink "${home}/.local/share/applications/reaper-x11.desktop" (pkgs.writeText "reaper-x11.desktop" ''
      [Desktop Entry]
      Version=1.0
      Type=Application
      Name=REAPER
      Comment=ПРОСТО БОЛЬ !!!
      Exec=/run/current-system/sw/bin/reaper %F
      Icon=cockos-reaper
      Categories=Audio;AudioVideo;
      Terminal=false
      StartupWMClass=REAPER
    ''))

    # --- Ярлык Minion в меню KDE ---
    (myLib.mkLink "${home}/.local/share/applications/minion.desktop" (pkgs.writeText "minion.desktop" ''
      [Desktop Entry]
      Version=1.0
      Type=Application
      Name=Minion
      Comment=Управление аддонами для MMORPG
      Exec=minion
      Icon=${home}/${configDir}/dotfiles/sys-icons/icon-minion.png
      Categories=Game;
      Terminal=false
      StartupWMClass=Minion
    ''))

    # --- Ярлык QMMP в меню KDE ---
    (myLib.mkLink "${home}/.local/share/applications/org.qmmp.qmmp.desktop" (pkgs.writeText "org.qmmp.qmmp.desktop" ''
      [Desktop Entry]
      Name=Qmmp
      Exec=/run/current-system/sw/bin/qmmp %F
      Icon=qmmp
      Terminal=false
      Type=Application
      Categories=Audio;AudioVideo;
    ''))

    # --- Ярлык Ampero ---
    (myLib.mkLink "${home}/.local/share/applications/ampero2.desktop" (pkgs.writeText "ampero2.desktop" ''
      [Desktop Entry]
      Type=Application
      Name=Ampero II
      Comment=Hotone Ampero II Editor
      Exec=env WINEPREFIX="/mnt/music/MUSIC-WINE/guitar" wine "/mnt/music/MUSIC-WINE/guitar/drive_c/Program Files/Hotone/Ampero II/Ampero II.exe"
      Icon=${home}/${configDir}/dotfiles/sys-icons/icon-hotone.png
      Categories=Audio;AudioVideo;
      StartupNotify=true
      Terminal=false
    ''))

    # --- Ярлык SocialStreamNinja ---
    (myLib.mkLink "${home}/.local/share/applications/socialstreamninja.desktop" (pkgs.writeText "socialstreamninja.desktop" ''
      [Desktop Entry]
      Version=1.0
      Type=Application
      Name=SocialStreamNinja
      Comment=Управление социальными сетями
      Exec=socialstreamninja
      Icon=${home}/${configDir}/dotfiles/sys-icons/icon-SocialStreamNinja.png
      Categories=Network;
      Terminal=false
      StartupNotify=true
    ''))

    # ----------Ярлык TeamSpeak 6 с поддержкой X11 в Wayland ----------
    (myLib.mkLink "${home}/.local/share/applications/teamspeak6.desktop" (pkgs.writeText "teamspeak6.desktop" ''
      [Desktop Entry]
      Categories=Audio;AudioVideo;Chat;Network
      Comment=TeamSpeak Voice Communication Client
      Exec=TeamSpeak --ozone-platform=x11 %F
      Icon=teamspeak6-client
      Name=TeamSpeak
      StartupWMClass=teamspeak-client
      Type=Application
      Version=1.5
    ''))

    # --- Ярлык включения проектора (Cinema ON) ---
    (myLib.mkLink "${home}/.local/share/applications/cinema-on.desktop" (pkgs.writeText "cinema-on.desktop" ''
      [Desktop Entry]
      Version=1.0
      Type=Application
      Name=Cinema ON
      Comment=Включить проектор (HDMI-A-1)
      Exec=${pkgs.systemd}/bin/systemd-run --user --scope -- ${pkgs.kdePackages.kscreen}/bin/kscreen-doctor output.HDMI-A-1.enable output.HDMI-A-1.mode.1 output.HDMI-A-1.position.2560,360
      Icon=video-display
      Categories=System;Settings;
      Terminal=false
    ''))

    # --- Ярлык выключения проектора (Cinema OFF) ---
    (myLib.mkLink "${home}/.local/share/applications/cinema-off.desktop" (pkgs.writeText "cinema-off.desktop" ''
      [Desktop Entry]
      Version=1.0
      Type=Application
      Name=Cinema OFF
      Comment=Выключить проектор (HDMI-A-1)
      Exec=${pkgs.systemd}/bin/systemd-run --user --scope -- ${pkgs.kdePackages.kscreen}/bin/kscreen-doctor output.HDMI-A-1.disable output.DP-1.priority.1
      Icon=video-display
      Categories=System;Settings;
      Terminal=false
    ''))
  ];
}
