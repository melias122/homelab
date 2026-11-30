{ config, lib, pkgs, ... }:

let
  # VLAN devices keep their host octet there; the LAN list below stays the
  # single source (UniFi's per-client network override doesn't move Wi-Fi clients).
  iotOctets = [ 54 55 60 ] ++ lib.range 67 88 ++ lib.range 90 94 ++ [ 97 98 108 119 ];
  camOctets = [ 50 51 52 53 ];
  octet = l: lib.toInt (lib.last (lib.splitString "." l.Address));
  vlanDhcp = net: octets: {
    networkConfig.DHCPServer = true;

    dhcpServerConfig = {
      PoolOffset = 100;
      PoolSize = 151;
      DefaultLeaseTimeSec = 43200;
      EmitDNS = true;
      DNS = "${net}.1";
    };

    dhcpServerStaticLeases = map (l: l // { Address = "${net}.${toString (octet l)}"; })
      (lib.filter (l: lib.elem (octet l) octets)
        config.systemd.network.networks."10-lan".dhcpServerStaticLeases);
  };
in
{
  systemd.network.networks."20-iot" = vlanDhcp "10.1.20" iotOctets;
  systemd.network.networks."40-guest" = vlanDhcp "10.1.40" [ ];
  systemd.network.networks."50-cams" = vlanDhcp "10.1.50" camOctets;

  systemd.network.networks."10-lan" = {
    networkConfig.DHCPServer = true;

    dhcpServerConfig = {
      PoolOffset = 100;
      PoolSize = 151; # .100 - .250 inclusive
      DefaultLeaseTimeSec = 43200; # 12h (networkd default is 1h)
      EmitDNS = true;
      DNS = "192.168.1.1";
    };

    dhcpServerStaticLeases = [
      { MACAddress = "68:d7:9a:22:65:25"; Address = "192.168.1.2"; }  # unifi-switch-usw-pro-24
      { MACAddress = "74:fa:29:5f:26:06"; Address = "192.168.1.3"; }  # unifi-switch-usw-pro-max-16-poe
      { MACAddress = "0c:ea:14:cc:aa:c1"; Address = "192.168.1.10"; } # unifi-ap-predsien
      { MACAddress = "0c:ea:14:c1:10:75"; Address = "192.168.1.11"; } # unifi-ap-satnik
      { MACAddress = "e0:63:da:21:09:46"; Address = "192.168.1.12"; } # unifi-ap-poschodie
      { MACAddress = "68:d7:9a:1c:33:1e"; Address = "192.168.1.13"; } # unifi-ap-terasa
      { MACAddress = "e4:e7:49:a5:1e:86"; Address = "192.168.1.21"; } # tlaciaren
      { MACAddress = "48:5f:99:2c:00:25"; Address = "192.168.1.22"; } # tlaciaren-wifi
      { MACAddress = "0c:c4:7a:44:53:14"; Address = "192.168.1.45"; } # server

      { MACAddress = "30:dd:aa:77:ad:ca"; Address = "192.168.1.50"; } # cam1
      { MACAddress = "30:dd:aa:77:af:13"; Address = "192.168.1.51"; } # cam2
      { MACAddress = "30:dd:aa:77:ab:af"; Address = "192.168.1.52"; } # cam3
      { MACAddress = "30:dd:aa:77:b2:1b"; Address = "192.168.1.53"; } # cam4

      { MACAddress = "f4:70:18:5b:df:e2"; Address = "192.168.1.54"; } # zvoncek-vchod (EZVIZ HP7 Pro)
      { MACAddress = "50:91:e3:d0:d5:15"; Address = "192.168.1.55"; } # kamera-detska-poschodie (Tapo C225)

      { MACAddress = "ec:b5:fa:aa:37:9d"; Address = "192.168.1.60"; } # hue-bridge
      { MACAddress = "e4:b0:63:f3:5a:90"; Address = "192.168.1.67"; } # zasuvka-vonku-strecha (Shelly Outdoor Plug S G3, vianocne osvetlenie)
      { MACAddress = "d4:d4:da:ec:69:ac"; Address = "192.168.1.68"; } # zasuvka-vonku-osvetlenie (Shelly Plus Plug S)
      { MACAddress = "d8:85:ac:e7:7a:80"; Address = "192.168.1.69"; } # svetlo-schody-chodba (Shelly 2PM G4: schody orientacne + luster a chodba)
      { MACAddress = "d4:d4:da:35:95:f4"; Address = "192.168.1.70"; } # svetlo-pracovna (Shelly Plus 1PM)
      { MACAddress = "08:b6:1f:cc:18:0c"; Address = "192.168.1.71"; } # zaluzia-pracovna (Shelly Plus 2PM)
      { MACAddress = "8c:bf:ea:94:e0:4c"; Address = "192.168.1.72"; } # zaluzia-obyvacka-hsportal (Shelly 2PM G3)
      { MACAddress = "8c:bf:ea:99:de:74"; Address = "192.168.1.73"; } # zaluzia-obyvacka-fix (Shelly 2PM G3)
      { MACAddress = "e4:b3:23:13:d5:c4"; Address = "192.168.1.74"; } # zaluzia-detska-prizemie-fix (Shelly 2PM G3)
      { MACAddress = "8c:bf:ea:9b:8b:40"; Address = "192.168.1.75"; } # zaluzia-detska-prizemie-zahrada (Shelly 2PM G3)
      { MACAddress = "d8:85:ac:e2:fc:cc"; Address = "192.168.1.76"; } # zaluzia-chodba-poschodie-fix (Shelly 2PM G4)
      { MACAddress = "08:92:72:4f:ae:04"; Address = "192.168.1.77"; } # zavlaha (Shelly XT1 irrigation)
      { MACAddress = "e4:b0:63:76:8a:78"; Address = "192.168.1.78"; } # cerpadlo-tuv (Shelly 1PM Gen4 + Add-on, obehove cerpadlo TUV)
      { MACAddress = "d8:85:ac:e7:8a:70"; Address = "192.168.1.79"; } # zaluzia-chodba-poschodie-balkon (Shelly 2PM G4)

      # HA discovers the Gree units by broadcast; the leases only pin the addresses.
      { MACAddress = "c0:39:37:8c:93:39"; Address = "192.168.1.80"; } # klima-obyvacka
      { MACAddress = "c0:39:37:b1:2b:52"; Address = "192.168.1.81"; } # klima-pracovna
      { MACAddress = "c0:39:37:b0:db:ee"; Address = "192.168.1.82"; } # klima-spalna
      { MACAddress = "c0:39:37:b0:82:2c"; Address = "192.168.1.83"; } # klima-detska-prizemie
      { MACAddress = "c0:39:37:a0:f0:e3"; Address = "192.168.1.84"; } # klima-detska-poschodie
      { MACAddress = "c0:39:37:a1:41:cf"; Address = "192.168.1.85"; } # klima-izba3
      { MACAddress = "00:0a:5c:85:15:35"; Address = "192.168.1.86"; } # ovladac-tepelne-cerpadlo
      { MACAddress = "88:a6:8d:4f:8a:3e"; Address = "192.168.1.87"; } # striedac-fve (Deye logger)
      # Factory default is static .200 (inside the pool); after a reset set it back to DHCP.
      { MACAddress = "04:ee:e8:15:e0:54"; Address = "192.168.1.88"; } # striedac-fve-modbus (Waveshare RS485 TO POE ETH (B))

      { MACAddress = "44:27:45:5d:09:dc"; Address = "192.168.1.90"; } # chladnicka-kuchyna
      { MACAddress = "04:7b:cb:d1:00:2f"; Address = "192.168.1.91"; } # zmakcovac-technicka
      { MACAddress = "ec:30:8e:2b:12:54"; Address = "192.168.1.92"; } # kosacka-zahrada
      { MACAddress = "b0:4a:39:ba:fb:8e"; Address = "192.168.1.93"; } # vysavac-prizemie
      { MACAddress = "b0:4a:39:31:04:a7"; Address = "192.168.1.94"; } # vysavac-poschodie
      { MACAddress = "cc:98:8b:9f:33:7b"; Address = "192.168.1.95"; } # tv-obyvacka
      { MACAddress = "ac:9b:0a:30:0c:42"; Address = "192.168.1.96"; } # reprak-prenosny (Sony SRS-X77, wired port)
      { MACAddress = "d8:c8:0c:79:b7:56"; Address = "192.168.1.97"; } # svetlo-kuchyna-ostrovcek (Tuya rampa)
      { MACAddress = "d8:c8:0c:79:8f:cd"; Address = "192.168.1.98"; } # svetlo-obyvacka-rampa (Tuya)

      # Inside the dynamic pool on purpose; the lease keeps .100 from being handed out.
      { MACAddress = "08:bf:b8:01:ff:f0"; Address = "192.168.1.100"; } # box (pracovna)

      { MACAddress = "02:00:00:00:01:08"; Address = "192.168.1.108"; } # reserved: Dahua factory default

      # Static in the unit's own web UI, never requested; the lease only keeps
      # the pool from handing .119 to somebody else and breaking Modbus from HA.
      { MACAddress = "00:12:13:16:80:02"; Address = "192.168.1.119"; } # rekuperacia (Komfovent C6)
    ];
  };
}
