# Server: replacing the root SSD

Not rehearsed end to end. Restoring HA, Vaultwarden and Nextcloud databases from B2 was tested
on 2026-12-22 (`PRAGMA integrity_check` ok); the Nextcloud files were not.

The root disk is a single SATA SSD: ext4 + 8 GB swap, BIOS boot, GRUB in the MBR. The ZFS pools
(`pool`, `nvme`, `backup`, `frigate`) are on other disks and survive it. HA, UniFi, Firefly,
Vaultwarden, containers, Prometheus and the journal live on `nvme`.

Lost with it, restored from restic: SSH host keys (agenix decrypts with them), `/var/lib/tailscale`,
`/var/lib/samba`, `/var/lib/caddy`, `/var/backup`. ACME certificates are issued again. Grafana's
own DB is not backed up, dashboards come from git.

## Needed

- NixOS installer USB of the same release, booted in BIOS mode.
- This repo and an SSH key listed as `users` in `secrets/secrets.nix` (box or the Mac): it decrypts
  `restic-password` and `restic-b2-env` without the server.

## Steps

1. Partition the new disk (MBR): root + 8 GB swap. Reuse the UUIDs so `hardware-configuration.nix`
   stays valid:
   ```sh
   mkfs.ext4 -U 33635f22-a983-4437-8cba-6f2de2cda884 /dev/<disk>1
   mkswap -U 89743755-9000-44b6-93b9-1e64e64dd99b /dev/<disk>2
   mount /dev/<disk>1 /mnt
   ```
2. Set `boot.loader.grub.device` in `machines/server/configuration.nix` to the new `by-id` path.
3. On the machine with the user key, from `secrets/`: decrypt the restic password with `agenix -d`
   and copy it to the installer's RAM (`/run/restic-password`).
4. Restore the host state. The local repo is faster, B2 (`restic-b2-env`) works without the disk:
   ```sh
   zpool import -N -o readonly=on -f backup && zfs mount backup && zfs mount backup/restic
   restic --no-lock -r /backup/restic -p /run/restic-password restore latest --host server --target /mnt \
     --include /etc/ssh --include /var/lib/tailscale --include /var/lib/samba \
     --include /var/lib/caddy --include /var/backup
   zpool export backup
   ```
5. Copy the repo to `/mnt/etc/nixos`, link `machines/server/configuration.nix` as
   `configuration.nix` (relative link) and run `nixos-install --no-root-passwd`.
6. Reboot. If a pool refuses to import as last used by another system: `zpool import -f <pool>`.
7. Check `systemctl --failed`, `zpool status`, `tailscale status`, `ls /run/agenix`, HA, the alarm
   entity and `systemctl start restic-backups-local`.

If the host keys can't be restored, put the new `ssh_host_ed25519_key.pub` into
`secrets/secrets.nix` as `server`, then `make rekey-secrets` and deploy again.

If `nvme` is lost too, also restore `/var/lib/{hass,firefly-iii,unifi/data/backup}` and copy the
dumps from `/var/backup` back: `hass/home-assistant_v2.db` → `/var/lib/hass/`, `vaultwarden/` →
`/var/lib/bitwarden_rs/`. The datasets come first, see `fileSystems` in `configuration.nix`.
