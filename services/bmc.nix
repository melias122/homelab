{ config, lib, pkgs, ... }:

# BMC only on its dedicated IPMI port (unplugged by default, a laptop is cabled in when
# needed). Re-asserted at boot: a BMC factory reset means failover + DHCP, i.e. back on eno1/LAN.
let
  cfg = config.bmc;
in
{
  options.bmc.address = lib.mkOption {
    type = lib.types.str;
    description = "Static BMC address in 192.168.99.0/24 (direct laptop cable, no gateway).";
  };

  config = {
    boot.kernelModules = [ "ipmi_si" "ipmi_devintf" ];

    systemd.services.bmc = {
      description = "BMC on dedicated port with static address";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-modules-load.service" ];
      path = [ pkgs.ipmitool pkgs.gawk ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        reset=
        # Supermicro LAN interface: 00 dedicated, 01 shared, 02 failover.
        if [ "$(ipmitool raw 0x30 0x70 0x0c 0 | tr -d ' ')" != 00 ]; then
          echo "lan mode -> dedicated"
          ipmitool raw 0x30 0x70 0x0c 1 0
          reset=1
        fi

        lan=$(ipmitool lan print 1)
        get() { awk -F' *: ' -v k="$1" '$1 == k { sub(/ +$/, "", $2); print $2; exit }' <<<"$lan"; }
        put() { echo "$1: '$(get "$1")' -> '$2'"; shift 2; ipmitool lan set 1 "$@"; }

        [ "$(get 'IP Address Source')" = 'Static Address' ] || put 'IP Address Source' 'Static Address' ipsrc static
        [ "$(get 'IP Address')" = ${cfg.address} ] || put 'IP Address' ${cfg.address} ipaddr ${cfg.address}
        [ "$(get 'Subnet Mask')" = 255.255.255.0 ] || put 'Subnet Mask' 255.255.255.0 netmask 255.255.255.0
        [ "$(get 'Default Gateway IP')" = 0.0.0.0 ] || put 'Default Gateway IP' 0.0.0.0 defgw ipaddr 0.0.0.0
        [ "$(get '802.1q VLAN ID')" = Disabled ] || put '802.1q VLAN ID' Disabled vlan id off

        # Last: the BMC answers EBUSY for ~40 s afterwards.
        if [ -n "$reset" ]; then ipmitool mc reset cold; fi
      '';
    };
  };
}
