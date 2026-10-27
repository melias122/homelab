# Recipient manifest for the agenix CLI (not imported by NixOS).
let
  martin = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIND17TDL2rPoWedCiuSq2dklxRkvtDufAWo5U/ZCRCtD";
  martin-mac = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDwuhSIOGM2vy0OFOku+itsEMqDW0a93MQNg4cjGncub";
  users = [ martin martin-mac ];

  server = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILRmr8J+XfTK/i8PbX5dmU7qkld5WlIshbqPj7jVuROO";
  router = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEYNmUYSnXw65WNWeV3jD5FQG6Gy/kJaREgCRmzd2ER8";
  router-home = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGWnzFE073jXShRM9Z1DSltsGkTxLgcwisSTxKw2ZjBZ";
in
{
  "restic-password.age".publicKeys = users ++ [ server ];
  "restic-b2-env.age".publicKeys = users ++ [ server ];
  "cf-dns-api-token.age".publicKeys = users ++ [ server ];
  "frigate-env.age".publicKeys = users ++ [ server ];
  "grafana-secret-key.age".publicKeys = users ++ [ server ];
  "hc-ping-url.age".publicKeys = users ++ [ server ];
  "unpoller-pass.age".publicKeys = users ++ [ server ];
  "hass-prometheus-token.age".publicKeys = users ++ [ server ];
  "firefly-app-key.age".publicKeys = users ++ [ server ];
  "firefly-importer-token.age".publicKeys = users ++ [ server ];
  "bank-mail-imap.age".publicKeys = users ++ [ server ];
  "bank-mail-user.age".publicKeys = users ++ [ server ];
  "tatra-pdf-password.age".publicKeys = users ++ [ server ];
  "paradox-password.age".publicKeys = users ++ [ server ];
  "hass-secrets.age".publicKeys = users ++ [ server ];
  "postfix-sasl.age".publicKeys = users ++ [ server router router-home ];
  "pppd-telekom.age".publicKeys = users ++ [ router ];
  "pppd-telekom-home.age".publicKeys = users ++ [ router-home ];

  # Used only from the laptop by shelly/deploy.sh.
  "hue-shelly-key.age".publicKeys = users;

  # Used only from the laptop by shelly/*.sh; HA keeps its own copy in .storage.
  "shelly-auth.age".publicKeys = users;

  # Home WiFi PSKs, used only from the laptop by shelly/set-wifi.sh.
  "wifi-ton618.age".publicKeys = users;
  "wifi-main.age".publicKeys = users;

  # Used only from the laptop by esphome/run.sh (secrets.yaml for the ESPHome configs).
  "esphome-secrets.age".publicKeys = users;

  # Work credentials, not used by any machine.
  "work-aws-config.age".publicKeys = users;
  "work-aws-credentials.age".publicKeys = users;
  "work-aws-ssh-user.age".publicKeys = users;
  "work-id-rsa.age".publicKeys = users;
  "work-id-rsa.pub.age".publicKeys = users;
}
