{ pkgs, ... }:

let
  jail = "/backup/restic-box";
in
{
  users.groups.restic-box = { };
  users.users.restic-box = {
    isSystemUser = true;
    group = "restic-box";
    home = "/";
    openssh.authorizedKeys.keyFiles = [ ../../secrets/restic-box-ssh.pub ];
  };

  services.openssh.extraConfig = ''
    Match User restic-box
      ChrootDirectory ${jail}
      ForceCommand internal-sftp -d /repo
      DisableForwarding yes
      PermitTTY no
    Match all
  '';

  # Never create the repository on the root SSD if the backup pool failed to import.
  systemd.services.restic-box-directory = {
    wantedBy = [ "multi-user.target" ];
    after = [ "zfs-mount.service" ];
    unitConfig.ConditionPathIsMountPoint = "/backup";
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
    script = ''
      ${pkgs.coreutils}/bin/install -d -m 0755 -o root -g root ${jail}
      ${pkgs.coreutils}/bin/install -d -m 0700 -o restic-box -g restic-box ${jail}/repo
    '';
  };
}
