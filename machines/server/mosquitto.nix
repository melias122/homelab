{ config, ... }:

{
  age.secrets = {
    mqtt-ha.file = ../../secrets/mqtt-ha.age;
    mqtt-frigate.file = ../../secrets/mqtt-frigate.age;
    mqtt-pai.file = ../../secrets/mqtt-pai.age;
  };

  # The HA frigate integration requires MQTT for events (streams go over go2rtc), and
  # PAI takes alarm commands from here without a code: tailnet-guard.nix covers the LAN,
  # the accounts cover the rest of the tailnet.
  services.mosquitto = {
    enable = true;
    listeners = [
      {
        address = "100.98.141.25";
        port = 1883;
        settings.allow_anonymous = false;
        users = {
          ha = {
            passwordFile = config.age.secrets.mqtt-ha.path;
            acl = [ "readwrite #" ];
          };
          frigate = {
            passwordFile = config.age.secrets.mqtt-frigate.path;
            acl = [ "readwrite frigate/#" ];
          };
          pai = {
            passwordFile = config.age.secrets.mqtt-pai.path;
            acl = [ "readwrite paradox/#" "readwrite homeassistant/#" ];
          };
        };
      }
    ];
  };

  # The tailscale IP must exist before the listener can bind (boot).
  systemd.services.mosquitto = {
    after = [ "tailscaled.service" ];
    wants = [ "tailscaled.service" ];
    serviceConfig.RestartSec = "5s";
  };
}
