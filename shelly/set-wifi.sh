#!/usr/bin/env bash
# Moves Shellys to the 2.4 GHz IoT SSID TON618. "wifi" is sta1 only during the
# switch: AP mode is off, so a bad PSK without it means a factory reset. Cleared
# once on TON618, as a device on sta1 doesn't move back when TON618 returns.
#
# Usage: shelly/set-wifi.sh <ip>...  (one device first, then the rest)
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
. "$REPO/shelly/rpc.sh"

dec() { (cd "$REPO/private" && nix run github:ryantm/agenix/0.15.0 -- -d "$1" -i ~/.ssh/id_ed25519 2>/dev/null); }
PASS=$(dec shelly-auth.age)
TON=$(dec wifi-ton618.age)
MAIN=$(dec wifi-main.age)
[ -n "$PASS" ] && [ -n "$TON" ] && [ -n "$MAIN" ] || { echo "failed to decrypt private/ secrets" >&2; exit 1; }

# Via env, not argv: keeps the PSKs out of the process list.
body=$(TON="$TON" MAIN="$MAIN" jq -nc '{id:1, method:"WiFi.SetConfig", params:{config:{
  sta:  {ssid:"TON618", pass:env.TON,  enable:true},
  sta1: {ssid:"wifi",   pass:env.MAIN, enable:true}}}}')

for ip in "$@"; do
  shelly_auth "$ip" "$PASS"
  echo "$ip: $(shelly_rpc "$ip" "$body")"
  # Re-association takes a few seconds; the DHCP lease keeps the address.
  for _ in $(seq 12); do
    sleep 5
    shelly_auth "$ip" "$PASS"
    ssid=$(shelly_rpc "$ip" '{"id":2,"method":"WiFi.GetStatus"}' | jq -r '.result.ssid // empty' 2>/dev/null || true)
    [ "$ssid" = "TON618" ] && break
  done
  echo "$ip: now on ${ssid:-<no answer>}"
  [ "$ssid" = "TON618" ] || continue
  shelly_auth "$ip" "$PASS"
  shelly_rpc "$ip" '{"id":3,"method":"WiFi.SetConfig","params":{"config":{"sta1":{"ssid":null,"pass":null,"enable":false}}}}' >/dev/null
done
