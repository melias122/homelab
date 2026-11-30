{ config, pkgs, ... }:

let
  # No firewall on this host, so the leg is filtered here: IoT gets replies to what
  # the server opened and nothing else. ip_forward is on (podman), so without the
  # forward chain an IoT device could route through the server into the LAN.
  rules = pkgs.writeText "iot-filter.nft" ''
    table inet iot-filter
    delete table inet iot-filter
    table inet iot-filter {
      chain input {
        type filter hook input priority filter; policy accept;
        iifname != "iot" accept
        ct state { established, related } accept
        ct state invalid drop
        icmp type { echo-request, destination-unreachable, time-exceeded, parameter-problem } accept
        udp dport 5353 accept comment "mDNS: HA zeroconf keeps Shelly hosts current"
        ip saddr 10.1.20.80-10.1.20.85 udp sport 7000 accept comment "Gree replies to HA's discovery broadcast, no conntrack match"
        counter drop
      }

      chain forward {
        type filter hook forward priority filter; policy accept;
        iifname "iot" ct state { established, related } accept
        iifname "iot" counter drop
      }
    }
  '';
in
{
  # HA reaches IoT devices on L2, so the router is not in its path and broadcast
  # (Gree) and mDNS discovery work. No gateway: default route stays on eno1.
  networking.vlans.iot = { id = 20; interface = "eno1"; };
  networking.interfaces.iot.ipv4.addresses = [ { address = "10.1.20.45"; prefixLength = 24; } ];

  systemd.services.iot-filter = {
    description = "nftables filter for the IoT VLAN leg";
    wantedBy = [ "multi-user.target" ];
    before = [ "network-pre.target" ];
    wants = [ "network-pre.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.nftables}/bin/nft -f ${rules}";
      ExecStop = "${pkgs.nftables}/bin/nft delete table inet iot-filter";
    };
  };
}
