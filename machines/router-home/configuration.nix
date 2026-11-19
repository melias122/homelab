{ config, pkgs, ... }:

{
  imports =
    [
      ./hardware-configuration.nix

      ../../roles/common.nix
      ../../services/node-exporter.nix
     ../../services/postfix.nix
      ../../services/upgrade.nix

     ./blocky.nix
      ./dhcpd4.nix
      ./nftables.nix
      ./pppd.nix
    ];

  hardware.cpu.intel.updateMicrocode = true;

  boot = {
    loader.grub = {
      enable = true;

      device = "/dev/sda";
    };

   kernel.sysctl = {
      "net.ipv4.conf.all.forwarding" = true;
      "net.ipv6.conf.all.forwarding" = false;
    };
  };

  networking = {
    hostName = "router";
    
    useDHCP = false;
    useNetworkd = true;
    nat.enable = false;
    firewall.enable = false;
  };

  # IoT VLAN (TON618 SSID and wired IoT ports), 10.<site>.<vlan>.0/24.
  systemd.network.netdevs."20-iot" = {
    netdevConfig = { Kind = "vlan"; Name = "iot"; };
    vlanConfig.Id = 20;
  };

  # Wired cams only: kept off the cloud-connected IoT devices' L2.
  systemd.network.netdevs."50-cams" = {
    netdevConfig = { Kind = "vlan"; Name = "cams"; };
    vlanConfig.Id = 50;
  };

  # Horizont SSID: untrusted/temporary devices, internet only.
  systemd.network.netdevs."40-guest" = {
    netdevConfig = { Kind = "vlan"; Name = "guest"; };
    vlanConfig.Id = 40;
  };

  systemd.network.networks = {
    "10-lan" = {
      matchConfig.Name = "eno1";
      address = [ "192.168.1.1/24" ];
      vlan = [ "iot" "guest" "cams" ];
      linkConfig.RequiredForOnline = "routable";
    };

    "20-iot" = {
      matchConfig.Name = "iot";
      address = [ "10.1.20.1/24" ];
      linkConfig.RequiredForOnline = "routable";
    };

    "40-guest" = {
      matchConfig.Name = "guest";
      address = [ "10.1.40.1/24" ];
      linkConfig.RequiredForOnline = "routable";
      # Guests share 100 Mbit/s down (egress here), fair per guest; upload cap is in nftables.conf.
      cakeConfig = { Parent = "root"; Bandwidth = "100M"; FlowIsolationMode = "dual-dst-host"; };
    };

    "50-cams" = {
      matchConfig.Name = "cams";
      address = [ "10.1.50.1/24" ];
      linkConfig.RequiredForOnline = "routable";
    };

    # Raw PPPoE link, pppd owns ppp0 on top of it.
    "10-wan" = {
      matchConfig.Name = "eno2";
      networkConfig.LinkLocalAddressing = "no";
      linkConfig.RequiredForOnline = "no";
    };
  };

  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNS = "::1 127.0.0.1";
      DNSStubListener = "no";
    };
  };

  systemd.network.wait-online.ignoredInterfaces = [ "tailscale0" ];

  systemd.services.tailscaled = {
    after = [
      "network-online.target"
      "systemd-resolved.service"
    ];
    wants = [ "network-online.target" ];
  };

  services.tailscale.useRoutingFeatures = "server";
  # UniFi APs + box (Paseo). New routes need approval in the admin console.
  services.tailscale.extraSetFlags = [
    "--advertise-routes=192.168.1.10/32,192.168.1.11/32,192.168.1.12/32,192.168.1.13/32,192.168.1.100/32"
  ];

  # WAN and tailnet: without them the router cannot be fixed remotely.
  upgrade.healthCheck = ''
    ${pkgs.iputils}/bin/ping -q -c1 -W2 1.1.1.1 >/dev/null &&
    ${config.services.tailscale.package}/bin/tailscale status --json |
      ${pkgs.jq}/bin/jq -e '.BackendState == "Running" and .Self.Online' >/dev/null
  '';

  environment.systemPackages = with pkgs; [
    conntrack-tools
  ];

  system.stateVersion = "25.05";

}
