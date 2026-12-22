{ config, pkgs, ... }:

let
  nextcloudDb = "${config.services.nextcloud.datadir}/data/nextcloud.db";
  hassDb = "/var/lib/hass/home-assistant_v2.db";
  # Consistent copies of the live sqlite DBs (a plain copy can be torn). Temp file + mv:
  # local and b2 both start Monday 00:00.
  dbDumps = ''
    set -eu
    dump() {
      tmp=$(mktemp "$2.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      ${pkgs.sqlite}/bin/sqlite3 -cmd '.timeout 60000' "$1" "VACUUM INTO '$tmp'"
      mv "$tmp" "$2"
    }
    dump ${nextcloudDb} /var/backup/nextcloud/nextcloud.db
    dump ${hassDb} /var/backup/hass/home-assistant_v2.db
  '';
  exclude = [ "${nextcloudDb}*" "${hassDb}*" ];

  # State outside /pool git can't restore.
  statePaths = [
    "/var/lib/hass"
    "/var/lib/samba"
    "/var/lib/caddy"
    "/var/lib/firefly-iii"
    "/var/lib/unifi/data/backup"
    "/var/backup/vaultwarden"
    "/var/backup/nextcloud/nextcloud.db"
    "/var/backup/hass/home-assistant_v2.db"

    # Host identity: the agenix recipient key and the tailnet node.
    "/var/lib/tailscale"
  ] ++ map (k: k.path) config.services.openssh.hostKeys;
in
{
  systemd.tmpfiles.rules = [
    "d /var/backup/nextcloud 0700 root root -"
    "d /var/backup/hass 0700 root root -"
  ];

  age.secrets = {
    restic-password.file = ../../secrets/restic-password.age;
    restic-b2-env.file = ../../secrets/restic-b2-env.age;
  };

  services.restic.backups = {
    local = {
      repository = "/backup/restic";
      passwordFile = config.age.secrets.restic-password.path;
      paths = [ "/pool" ] ++ statePaths ++ [
        # Heat pump history on nvme/prometheus. Not in b2: compaction keeps rewriting blocks.
        "/var/lib/prometheus2"
      ];
      inherit exclude;
      backupPrepareCommand = dbDumps;
      pruneOpts = [
        "--keep-daily 14"
        "--keep-weekly 8"
        "--keep-monthly 12"
        "--keep-yearly 3"
        "--no-cache"
      ];
      extraBackupArgs = [
        # A check/prune from the backrest UI holds an exclusive lock; wait it out.
        "--retry-lock=1h"

        "-e timemachine"

        # The repo is a local disk, a cache would only duplicate its metadata.
        "--no-cache"
      ];
    };
    b2 = {
      repository = "b2:restic-homelab-backup:/pve-homelab-backup";
      passwordFile = config.age.secrets.restic-password.path;
      environmentFile = config.age.secrets.restic-b2-env.path;
      timerConfig = {
        OnCalendar = "weekly";
        # Overriding timerConfig drops the module's default; catch up a run missed while down.
        Persistent = true;
      };
      paths = [ "/pool" ] ++ statePaths;
      inherit exclude;
      backupPrepareCommand = dbDumps;
      extraBackupArgs = [
        "--retry-lock=1h"

        "-e timemachine"
      ];
      pruneOpts = [
        "--keep-weekly 8"
        "--keep-monthly 12"
        "--keep-yearly 3"
      ];
      # Read back a random 5 % of packs each run, not just the index; ~15 GB/week fits B2's free 3× egress.
      checkOpts = [ "--read-data-subset=5%" ];
    };
  };
}
