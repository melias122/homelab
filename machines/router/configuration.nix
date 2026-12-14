{ config, pkgs, ... }:

{
  imports =
    [
      ./hardware-configuration.nix

      ../../roles/common.nix
      ../../services/bmc.nix
      ../../services/no-turbo.nix
      ../../services/node-exporter.nix
      ../../services/postfix.nix
      ../../services/upgrade.nix

      ./blocky.nix
      ./dhcpd4.nix
      ./nftables.nix
      ./pppd.nix
    ];

  hardware.cpu.intel.updateMicrocode = true;

  bmc.address = "192.168.99.12";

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

  systemd.network.networks = {
    "10-lan" = {
      matchConfig.Name = "eno1";
      address = [ "192.168.2.1/24" ];
      linkConfig.RequiredForOnline = "routable";
    };

    # Raw PPPoE link, pppd owns ppp0 on top of it.
    "10-wan" = {
      matchConfig.Name = "eno2";
      networkConfig.LinkLocalAddressing = "no";
      linkConfig.RequiredForOnline = "no";
    };

    # 10GbE, currently unused.
    "10-lan-10g" = {
      matchConfig.Name = "enp2s0";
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
  services.tailscale.extraSetFlags = [
    "--advertise-routes=192.168.2.10/32,192.168.2.11/32,192.168.2.12/32"
  ];

  # WAN and tailnet: without them the router cannot be fixed remotely.
  upgrade.healthCheck = ''
    ${pkgs.iputils}/bin/ping -q -c1 -W2 1.1.1.1 >/dev/null &&
    ${config.services.tailscale.package}/bin/tailscale status --json |
      ${pkgs.jq}/bin/jq -e '.BackendState == "Running" and .Self.Online' >/dev/null
  '';
  # Two days after router-home, which gets fixed by hand if a generation is bad.
  upgrade.rebootAt = "Fri 08:00";

  environment.systemPackages = with pkgs; [
    conntrack-tools
  ];

  system.stateVersion = "21.05";

}
