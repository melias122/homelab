{ lib, pkgs, ... }:

let
  # AirConnect isn't packaged in nixpkgs. Use the upstream x86_64 build for Cast only.
  version = "1.12.8";
  src = pkgs.fetchurl {
    url = "https://github.com/philippe44/AirConnect/releases/download/${version}/AirConnect-${version}.zip";
    hash = "sha256-wlZNkfovZLLAoNKPo6G4/ULy8T5ysmYsx+Sf0O9C5ws=";
  };
  aircast = pkgs.runCommand "aircast-${version}" {
    nativeBuildInputs = [ pkgs.unzip pkgs.patchelf ];
  } ''
    mkdir -p "$out/bin"
    unzip -p ${src} aircast-linux-x86_64 > "$out/bin/aircast"
    chmod +x "$out/bin/aircast"
    # AirCast loads OpenSSL at runtime.
    patchelf --set-interpreter "${pkgs.stdenv.cc.bintools.dynamicLinker}" \
      --set-rpath "${lib.makeLibraryPath [ pkgs.openssl pkgs.stdenv.cc.libc ]}" "$out/bin/aircast"
  '';

  # Only the HT-ZF9 needs a bridge. The TV and SRS-X77 already advertise AirPlay.
  configFile = pkgs.writeText "aircast.xml" ''
    <aircast>
      <common>
        <enabled>0</enabled>
      </common>
      <device>
        <udn>ba975b4b2e271002e4ddd71712351dd1</udn>
        <name>Soundbar obývačka</name>
        <enabled>1</enabled>
      </device>
    </aircast>
  '';
in
{
  systemd.services.airconnect = {
    description = "AirPlay bridge for Sony HT-ZF9";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      ExecStart = "${aircast}/bin/aircast -b 192.168.1.45 -Z -x ${configFile}";
      Restart = "on-failure";
      RestartSec = "10s";
      TimeoutStopSec = "10s";
      DynamicUser = true;
      CapabilityBoundingSet = "";
      PrivateDevices = true;
      ProtectHome = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6 AF_NETLINK";

      # AirCast accepts unauthenticated audio and listens for mDNS on a wildcard socket.
      RestrictNetworkInterfaces = "lo eno1";
      IPAddressDeny = "any";
      IPAddressAllow = [ "127.0.0.0/8" "192.168.1.0/24" "224.0.0.251/32" ];
    };
  };
}
