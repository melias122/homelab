#!/usr/bin/env bash
# Uploads the wall-button scripts to the blinds Shellys, creating script slots
# on first deploy. Inputs are set to switch type (move while held). Per device:
#   hybrid    zaluzia-doraz.js, inputs stay in native switch mode
#   detached  zaluzia-detached.js + zaluzia-strazca.js (watchdog)
# Pass "ip mode" pairs to override the list (e.g. before the leases apply).
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
. "$REPO/shelly/rpc.sh"

DEVICES=(
  "192.168.1.71 detached" # zaluzia-pracovna
  "192.168.1.72 hybrid"   # zaluzia-obyvacka-hsportal
  "192.168.1.73 hybrid"   # zaluzia-obyvacka-fix
  "192.168.1.74 hybrid"   # zaluzia-detska-prizemie-fix
  "192.168.1.75 hybrid"   # zaluzia-detska-prizemie-zahrada
  "192.168.1.76 hybrid"   # zaluzia-chodba-poschodie-fix
  "192.168.1.79 hybrid"   # zaluzia-chodba-poschodie-balkon
)
[ $# -gt 0 ] && DEVICES=("$@")

PASS=$(cd "$REPO/secrets" && nix run github:ryantm/agenix/0.15.0 -- -d shelly-auth.age -i ~/.ssh/id_ed25519 2>/dev/null)
[ -n "$PASS" ] || { echo "failed to decrypt secrets/shelly-auth.age" >&2; exit 1; }

# shelly_rpc inside $(...) runs in a subshell and loses the nonce count, so
# every call here gets a fresh nonce.
call() {
  shelly_auth "$1" "$PASS"
  shelly_rpc "$1" "$2"
}

script_id() { # ip name -> id or empty
  call "$1" '{"id":0,"method":"Script.List"}' |
    python3 -c "import json,sys; print(next((s['id'] for s in json.load(sys.stdin)['result']['scripts'] if s['name']=='$2'), ''))"
}

set_in_mode() { # ip mode
  call "$1" "{\"id\":0,\"method\":\"Cover.SetConfig\",\"params\":{\"id\":0,\"config\":{\"in_mode\":\"$2\"}}}" >/dev/null
}

upload() { # ip name
  local ip=$1 name=$2 sid
  sid=$(script_id "$ip" "$name")
  if [ -z "$sid" ]; then
    sid=$(call "$ip" "{\"id\":0,\"method\":\"Script.Create\",\"params\":{\"name\":\"$name\"}}" |
      python3 -c "import json,sys; print(json.load(sys.stdin)['result']['id'])")
  fi
  shelly_auth "$ip" "$PASS"
  SRC="$REPO/shelly/$name.js" SCRIPT_ID="$sid" python3 - <<'EOF' |
import json, os

code = open(os.environ["SRC"]).read()
sid = int(os.environ["SCRIPT_ID"])

def rpc(method, params):
    print(json.dumps({"id": 0, "method": method, "params": params}))

rpc("Script.Stop", {"id": sid})
CHUNK = 900
for n in range(0, len(code), CHUNK):
    rpc("Script.PutCode", {"id": sid, "code": code[n:n+CHUNK], "append": n > 0})
rpc("Script.SetConfig", {"id": sid, "config": {"enable": True}})
rpc("Script.Start", {"id": sid})
rpc("Script.GetStatus", {"id": sid})
EOF
  while IFS= read -r payload; do
    shelly_rpc "$ip" "$payload"
    echo
  done | grep -E '"running"|error' | sed "s/^/$name: /" || true
}

remove() { # ip name
  local sid
  sid=$(script_id "$1" "$2")
  [ -z "$sid" ] && return
  call "$1" "{\"id\":0,\"method\":\"Script.Stop\",\"params\":{\"id\":$sid}}" >/dev/null
  call "$1" "{\"id\":0,\"method\":\"Script.Delete\",\"params\":{\"id\":$sid}}" >/dev/null
  echo "removed $2"
}

for entry in "${DEVICES[@]}"; do
  read -r ip mode <<<"$entry"
  echo "== $ip $mode"
  # Native buttons while scripts are being replaced; detached comes back once
  # zaluzia-detached.js starts.
  set_in_mode "$ip" dual
  for i in 0 1; do
    call "$ip" "{\"id\":0,\"method\":\"Input.SetConfig\",\"params\":{\"id\":$i,\"config\":{\"type\":\"switch\"}}}" >/dev/null
  done
  case "$mode" in
    hybrid)
      remove "$ip" zaluzia-detached
      remove "$ip" zaluzia-strazca
      upload "$ip" zaluzia-doraz
      ;;
    detached)
      remove "$ip" zaluzia-doraz
      upload "$ip" zaluzia-strazca
      upload "$ip" zaluzia-detached
      ;;
    *) echo "unknown mode $mode" >&2; exit 1 ;;
  esac
  sleep 1
  call "$ip" '{"id":0,"method":"Cover.GetConfig","params":{"id":0}}' |
    python3 -c "import json,sys; print('in_mode', json.load(sys.stdin)['result']['in_mode'])"
done
