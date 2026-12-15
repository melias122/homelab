{
  # Box sometimes uses the work tailnet. Keep the personal endpoint on router-home.
  services.haproxy = {
    enable = true;
    config = ''
      global
        maxconn 64

      defaults
        mode tcp
        timeout connect 5s
        timeout client 1h
        timeout server 1h
        # Sleeping clients can leave half-closed WebSockets behind.
        timeout client-fin 30s
        timeout server-fin 30s

      listen paseo
        bind 100.102.118.15:6767
        server box 192.168.1.100:6767

      listen t3code
        bind 100.102.118.15:3773
        server box 192.168.1.100:3773
    '';
  };

  systemd.services.haproxy = {
    after = [ "tailscaled.service" ];
    # Retry the bind until Tailscale has assigned the address.
    startLimitIntervalSec = 0;
    serviceConfig = {
      RestartSec = "5s";
      # A stuck proxy previously saturated a core and overheated the router.
      CPUQuota = "10%";
    };
  };
}
