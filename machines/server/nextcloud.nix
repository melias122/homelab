{ config, pkgs, ... }:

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

  services.nginx.virtualHosts.${config.services.nextcloud.hostName} = {
    listen = [{ addr = "100.98.141.25"; port = 54443; }];
  };
}
