# AGENTS.md

## Repo overview

NixOS configs for the homelab, deployed by rsync + `nixos-rebuild` from the Makefile (no
flakes for the remote machines, no deploy tool). `README.md` covers secrets; this file covers
layout, workflow and the things that aren't obvious from a single file.

```
machines/<host>/   per-host configuration.nix + host-specific service modules
roles/common.nix   imported by every host: agenix, users/root SSH keys, timezone,
                   base packages, nix GC, system.autoUpgrade (nixos-26.11)
services/          host-agnostic modules (openssh, tailscale, node-exporter, postfix, …)
secrets/           agenix *.age + secrets.nix recipient manifest
private/           gitignored nested repo, remote only on the server (laptop-only private data)
shelly/            scripts running on Shelly devices, deployed with shelly/deploy.sh
users/, home/      melias122 desktop/home-manager bits (used by box / MacBook-Air)
```

### Hosts

| host | role | how it's deployed |
| --- | --- | --- |
| `server` | Xeon + ZFS: HA, Frigate, Nextcloud, UniFi, Caddy, restic, Prometheus/Grafana, Time Machine | `make deploy-server` (`switch`) |
| `router-home` | home site router: PPPoE (Telekom), networkd DHCP server, blocky, nftables | `make deploy-router-home` (`boot`) |
| `router` | second site router, same module set | `make deploy-router` (`boot`) |
| `box` | desktop, flake-based | `make flake-switch-box` locally |
| `MacBook-Air` | nix-darwin, flake-based | `make flake-switch-MacBook-Air` |
| `cloud` | config only, no Makefile target | — |

Both routers set `networking.hostName = "router"`; they are told apart by SSH target
(`root@router-home` vs `root@router`) and by their host keys in `secrets/secrets.nix`.
Router deploys use `nixos-rebuild boot`, so changes land on reboot, not immediately.

### Deploy workflow

`make deploy-<host>` lists what would change, asks, rsyncs the repo to `/etc/nixos` (`--delete`,
excluding `.git`, `flake*`, `*oddin*`, `*.tmp.md`), symlinks `machines/<host>/configuration.nix` into `/etc/nixos/`, then rebuilds
over SSH. Consequences worth remembering:

- Uncommitted changes deploy too — the working tree is the source of truth, not git.
- `make deploy-all` = server + both routers.
- Hosts also self-upgrade via `system.autoUpgrade`, so an unrelated channel bump can be the
  reason a build suddenly fails (e.g. the Caddy plugin vendor hash in `machines/server/caddy.nix`).
- `services/upgrade.nix` (server + routers): the nightly upgrade switches live unless
  kernel/systemd/pppd changed; those wait for the weekly reboot (`upgrade.rebootAt`). A
  generation that fails `upgrade.healthCheck` within 10 min of boot is rolled back, recorded
  in `/var/lib/upgrade/bad` and `nixos-upgrade` fails until the channel moves on.
- `make deploy-*` builds from the nixpkgs release the host already runs, so it only changes config;
  packages move with autoUpgrade. A manual `nixos-rebuild` without that `-I nixpkgs=` uses root's
  `nix-channel` checkout, which autoUpgrade never updates, and silently downgrades (Nextcloud
  then refuses and serves 503). Recovery: `systemctl start nixos-upgrade`.
- `switch-to-configuration` exit 4 = a unit failed, the switch still happened (`systemctl --failed`).
  "Half-switched" autoUpgrade (dozens of units inactive at the same second, slow systemd reexec):
  `systemd-run --wait --pipe /run/current-system/bin/switch-to-configuration switch`.
- A server deploy restarts unifi and php-fpm: SwitchTrunkFlapping on all ports at once is that,
  and long-running Firefly/HA API jobs die with 502 — don't overlap them.

### Networking

- Home LAN `192.168.1.0/24`, gateway `router-home` = `192.168.1.1`, DHCP pool `.100–.250`,
  static leases (switches, APs, cams, printer, Hue bridge `.60`, Shellys `.67–.79`,
  server `.45`) in `machines/router-home/dhcpd4.nix`. Second site is `192.168.2.0/24`.
- Home SSIDs by trust: Singularita = trusted (LAN, WPA3), TON618 = IoT (VLAN 20, 2.4 GHz, PMF
  off for ESP devices), Horizont = untrusted/temporary (regular visitors, short-lived devices;
  VLAN 40 `10.1.40.0/24`, internet only, client isolation, fixed password) — never merge it
  into the others.
