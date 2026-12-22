{ pkgs, ... }:

let
  # Binding to the tailnet IP doesn't hide a service from the LAN: Linux answers ARP for it
  # on eno1. Before netavark's DNAT (-100), an input hook would miss published container ports.
  # An allowlist, so a new VLAN is closed by default; a second podman network must be added.
  rules = pkgs.writeText "tailnet-guard.nft" ''
    table inet tailnet-guard
    delete table inet tailnet-guard
    table inet tailnet-guard {
      chain prerouting {
        type filter hook prerouting priority -110; policy accept;
        iifname { "lo", "tailscale0", "podman0" } accept
        ip daddr 100.64.0.0/10 counter drop
        ip6 daddr fd7a:115c:a1e0::/48 counter drop
      }
    }
  '';
in
{
  # No ExecStop: a restart replaces the table atomically, without a gap.
  systemd.services.tailnet-guard = {
    description = "Drop LAN traffic to tailnet-bound services";
    wantedBy = [ "multi-user.target" ];
    before = [ "network-pre.target" ];
    wants = [ "network-pre.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.nftables}/bin/nft -f ${rules}";
    };
  };
}
