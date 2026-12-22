{ config, lib, pkgs, unstable, agents, ... }:

{
  imports = [
    ./copilot.nix
    ./go.nix
  ];

  home.packages = with pkgs; [
    appimage-run
    awscli2
    beekeeper-studio
    bruno
    curl
    docker-compose
    editorconfig-core-c
    emacs
    firefox
    gcc
    gh
    gnomeExtensions.appindicator # tray icons, needed by the tailscale systray
    gnumake
    google-chrome
    graphviz
    grpcurl
    hplip
    jq
    multimarkdown
    natscli
    kodi
    libreoffice
    agents.codex
    agents.paseo
    agents.paseo-desktop
    agents.pi
    agents.t3code
    # t3 pair advertises box's own addresses, unreachable from the personal tailnet.
    (writeShellScriptBin "t3-pair" ''
      set -eo pipefail
      url=$(${agents.t3code}/bin/t3 auth pairing create --base-dir "$HOME/.t3-desktop" \
        --base-url http://100.102.118.15:3773 --ttl 5m --json | ${jq}/bin/jq -er .pairUrl)
      printf '%s' "$url" | ${qrencode}/bin/qrencode -t ANSIUTF8
      printf '%s\n' "$url"
    '')
    ripgrep
    thunderbird
    vlc
    wl-clipboard # tailscale systray clipboard actions on Wayland
    xarchiver
    zip unzip

    zulu

    nodejs
    yarn
    typescript-language-server

    python3Minimal
    python3Packages.python-lsp-server

    cargo
    rustc
    rust-analyzer

    mise
    opentofu
    terraform
    terraform-ls

    zig
    zls
  ];

  home.file = {
    ".editorconfig".source = ./home/.editorconfig;
  };

  # Only the systemd service should own the server database.
  home.sessionVariables.T3CODE_HOME = "${config.home.homeDirectory}/.t3-desktop";
  xdg.desktopEntries.t3-box = let
    launcher = pkgs.writeShellScript "t3-box" ''
      set -eu
      export T3CODE_HOME="${config.home.sessionVariables.T3CODE_HOME}"
      settings="$T3CODE_HOME/userdata"
      ${pkgs.coreutils}/bin/mkdir -p "$settings"

      # T3 rewrites these files, so merge our preferences before each launch.
      update_settings() {
        local file="$settings/$1" tmp
        tmp=$(${pkgs.coreutils}/bin/mktemp "$file.XXXXXX")
        if [ -s "$file" ]; then
          ${pkgs.jq}/bin/jq -e "$2" "$file" > "$tmp"
        else
          ${pkgs.jq}/bin/jq -en "$2" > "$tmp"
        fi
        ${pkgs.coreutils}/bin/mv "$tmp" "$file"
      }

      update_settings desktop-settings.json '.localEnvironmentEnabled = false'
      update_settings client-settings.json '
        .toolCallVisibility = "zen"
        | .boringSidebarEnabled = false
        | .sidebarWorkingShelfEnabled = true
        | .chatWidth = "wide"
        | .browserLinkTarget = "system"
        | .pullRequestLinksOpenInApp = false'
      update_settings settings.json '
        .sidebarAutoSettleAfterDays = 3
        | .sidebarAutoSettleKeepPullRequests = true'
      exec ${agents.t3code-desktop}/bin/t3code-desktop "$@"
    '';
  in {
    name = "T3 Code (box)";
    exec = "${launcher} %U";
    settings.StartupWMClass = "com.t3tools.T3Code";
    icon = "${agents.t3code.unwrapped}/libexec/t3code/apps/server/dist/client/icon-192x192.png";
    categories = [ "Development" ];
  };

  xdg.configFile = {
    "." = {
      source = ./home/.config;
      recursive = true;
    };

    # `tailscale configure systray --enable-startup` would write outside nix.
    "autostart/tailscale-systray.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=Tailscale Systray
      Exec=/run/current-system/sw/bin/tailscale systray
    '';
  };

  dconf.settings = {
    "org/gnome/shell" = {
      enabled-extensions = [
        "appindicatorsupport@rgcjonas.gmail.com"
      ];
    };
    # Pointer speed follows mouse DPI only; tune it in the Keychron profiles.
    "org/gnome/desktop/peripherals/mouse" = {
      accel-profile = "flat";
    };
  };

  programs = {
    bash = {
      enable = true;
      historyControl = [
        "erasedups"
        "ignoredups"
      ];
    };

    git = {
      enable = true;
      settings = {
        user.name  = "Martin Eliáš";
        user.email = "martin@elias.sx";
      };

      includes = [
        {
          contents = {
            remote.pushdefault = "origin";
            core.whitespace = "tabsize=4";
            url = {
              "ssh://git@github.com" = {
                insteadOf = "https://github.com";
              };
            };
          };
        }
      ];
    };

    opencode = {
      enable = true;
      package = agents.opencode;
      settings = {
        permission = {
          external_directory = {
            "`/tmp/*" = "allow";
            "~/code/oddin/**" = "allow";
            "~/code/gadget/**" = "allow";
            "~/go/**" = "allow";
          };
        };
      };
    };

    claude-code = {
      enable = true;
      package = agents.claude-code;
    };


    ssh = {
      enable = true;
      enableDefaultConfig = false;
    };
  };

  # No password: box firewall admits 6767 only from router-home (its paseo-proxy on the personal tailnet).
  # graphical-session: GNOME has imported PATH / SSH_AUTH_SOCK into the user manager by then.
  systemd.user.services.paseo = {
    Unit = {
      Description = "Paseo daemon";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${agents.paseo}/bin/paseo daemon run";
      Environment = [
        "PASEO_LISTEN=0.0.0.0:6767"
        "PASEO_HOSTNAMES=.ts.net,box"
      ];
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Desktop app must not start its own daemon (it would take 6767 from the service above).
  # Patched, not home.file: the app rewrites this file via rename, replacing any symlink.
  home.activation.paseoDesktopSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    f=${config.xdg.configHome}/Paseo/desktop-settings.json
    mkdir -p "$(dirname "$f")"
    [ -s "$f" ] || echo '{"version":1}' > "$f"
    # legacyRendererSettingsImported: otherwise the app may merge old renderer settings over the flag.
    ${pkgs.jq}/bin/jq '.settings.daemon.manageBuiltInDaemon = false
      | .migrations.legacyRendererSettingsImported = true' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  '';

  systemd.user.services.t3code = {
    Unit = {
      Description = "T3 Code server";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${agents.t3code}/bin/t3 serve --base-dir %h/.t3-desktop --lan --port 3773";
      WorkingDirectory = "%h";
      # Startup output includes a one-time pairing token.
      StandardOutput = "null";
      Restart = "on-failure";
      RestartSec = "5s";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  programs.home-manager.enable = true;
  home.username = "melias122";
  home.homeDirectory = "/home/melias122";
  home.stateVersion = "22.11";
}
