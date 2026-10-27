{ config, lib, pkgs, ... }:

let
  importer = config.services.firefly-iii-data-importer;
  importDir = "${importer.dataDir}/import";
in
{
  age.secrets.firefly-app-key = {
    file = ../../secrets/firefly-app-key.age;
    owner = "firefly-iii";
  };

  age.secrets.firefly-importer-token = {
    file = ../../secrets/firefly-importer-token.age;
    owner = importer.user;
  };

  age.secrets.bank-mail-imap = {
    file = ../../secrets/bank-mail-imap.age;
    owner = importer.user;
  };

  age.secrets.bank-mail-user = {
    file = ../../secrets/bank-mail-user.age;
    owner = importer.user;
  };

  age.secrets.tatra-pdf-password = {
    file = ../../secrets/tatra-pdf-password.age;
    owner = importer.user;
  };

  services.firefly-iii = {
    enable = true;
    enableNginx = true;
    virtualHost = "financie.elias.sx";
    settings = {
      APP_ENV = "production";
      APP_KEY_FILE = config.age.secrets.firefly-app-key.path;
      SITE_OWNER = "martin@elias.sx";
      TZ = "Europe/Bratislava";
      DEFAULT_LANGUAGE = "sk_SK";
      DEFAULT_LOCALE = "sk_SK";

      # Behind caddy -> nginx; without it Laravel sees plain http and login redirects to http://.
      TRUSTED_PROXIES = "**";
    };
  };

  services.firefly-iii-data-importer = {
    enable = true;
    enableNginx = true;
    virtualHost = "financie-import.elias.sx";
    settings = {
      # Straight to nginx, not back through caddy's remote_ip filter.
      FIREFLY_III_URL = "http://100.98.141.25:54444";
      VANITY_URL = "https://financie.elias.sx";
      TZ = "Europe/Bratislava";
      TRUSTED_PROXIES = "**";

      FIREFLY_III_ACCESS_TOKEN_FILE = config.age.secrets.firefly-importer-token.path;
      IMPORT_DIR_ALLOWLIST = importDir;
      # The default debug level writes every raw bank transaction into the journal and storage/logs.
      LOG_LEVEL = "info";
    };
  };

  systemd.tmpfiles.settings."10-firefly-iii-data-importer".${importDir}.d = {
    inherit (importer) user group;
    mode = "0700";
  };

  # Daily PDF statements mailed to a Gmail inbox (arrive ~02:00 for the day before).
  # A statement that doesn't balance or doesn't continue the Firefly balance fails the unit
  # -> SystemdUnitFailed alert; its mail stays unlabelled and is retried on the next run.
  systemd.services.firefly-iii-import-tatra = {
    after = [ "tailscaled.service" "network-online.target" "firefly-iii-data-importer-setup.service" ];
    wants = [ "tailscaled.service" "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      User = importer.user;
      Group = importer.group;
      ExecStart = lib.escapeShellArgs [
        "${pkgs.python3.withPackages (p: [ p.pdfplumber ])}/bin/python3" "${./tatra-statements.py}"
        "--imap-user-file" config.age.secrets.bank-mail-user.path
        "--imap-password-file" config.age.secrets.bank-mail-imap.path
        "--pdf-password-file" config.age.secrets.tatra-pdf-password.path
        "--firefly-url" importer.settings.FIREFLY_III_URL
        "--token-file" config.age.secrets.firefly-importer-token.path
        "--import-dir" importDir
        "--importer-config" "${./importer-csv.json}"
        "--artisan" (lib.getExe importer.package.phpPackage) "${importer.package}/artisan"
      ];
    };
  };

  systemd.timers.firefly-iii-import-tatra = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "07:00";
      Persistent = true;
    };
  };

  # Without it Firefly warns it cannot format amounts in sk_SK (only en_US is built by default).
  i18n.extraLocales = [ "sk_SK.UTF-8/UTF-8" ];

  # Explicit listens: a vhost without one binds 0.0.0.0:80, and there is no firewall.
  services.nginx.virtualHosts = {
    ${config.services.firefly-iii.virtualHost} = {
      listen = [{ addr = "100.98.141.25"; port = 54444; }];
      locations."~ \\.php$".extraConfig = "fastcgi_read_timeout 300s;";
    };
    ${config.services.firefly-iii-data-importer.virtualHost}.listen = [{ addr = "100.98.141.25"; port = 54445; }];
  };

  # Finishing an import batch runs all ~60 category rules and takes longer than PHP's default 30 s,
  # which failed every daily import on its last request. nginx (above) and the importer wait as long.
  # memory_limit: tag searches and tag pages exceed the default 128M since the 2021–2024 history import.
  services.phpfpm.pools.firefly-iii.phpOptions = {
    max_execution_time = 300;
    memory_limit = "512M";
  };
  services.firefly-iii-data-importer.settings.CONNECTION_TIMEOUT = 300;
}
