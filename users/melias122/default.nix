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
    agents.paseo
    agents.paseo-desktop
    agents.pi
    # unstable: 26.05 has 2.70.0 which depends on EOL nodejs-slim-20 (insecure,
    # not in binary cache -> compiles nodejs locally); 3.6.0 does not
    # unstable.redisinsight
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

  programs.home-manager.enable = true;
  home.username = "melias122";
  home.homeDirectory = "/home/melias122";
  home.stateVersion = "22.11";
}