- VLANs are `10.<site>.<vlan>.0/24` (alarm VLAN 30 predates it). IoT = VLAN 20 `10.1.20.0/24`:
  the TON618 SSID (Shellys, Gree, Tuya, doorbell, Tapo, …), Hue bridge (rack-24 port 21), pGDx
  (rack-24 22), Komfovent (rack-24 4), Waveshare (PoE switch 7). Cams = VLAN 50 `10.1.50.0/24`
  (PoE switch 1–4): NTP only to WAN, reachable from the LAN and the server, not from IoT; the
  Dahua `stream` user may only log in from `10.1.50.45` (another IP → Frigate RTSP 401).
  Devices keep their LAN host octet, leases come from the LAN list. The server sits on both
  directly (`10.1.20.45`, `10.1.50.45`, filtered by `iot-filter` in `machines/server/iot.nix`)
  so HA/Frigate ↔ devices doesn't go through the router. UniFi: per-client network override
  doesn't move Wi-Fi clients, the API can't disable a port, and a new network gets excluded on
  "custom" trunks (rack-24 port 24 to the router) — allow it there. After a VLAN change, devices
  that keep their old IP need a power cycle (PoE: `cmd/devmgr power-cycle`) or a cable replug.
- Tailnet `robin-shark.ts.net`; server = `100.98.141.25`. `firewall.enable = false` on server
  and routers. On the server, private services (HA, Grafana, Frigate, MQTT, exporters,
  nginx:54443) bind to the tailnet IP **and** rely on `machines/server/tailnet-guard.nix`: the
  bind alone is reachable from the LAN, Linux answers ARP for it on `eno1`. The guard drops
  tailnet destinations arriving on anything but `lo`, `tailscale0`, `podman0` — a second podman
  network has to be added there. Test from router-home with `curl --interface eno1` and count
  SYN-ACKs in `tcpdump`; a curl timeout proves nothing, the router's own `ts-input` drops replies.
- MQTT has accounts `ha`, `frigate`, `pai` (agenix `mqtt-*`), no anonymous access: PAI disarms the
  alarm without a code. A new client needs a user + ACL in `mosquitto.nix`.
- Caddy terminates TLS for `*.elias.sx` via the Cloudflare DNS plugin and reverse-proxies to
  `100.98.141.25`. `router-home/blocky.nix` adds split-DNS so LAN clients without Tailscale
  resolve those names to `192.168.1.45`.

### Conventions

- Nix files carry *why* comments (pins, workarounds, non-obvious bindings). Keep that style:
  when adding a pin, hash or workaround, say what breaks without it.
- Comments are terse and to the point — one line where one line does, no restating the code,
  no background essays. Prefer trimming a comment to padding it.
- Secrets are never plaintext in the repo. Add to `secrets/secrets.nix` → `make edit-secret
  name=<x>` → reference via `config.age.secrets.<x>.path` (decrypted to `/run/agenix`).
  Laptop-only secrets (Shelly, ESPHome, Wi-Fi, work) go to `private/` instead:
  `make edit-secret name=private/<x>`, recipients `users`.
- Home Assistant: UI/config-flow integrations live in `.storage` on the server (backed up by
  restic, not in git); only YAML-only bits go into `services.home-assistant.config`. New
  integrations usually just need an entry in `extraComponents`.
