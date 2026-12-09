{ config, ... }:

let
  certDir = config.security.acme.certs."elias.sx".directory;
  port = 8222;
in
{
  # ADMIN_TOKEN=<argon2 PHC hash from `vaultwarden hash`>
  age.secrets.vaultwarden-env.file = ../../secrets/vaultwarden-env.age;

  services.vaultwarden = {
    enable = true;
    domain = "vault.elias.sx";
    environmentFile = config.age.secrets.vaultwarden-env.path;

    # Consistent sqlite .backup for restic; a plain copy of the live DB can be torn.
    backupDir = "/var/backup/vaultwarden";

    config = {
      # Loopback only: the only way in is Caddy's vhost below.
      ROCKET_ADDRESS = "127.0.0.1";
      ROCKET_PORT = port;
      IP_HEADER = "X-Forwarded-For";

      # Family accounts come from invites (admin page or the organization).
      SIGNUPS_ALLOWED = false;

      # Through the local postfix relay (services/postfix.nix), which does TLS to Gmail.
      SMTP_HOST = "127.0.0.1";
      SMTP_PORT = 25;
      SMTP_SECURITY = "off";
      SMTP_FROM = "vault@elias.sx";
      SMTP_FROM_NAME = "Vaultwarden";
    };
  };

  services.caddy.virtualHosts."vault.elias.sx".extraConfig = ''
    tls ${certDir}/fullchain.pem ${certDir}/key.pem

    # Plus box (static lease), which is on another tailnet and pins this name to the LAN IP.
    @denied not remote_ip 100.64.0.0/10 192.168.1.100
    abort @denied

    reverse_proxy http://127.0.0.1:${toString port}
  '';
}
