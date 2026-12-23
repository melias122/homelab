{ config, pkgs, lib, ... }:

let
  proxyPort = "-p tcp --dport 3773";
  tailnetDrop = "INPUT -i tailscale0 ${proxyPort} -j DROP";
in
{
  imports =
    [
      ./hardware-configuration.nix
      ./backup.nix

      ../../services/agenix.nix
      ../../services/docker-rootless.nix
      ../../services/openssh.nix
      ../../services/printer.nix
      ../../services/tailscale.nix
    ];

  # Let the user-session systray control tailscaled without sudo.
  services.tailscale.extraSetFlags = [ "--operator=melias122" ];

  nix.settings.experimental-features = [ "flakes" "nix-command" ];
  # Prebuilt llm-agents packages; without it they build locally.
  nix.settings.extra-substituters = [ "https://cache.numtide.com" ];
  nix.settings.extra-trusted-public-keys = [ "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=" ];

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # Not HM programs.claude-code.settings: that replaces ~/.claude/settings.json with a
  # read-only symlink and drops the hooks/plugins Claude Code and agent tools write there.
  environment.etc."claude-code/managed-settings.json".text = builtins.toJSON {
    attribution.pr = "";
  };

  # permittedInsecurePackages is set in flake.nix (single source of truth).
  nixpkgs.config.allowUnfree = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 15;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.efi.efiSysMountPoint = "/boot/efi";
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
  # Disable SubVP/FAMS: a failed phantom plane allocation (fragmented RAM) oopses amdgpu and
  # freezes the display. Drop once drm/amd#6307 is fixed.
  boot.kernelParams = [ "amdgpu.dcdebugmask=0x20000" ];
  boot.kernel.sysctl = {
    "vm.swappiness" = 10;
  };

  networking.hostName = "box";

  # Not on the personal tailnet; vault.elias.sx's vhost admits this host's LAN IP.
  networking.hosts."192.168.1.45" = [ "vault.elias.sx" ];

  networking.networkmanager = {
    enable = true;
    plugins = with pkgs; [
      networkmanager-openvpn
    ];
  };

  # Without resolved, tailscaled reads upstream DNS from resolv.conf right after
  # resume, before NM has written the DHCP server, and SERVFAILs until a LAN toggle.
  services.resolved.enable = true;

  time.timeZone = "Europe/Bratislava";

  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "sk_SK.UTF-8";
    LC_IDENTIFICATION = "sk_SK.UTF-8";
    LC_MEASUREMENT = "sk_SK.UTF-8";
    LC_MONETARY = "sk_SK.UTF-8";
    LC_NAME = "sk_SK.UTF-8";
    LC_NUMERIC = "sk_SK.UTF-8";
    LC_PAPER = "sk_SK.UTF-8";
    LC_TELEPHONE = "sk_SK.UTF-8";
    LC_TIME = "sk_SK.UTF-8";
  };

  services.xserver = {
    enable = true;

    xkb.layout = "us";
    xkb.variant = "";

    desktopManager = {
      xterm.enable = false;
    };
  };

  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome = {
    enable = true;
  };

  environment.systemPackages = with pkgs; [
    # Some apps (zoom) still need the pulseaudio tooling.
    pulseaudioFull
  ];

  # User packages are managed by Home Manager (see users/melias122).
  users.users.melias122 = {
    isNormalUser = true;
    description = "Martin Eliáš";
    extraGroups = [ "networkmanager" "wheel" ];
  };

  fonts.packages = with pkgs; [
    fira-code
    fira-code-symbols
    ibm-plex
  ];

  networking.firewall.enable = true;
  networking.firewall.extraCommands = ''
    # Tailscale accepts tailscale0 before nixos-fw. Drop direct T3 traffic in mangle first.
    for cmd in iptables ip6tables; do
      "$cmd" -w -t mangle -C ${tailnetDrop} 2>/dev/null || "$cmd" -w -t mangle -A ${tailnetDrop}
    done
    # Personal tailnet via router-home's HAProxy.
    iptables -A nixos-fw -i enp8s0 -s 192.168.1.1 ${proxyPort} -j nixos-fw-accept
  '';
  # extraStopCommands also runs on reload, which would briefly expose the port.
  systemd.services.firewall.postStop = ''
    for cmd in iptables ip6tables; do
      "$cmd" -w -t mangle -D ${tailnetDrop} 2>/dev/null || true
    done
  '';

  # Also enables AMD microcode updates.
  services.fwupd.enable = true;
  hardware.enableRedistributableFirmware = true;

  services.fstrim.enable = true;

  # launcher.keychron.com talks WebHID; hidraw nodes are root-only without this.
  # Must sort before 73-seat-late.rules, so extraRules (99-local) is too late for uaccess.
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/70-keychron.rules" ''
      KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3434", MODE="0660", TAG+="uaccess"
    '')
  ];

  services.kanata.enable = true;
  services.kanata.keyboards.box = {
    config = ''
    (defsrc
      caps)
    (deflayer default
      lctl)
    '';
    devices = [];
  };

  programs.steam.enable = true;

  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
  ];

  system.stateVersion = "22.11";
}