- Backups: `restic.local` → `/backup/restic` daily, `restic.b2` → Backblaze weekly. Both
  cover `/pool` + `statePaths` in `restic.nix` (state git can't restore, SSH host keys, tailscale);
  only Prometheus is local-only. Live SQLite DBs go in as `/var/backup` dumps. `sanoid` snapshots
  HA and Nextcloud hourly. Rebuilding the root disk: `docs/server-recovery.md`. `box` pushes a
  daily restic backup over its own SFTP account to `/backup/restic-box` (not in B2), restore in
  `README.md`; `~/code` is deliberately left out.
- Repo and dashboard text describe what is applied (offsets, pins, workarounds), never
  "checked, nothing to change" results.
- The repo is public: no personal data (finance, people, phone MACs, home coordinates).
  That includes comments, examples, regexes and commit messages: use placeholders
  (`<CITY>`, `<IBAN>`), never values from real data. Private specifics go to private
  notes, not into this file.

## Operating notes

Prefer the `ops` subagent (Sonnet, `.claude/agents/ops.md`) for checks with a clear goal,
watching scripts/jobs and other routine ops work (Prometheus queries, journal/`systemctl`
checks, read-only API probes).

### Access

- Claude's shell on the Mac has no macOS "Local Network" permission: only the gateway
  `192.168.1.1` and tailnet IPs are reachable. Never conclude a LAN host is down from a local
  ping — probe from `ssh root@router-home` or `ssh root@server`.
- `ssh root@router` (second site) is Tailscale SSH in check mode: it prints a login link only
  the user can approve.
- Switches: `ssh -J root@100.98.141.25 melias122@192.168.1.{2,3}` (`.2` = US24PRO2, `.3` =
  USPM16P PoE). BusyBox, logs in UTC; `mca-dump` gives per-port link-down counters, STP, MACs.
  `.2` changed its host key in 08/2026 — verify `SHA256:L8zJ…` with a scratch `UserKnownHostsFile`.
- Server has no python3 in PATH (jq yes): use `nix-shell -p …`. HA's python: `/root/hapy`;
  `/root/hapy /root/ws.py '<json>'…` runs HA websocket commands with the owner token in
  `/run/agenix/hass-prometheus-token` (the token never leaves the server). Prefer it over
  stop → edit `.storage` → start. Large `.storage` rewrites and API deletes get blocked by the
  auto-mode classifier — give the user a script to run instead.
- Never ask for or accept the user's passwords, cookies or tokens; they log in themselves
  (e.g. mastertherm.online in the browser pane).
- Long HTTP jobs from the Mac over the tailnet can hang half-open — run them on the server.
- agenix: non-TTY `agenix -e` ignores `EDITOR` and reads plaintext from stdin (pipe it in);
  `agenix -d` must run with cwd `secrets/` (or `private/`).
- Third site `router-ubytovna` (192.168.3.0/24) is an EdgeRouter X with EdgeOS, not in this
  repo: `ssh melias122@100.113.41.170` (tailnet), `sudo tailscale`, Tailscale persisted in
  `/config/tailscale` + a post-config.d hook. Always `commit-confirm` → `confirm` → `save`.
  BusyBox `timeout` needs `-t`; use python for port scans.

### Server

- Root SSD (single 128 GB, worn): write-heavy state goes to an `nvme/<x>` dataset with a
  `mountpoint=legacy` `fileSystems` entry (as journal, hass, unifi, cache, prometheus, firefly).
- ZFS: `pool` = 2× 4 TB mirror + NVMe special vdev (metadata, near-empty by design), `nvme` =
  NVMe mirror, `backup` = restic spinner, `frigate` = recordings only, not backed up. Don't
  suggest special-vdev rewrites, L2ARC, SLOG or RAM for ARC.
- `net.ipv4.ip_nonlocal_bind = 1` lets tailnet-bound services start before tailscale0.
- BMC (server, both routers): dedicated IPMI port, static `192.168.99.10/.11/.12`, no gateway,
  enforced at boot by `services/bmc.nix`; normally unplugged — cable a laptop (`192.168.99.2/24`)
  and `ipmitool -I lanplus -H …`. Power-restore policy `always-on` (`ipmitool chassis status`).
- Tailscale: never advertise home-LAN IPs from router-home — the server accepts routes and would
  reach its own LAN through the tailnet (broke UniFi adoption). Remote APs adopt via L3 inform
  through Caddy's `http://unifi.elias.sx` vhost.
- UniFi: sites `nr0fr55c` = home, `default` = second site, `zq31p3wr` = ubytovňa. API: cookie
  login (read-only `unpoller` user), take `_id` from the API, not mongosh; alerts live in
  `POST /v2/api/site/<site>/system-log/all`. "WiFi Impersonation" from ap-zahrada (2nd site) is
  harmless. Mongo = pinned 8.0 LTS binary; stay on LTS.
- "WAN" latency/loss alerts that hit everything at once can be the inter-switch LAG (DAC) —
  check the switch logs. Frigate "camera offline": check `frigate.capture` worker RSS (leaks
  after mass RTSP drops, container capped at 6g) and the PoE port; outdoor cams fail on
  RJ45 contact, reseat.
- Dahua cams ship with static `192.168.1.108`, DHCP off: configure one at a time.
  Gree klimas re-use their last IP at boot → after an outage, power-cycle the breaker.

### Home Assistant and devices

- Blinds: one `blinds` list in `home-assistant.nix` drives sunset/morning/manual-override.
  Manual override = `timer.<key>_manual`; a change with `context.parent_id` none is human.
- Away conditions use explicit `state: not_home` per person, never the `zone.home` count.
- Nix sorts automation `variables` keys alphabetically → variables that reference each other break.
- HA recorder: sqlite `/var/lib/hass/home-assistant_v2.db`; `core.restore_state` and traces
  are only flushed on shutdown.
- Shelly: `shelly/rpc.sh` (digest auth built by hand — `curl --digest` fails; run under bash,
  not zsh). Cloud is off on all Shellys. A move with no HA context and empty local schedules =
  a Shelly-app scene. Gen3 fw 2.0.0 locked out HA with auth throttling → keep ≥ 2.0.1.
- Critical paths (pracovňa light button, Hue) use reserved IPs, not DNS; HA is not in the path.
- New BLE sensors: confirm BTHome discovery; the scanner runs on Shelly `.75` (`ble_scanner_mode`).
- `ezviz_hp7` carries local patches (relogin, alarm-newer, analyzeduration, reauth): dry-run them on
  every pin bump, drop when upstream merges them. Unlock dead + "No authentication token
  available" in the log → restart HA. The stored session can expire across a restart and the
  cloud then wants MFA: the user re-authenticates in HA with the mailed code.
  Doorbell firmware can't be downgraded — don't update it blindly.
- Alarm (PAI, `podman-paradox`): its ESP stays on VLAN 30 with no gateway — never move it to the
  LAN. After work on the panel box check `binary_sensor.senzor_technicka_sabotaz` is off.
  New installer code → `make edit-secret` + deploy + `systemctl restart podman-paradox`.
- EcoWater (`ecowater_cloud`): pick region `us` in the config flow.
- Komfovent C6 (`.119`): HA is the only Modbus client — don't add a second one.
- Mastertherm pGDx (`.86:502`, no auth, read-only — writes revert): `A_n` → PDU `n+1` (×10),
  `D_n` → `501+n`, `I_n` → `997+n`; values refresh every 20 s. Labels in
  `machines/server/mastertherm-registers.md`; well circuit (AQ26I min flow, siphon, flow proxy)
  in `docs/master-therm.md`. Probe from the server with `mbpoll`. Settings
  change only on the pGDx/cloud. The ubytovňa heat pump uses the same metric names → filter
  `job="mastertherm"` in ad-hoc PromQL. A one-sample `aux_heater_2` (D7) at a DHW start is a
  known heater pulse, not bivalent operation.
- Deye inverter: Modbus via Waveshare `.88:502`, slave 1, FC03 (grid power + = import); the
  logger `.87` has no local Modbus. Keep TOU slot SOC above Batt Low, else it hunts at the floor.
  Pack SOH/cycles (≥ 0x2710) are not readable over RS485.
- TÚV circulation: the schedule lives on the Shelly (`shelly/cerpadlo-tuv-schedule.sh`) plus a
  stop script (`shelly/cerpadlo-tuv-stop.js`); HA cuts runs when nobody is home and starts
  one on the first arrival after both people were away for 30 min.

### Decided — don't re-propose

TÚV circulation windows or motion-triggered runs (comfort wins), spot tariff / battery
arbitrage, a second battery, router as a VM on the server, swapping rack switches, DIY fans on
the Deye, a wired WC room probe for the heat pump (control stays on the pGDx).

## Naming Conventions — Home Assistant

### Entity ID pattern

```
type_room_qualifier
```

Examples:

```
svetlo_obyvacka_strop
svetlo_obyvacka_lampa_gauc
zaluzia_spalna_vychod
senzor_kupelna_vlhkost
zasuvka_kuchyna_pracka
```

### Rules

- Language: Slovak names, no diacritics in entity IDs (`spalna`, `kupelna`). Diacritics only in friendly names.
- Entity IDs are never renamed once created (renaming breaks automations and history). Friendly names can change anytime.
- Friendly name = what the UI and voice assistant use (e.g. "Stropné svetlo"). Doesn't need to include the room.
- Qualifier = function or location, never hardware. ✅ `zaluzia_obyvacka_terasa` ❌ `zaluzia_shelly2pm_3`
- For multiple identical devices in a room, use cardinal directions or landmarks (`vychod`, `okno`, `dvere`), not numbers.
- Name devices at install time (Shelly web UI, Hue app) — HA inherits those names.
- Multi-channel devices: name each channel separately (`svetlo_kuchyna_linka`, `svetlo_kuchyna_strop`).

### Areas / Floors / Labels

- Assign every device to an Area (room) and a Floor.
- Properties like "outdoor", "critical", "christmas" belong in Labels, not in entity names.
- Target automations at areas instead of listing entities wherever possible.

### Helpers and automations

Automation pattern: `what_when/why`

```
input_boolean.rezim_dovolenka
input_boolean.hoste_doma
automation.zaluzie_tienenie_juh_leto
automation.zavlaha_preskocit_pri_dazdi
automation.pracka_notifikacia_dopranie
```
