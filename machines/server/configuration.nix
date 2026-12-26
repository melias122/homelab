{ config, lib, pkgs, ... }:

{
  imports =
    [
      ./hardware-configuration.nix

      ../../roles/common.nix
      ../../services/bmc.nix
      ../../services/node-exporter.nix
      ../../services/postfix.nix
      ../../services/upgrade.nix

      ./airconnect.nix
      ./apcupsd.nix
      ./avahi.nix
      ./box-backup.nix
      ./caddy.nix
      ./firefly.nix
      ./frigate.nix
      ./home-assistant.nix
      ./iot.nix
      ./minidlna.nix
      ./monitoring.nix
      ./mosquitto.nix
      ./nextcloud.nix
      ./paradox.nix
      ./restic.nix
      ./tailnet-guard.nix
      ./timemachine.nix
      ./unifi.nix
      ./vaultwarden.nix
    ];

  hardware.cpu.intel.updateMicrocode = true;

  bmc.address = "192.168.99.10";

  boot = {
    loader.grub = {
      enable = true;

      # by-id because /dev/sd* enumeration drifts: after the 2026-08-18 reboot
      # /dev/sda was a ZFS pool disk, grub-install failed and every
      # switch-to-configuration aborted before activating any unit.
      device = "/dev/disk/by-id/ata-ADATA_SU800NS38_2I4820029397";
    };

    supportedFilesystems = [ "zfs" ];

    # Root is ext4, no root pool to force-import (26.11 default).
    zfs.forceImportRoot = false;

    zfs.extraPools = [
      "backup"
      "pool"
      "nvme"
      "frigate"
    ];

    kernelParams = ["zfs.zfs_arc_max=17179860388"]; # 16G

    # Tailnet-bound listeners start before tailscale0 has 100.98.141.25; without
    # this Prometheus and the exporters burn their restart limit on EADDRNOTAVAIL
    # and stay failed after every boot.
    kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;
  };

  # After the 04:40 upgrade, before anyone needs HA.
  upgrade.rebootAt = "Wed 05:30";
  # Local only: after a power cut router-home boots too, so WAN and tailnet come up late.
  upgrade.healthCheck = ''
    systemctl is-active -q sshd &&
    ${config.boot.zfs.package}/bin/zpool list ${toString config.boot.zfs.extraPools} >/dev/null
  '';

  # Write-heavy state on the nvme mirror, off the single root SSD (74 % endurance
  # used 2026-10). Datasets are imperative: `zfs create -o mountpoint=legacy`,
  # recordsize=16K for the hass/unifi/firefly DBs. Legacy mounts so journal flush and the
  # units using these paths wait for them; nofail keeps the host reachable if nvme
  # won't import, x-systemd.before restores the ordering nofail drops. Not all of
  # /var/log: NixOS mounts that in initrd, pulling the nvme import into stage 1.
  fileSystems = let
    nvme = dataset: {
      device = "nvme/${dataset}";
      fsType = "zfs";
      options = [ "nofail" "x-systemd.before=local-fs.target" ];
    };
  in {
    "/var/log/journal" = nvme "journal";
    "/var/cache" = nvme "cache";
    "/var/lib/hass" = nvme "hass";
    "/var/lib/unifi" = nvme "unifi";
    # SQLite rollback journal: GBs written and 1–20 s fsync per API PUT on the SSD.
    "/var/lib/firefly-iii" = nvme "firefly-iii";
    # Not write-heavy, but the password vault shouldn't sit on a single worn SSD.
    "/var/lib/bitwarden_rs" = nvme "vaultwarden";
  };

  networking = {
    hostName = "server";

    # Required by ZFS.
    hostId = "e6680915";

    useDHCP = false;

    interfaces = {
      # upper 1GbE (management)
      enp0s25.useDHCP = true;

      # lower 1GbE
      eno1.useDHCP = true;
    };

    # No 100.100.100.100 here: tailscaled reads it back as a system resolver and forwards to itself (DNS loop).
    nameservers = [
      "192.168.1.1"
    ];

    search = [
      "robin-shark.ts.net"
    ];

    firewall.enable = false;
  };

  environment.systemPackages = with pkgs; [
    restic
    zfs
  ];

  # ZED watches the pools, smartd the physical disks.
  services.smartd = {
    enable = true;
    notifications.mail = {
      enable = true;
      recipient = "martin@elias.sx";
    };
    # Short test every Saturday 02:00, long one from the 10th, one disk a day; clear of
    # the scrub on the 1st and the midnight backups.
    defaults.autodetected = "-a -s (S/../../6/02|L/../10/./04:024)";
  };

  # Local undo for the state that changes daily; restic covers disk loss.
  services.sanoid = {
    enable = true;
    datasets = lib.genAttrs [ "nvme/hass" "pool/nextcloud-new" ] (_: {
      hourly = 24;
      daily = 14;
      weekly = 8;
      monthly = 0;
      yearly = 0;
      autosnap = true;
      autoprune = true;
    });
  };

  services.zfs = {
    autoScrub.enable = true;

    zed.settings = {
      ZED_EMAIL_ADDR = [ "martin@elias.sx" ];
      ZED_EMAIL_PROG = "${pkgs.mailutils}/bin/mail";
      ZED_EMAIL_OPTS = "-s '@SUBJECT@' @ADDRESS@";

      ZED_NOTIFY_INTERVAL_SECS = 3600;
      ZED_NOTIFY_VERBOSE = true;
    };
  };

  # A short press on the case button powered it off (kids). Holding it still forces power-off.
  services.logind.settings.Login.HandlePowerKey = "ignore";

  services.tailscale.extraSetFlags = [
    "--accept-routes"
  ];

  # Tailscale sets MagicDNS per-interface via resolved instead of rewriting resolv.conf.
  services.resolved.enable = true;

  system.stateVersion = "22.05";

}
