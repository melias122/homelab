{ config, pkgs, ... }:

let
  # Memories (app store) runs `perl exiftool` and `which ps` via proc_open; php-fpm gets
  # the system PATH, these units don't → indexing and its repair step fail without it.
  memoriesPath = [ pkgs.perl pkgs.which pkgs.procps ];
in
{
  services.nextcloud = {
    enable = true;
    package = pkgs.nextcloud35;
    hostName = "nextcloud.elias.sx";
    home = "/pool/nextcloud-new";
    https = true;
    autoUpdateApps.enable = true;
    maxUploadSize = "16G";
    configureRedis = true;
    config.dbtype = "sqlite";
    # UTC hour; heavy background jobs run 01:00–05:00 CET, after the restic backups.
    settings.maintenance_window_start = 0;
  };

  systemd.services.nextcloud-cron.path = memoriesPath;
  systemd.services.nextcloud-setup.path = memoriesPath;
  systemd.services.nextcloud-update-plugins.path = memoriesPath;

  services.nginx.virtualHosts.${config.services.nextcloud.hostName} = {
    listen = [{ addr = "100.98.141.25"; port = 54443; }];
  };
}
