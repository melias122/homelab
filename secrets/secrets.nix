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
  "mqtt-ha.age".publicKeys = users ++ [ server ];
  "mqtt-frigate.age".publicKeys = users ++ [ server ];
  "mqtt-pai.age".publicKeys = users ++ [ server ];
  "vaultwarden-env.age".publicKeys = users ++ [ server ];
  "postfix-sasl.age".publicKeys = users ++ [ server router router-home ];
  "pppd-telekom.age".publicKeys = users ++ [ router ];
  "pppd-telekom-home.age".publicKeys = users ++ [ router-home ];
}
