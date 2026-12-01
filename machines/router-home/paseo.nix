{ config, ... }:

# Paseo daemon on box, exported to the tailnet: box's own Tailscale is sometimes on another tailnet.
# Connect to router-home.robin-shark.ts.net:6767 (box allows *.ts.net Host headers).
{
  systemd.sockets.paseo-proxy = {
    wantedBy = [ "sockets.target" ];
    listenStreams = [ "100.102.118.15:6767" ];
    # Tailnet IP may not exist yet at boot.
    socketConfig.FreeBind = true;
  };

  systemd.services.paseo-proxy = {
    requires = [ "paseo-proxy.socket" ];
    after = [ "paseo-proxy.socket" ];
    serviceConfig = {
      ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd 192.168.1.100:6767";
      DynamicUser = true;
    };
  };
}
