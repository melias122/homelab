# homelab

## Secrets

Managed with [agenix](https://github.com/ryantm/agenix). Encrypted `secrets/*.age` files live in
the repo; per-secret recipients (machine SSH host keys + personal keys) are declared in
[secrets/secrets.nix](secrets/secrets.nix). Each machine decrypts its secrets at activation with
`/etc/ssh/ssh_host_ed25519_key` into `/run/agenix/` (tmpfs), where services read them via
`config.age.secrets.<name>.path`.

Edit an existing secret (opens $EDITOR):

    make edit-secret name=cf-dns-api-token

Secrets used only from the laptop (Shelly/ESPHome scripts, Wi-Fi PSKs, Firefly rules) are not in
this repo: they live in `private/`, a gitignored nested repo with its own manifest, edited with
`make edit-secret name=private/<name>`.

Add a new secret:

1. add an entry with recipients to `secrets/secrets.nix`
2. `make edit-secret name=<name>` and fill in the content
3. reference it in nix: `age.secrets.<name>.file = ../../secrets/<name>.age;`
   and use `config.age.secrets.<name>.path`

After adding a machine or key to `secrets.nix`, re-encrypt everything:

    make rekey-secrets

Plain age (no agenix CLI) works too:

    age -d -i ~/.ssh/id_ed25519 secrets/<name>.age            # read

## Box backup

[Box](machines/box/backup.nix) runs Restic daily, catching up missed runs at boot.
The [server](machines/server/box-backup.nix) confines its SFTP account to
`/backup/restic-box`. The repository in `repo/` keeps 14 daily and 4 weekly
snapshots on the backup disk only. Box can prune its own snapshots.

Deploy the server first, then switch box. The first run initializes the repository.

    make deploy-server
    make flake-switch-box
    sudo systemctl start restic-backups-box
    restic-box snapshots

Restore into a private staging directory and copy back only what you need.

    dest=$(mktemp -d)
    restic-box restore latest --target "$dest" --verify
    echo "$dest"

Home files are under `home/<user>/`. With T3 stopped, copy each
`run/restic-backups-box/<app>/statev2.sqlite` into a clean
`~/<app>/userdata/` alongside its restored attachments. Avoid mixing a restored
database with old WAL files.

After losing box, use the other personal SSH key to rekey the two
`restic-box-*.age` files for the replacement host in `secrets/hosts.nix`.
Keep the original repository password and SFTP key.
