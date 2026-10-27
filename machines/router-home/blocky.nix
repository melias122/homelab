{ config, pkgs, ... }:

{
  services.blocky = {
    enable = true;
    settings = {
      ports.dns = 53;
      connectIPVersion = "v4";

      ports.http = 4000;
      prometheus.enable = true;

      # Console log floods the journal (4G/24d), boot logs rotate away.
      queryLog.type = "none";

      upstreams.groups = {
        default = [
          "https://dns.quad9.net/dns-query"
          "https://one.one.one.one/dns-query"
        ];

        router = [
          "1.1.1.1"
          "9.9.9.9"
        ];
      };
      upstreams.strategy = "strict";

      bootstrapDns = {
        upstream = "https://dns.quad9.net/dns-query";
        ips = [ "9.9.9.9" "149.112.112.112" ];
      };

      caching = {
        prefetching = true;
        minTime = "1m";
        maxTime = "1h";
        maxItemsCount = 100000;
      };

      # Split-DNS: LAN clients without tailscale can't reach these over the
      # public record (-> tailnet IP), so send them to the server's LAN IP.
      customDNS.mapping = {
        "financie.elias.sx" = "192.168.1.45";
        "financie-import.elias.sx" = "192.168.1.45";
        "frigate.elias.sx" = "192.168.1.45";
        "timemachine.elias.sx" = "192.168.1.45";
        "unifi.elias.sx" = "192.168.1.45";
      };

      blocking = {
        denylists = {
          default = [
            "https://big.oisd.nl/domainswild"
          ];
        };
        clientGroupsBlock = {
          default = [
            "default"
          ];
          router = [];
        };
      };
    };
  };
}
