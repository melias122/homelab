{ config, pkgs, ... }:

let
  user = "melias122";
  home = config.users.users.${user}.home;
  server = "192.168.1.45";
  knownHosts = pkgs.writeText "restic-known-hosts" ''
    ${server} ${(import ../../secrets/hosts.nix).server}
  '';
  sshConfig = pkgs.writeText "restic-ssh" ''
    Host *
      BatchMode yes
      ConnectTimeout 15
      IdentityAgent none
      IdentitiesOnly yes
      IdentityFile ${config.age.secrets.restic-box-ssh.path}
      UserKnownHostsFile ${knownHosts}
      StrictHostKeyChecking yes
  '';
in
{
  age.secrets = {
    restic-box-password = { file = ../../secrets/restic-box-password.age; owner = user; };
    restic-box-ssh = { file = ../../secrets/restic-box-ssh.age; owner = user; };
  };

  services.restic.backups.box = {
    inherit user;
    repository = "sftp:restic-box@${server}:/repo";
    extraOptions = [ "sftp.args=-F${sshConfig}" ];
    passwordFile = config.age.secrets.restic-box-password.path;
    initialize = true;
    timerConfig = { OnCalendar = "daily"; Persistent = true; };
    pruneOpts = [ "--keep-daily 14" "--keep-weekly 4" "--group-by host" ];

    paths = map (path: "${home}/${path}") [
      "Desktop" "Documents" "Pictures" ".ssh" ".gnupg"
      ".aws" ".cert" ".kaf" ".local/share/keyrings" ".bash_history"
      ".config/Code/User"
      # Restic saves the symlinks in .claude/skills without following them.
      ".agents/skills" ".codex/skills"
      ".claude/projects" ".claude/history.jsonl" ".claude/settings.json"
      ".claude/CLAUDE.md" ".claude/skills" ".claude/agents" ".claude/reviews" ".claude/plans"
      ".codex/sessions" ".codex/archived_sessions" ".codex/history.jsonl" ".codex/config.toml"
      ".pi/agent"
      # The rest of ~/code is in git remotes.
      "code/gadget/AGENTS.md"
    ];
    exclude = [
      ".git" "node_modules" "Cache" "Code Cache" "GPUCache" "CacheStorage" "CachedData"
      "workspaceStorage" "globalStorage" "logs"
    ];
    # Adding a desktop app changes the path list, but should reuse yesterday's snapshot.
    extraBackupArgs = [ "--exclude-caches" "--group-by host" ];

    dynamicFilesFrom = ''
      set -eu
      cd ${home}
      # Chrome Sync covers the browser. Only User above matters for VS Code.
      for path in .config/*; do
        case "$path" in .config/google-chrome*|.config/Code) continue ;; esac
        printf '%s\n' "$PWD/$path"
      done

      # A live T3 database can have uncheckpointed WAL pages. Stage a consistent copy in /run.
      for app in .t3 .t3-desktop; do
        dir="$app/userdata"
        if [ -f "$dir/statev2.sqlite" ]; then
          dest="$RUNTIME_DIRECTORY/$app"
          mkdir -p "$dest"
          ${pkgs.sqlite}/bin/sqlite3 -readonly -cmd '.timeout 10000' "$dir/statev2.sqlite" ".backup '$dest/statev2.sqlite'"
          echo "$dest/statev2.sqlite"
          if [ -d "$dir/attachments" ]; then echo "$PWD/$dir/attachments"; fi
        fi
      done
    '';
  };

  systemd.services.restic-backups-box.serviceConfig = {
    RuntimeDirectoryMode = "0700";
    # NetworkManager can report online before the LAN is reachable after resume.
    Restart = "on-failure";
    RestartSec = "30min";
  };
}
