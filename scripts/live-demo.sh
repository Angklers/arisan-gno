#!/usr/bin/env bash
# Arisan Gno — LIVE demo on the Onyx testnet.
#
# Runs a full 3-member demo cycle (Alice/deployer, Bob, Carol; Bob misses
# round 2) against the Arisan realm deployed on Onyx, and writes a
# transcript to out/live-demo.log.
#
# Idempotent: re-running it reuses the deployed realm if present and
# creates a NEW circle each run.
#
# Prerequisites (one-time, done 30 Nov 2026):
#   - Gno v1.8.0 binaries: gno, gnoland, gnokey, gnoweb
#   - Deployer key "deployer" in ~/.gnome-tavern/onyx/gno-home, funded
#     with 50 GNOT from the agent faucet
#     (POST https://faucet-agent.onyx.testnets.gno.land/fund,
#     tx c96013b9d8784ee7a9ff7be754d01b90002573d83ebd45eac600953532b31a19)
#     Mnemonic in ~/.gnome-tavern/onyx/deployer-mnemonic.txt (chmod 600).
#   - scripts/onyx-relay.py (CONNECT relay) — gnokey's RPC client does a
#     raw net.Dial and never honours proxy env vars, and this VM only
#     reaches the internet via the egress proxy. The relay forwards
#     gnokey's TLS bytes through the proxy; /etc/hosts is bind-mounted
#     (in this script, same mount namespace as the gnokey calls) so the
#     TLS ServerName still matches the real RPC certificate.
#
# Usage: ./scripts/live-demo.sh
# The relay keeps running afterwards (nohup); stop it with:
#   pkill -f onyx-relay.py

set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"
LOG="$ROOT/out/live-demo.log"
mkdir -p "$ROOT/out"

export GNOROOT="${GNOROOT:-$HOME/.gno/src/gno}"
export PATH="$GNOROOT/gno.land/build:$HOME/go/bin:/usr/local/go/bin:$PATH"
export GOPATH="${GOPATH:-$HOME/go}"
export GOCACHE="${GOCACHE:-$HOME/.cache/go-build}"
export TMPDIR="${TMPDIR:-$HOME/.cache/tmp}"
export GNO_HOME="$HOME/.gnome-tavern/onyx/gno-home"
export ONYX_DIR="$HOME/.gnome-tavern/onyx"
PASS="demo"
CHAINID="onyx-1"
RPC="https://rpc.onyx.testnets.gno.land:18443"   # via scripts/onyx-relay.py
RPC_HOST="rpc.onyx.testnets.gno.land"
RELAY_PORT=18443
ALICE="g1mcnlh8epazfa2ryf76r8uv9an8a6exp5phl43a" # deployer (faucet-funded)
# NOTE: bob/carol addresses are NOT hardcoded: the keys are fresh random
# keys, so their addresses must be read back from the keybase. (The local
# demo hardcodes them because its keys were created deterministically;
# the first live run funded the hardcoded addresses, which no key holds,
# and the real bob/carol keys had 0 balance, so Join failed.)
keyaddr() { # keyaddr <name> — g1 address of a key in $GNO_HOME
  gnokey list --home "$GNO_HOME" 2>/dev/null \
    | grep -E "^[0-9]+\. $1 \(local\)" \
    | sed -E 's/.*addr: (g1[0-9a-z]+).*/\1/'
}
PKG="gno.land/r/$ALICE/arisan"
CONTRIB=1000000          # 1 GNOT per round, in ugnot
ROUND_NS=60000000000     # 60s round duration, as nanoseconds (gnokey quirk)
# Fees: Onyx gas-price floor is 1 ugnot / 1000 gas. We pay 10x floor.
# (Local demo paid 100x floor; escalate to that if a tx is rejected for
# low gas price.) Deploy locks ~3.1M ugnot storage deposit on top.
DEPLOY_FEE=600001ugnot
CALL_FEE=100001ugnot
SEND_FEE=20001ugnot

# Log to both stdout and out/live-demo.log
exec > >(tee "$LOG") 2>&1
ts() { date "+%Y-%m-%d %H:%M:%S %Z"; }
log() { echo "[$(ts)] $*"; }

# --- helpers ---------------------------------------------------------------
call() { # call <key> <func> [extra maketx flags...]
  local who="$1" func="$2"; shift 2
  printf '%s\n' "$PASS" | gnokey maketx call -pkgpath "$PKG" -func "$func" "$@" \
    -gas-fee "$CALL_FEE" -gas-wanted 10000000 -chainid "$CHAINID" \
    --remote "$RPC" --home "$GNO_HOME" --insecure-password-stdin "$who" 2>&1
}
qeval() { # qeval <expr> — read-only realm call, no gas, no password
  gnokey query "vm/qeval" -data "$1" --remote "$RPC" 2>&1 | grep -E "^data:" || true
}
balance() { # balance <addr> — ugnot as a plain integer
  gnokey query "bank/balances/$1" --remote "$RPC" 2>&1 \
    | grep -E "^data:" | tr -dc '0-9'
}
assert_eq() { # assert_eq <label> <got> <want>
  if [ "$2" = "$3" ]; then log "ASSERT OK   $1 = $2"; else
    log "ASSERT FAIL $1: got $2, want $3"; exit 1; fi
}

log "=== Arisan Gno LIVE demo (Onyx testnet) ==="
log "realm: $PKG"
log "chain: $CHAINID, rpc $RPC"

# --- 0. network path: relay + /etc/hosts bind ------------------------------
# The relay must be running AND this shell's mount namespace must map the
# RPC hostname to 127.0.0.1 (the hosts file itself is a read-only
# squashfs mount, so we bind-mount a copy over it — only visible inside
# this script's namespace, which is exactly where gnokey runs).
if ! (exec 3<>/dev/tcp/127.0.0.1/$RELAY_PORT) 2>/dev/null; then
  log "starting onyx relay on 127.0.0.1:$RELAY_PORT..."
  nohup python3 "$ROOT/scripts/onyx-relay.py" $RELAY_PORT "$RPC_HOST:443" \
    > "$ONYX_DIR/relay.log" 2>&1 &
  sleep 2
fi
if ! getent hosts "$RPC_HOST" | grep -q "^127\.0\.0\.1"; then
  cat /etc/hosts > /tmp/hosts.new && echo "127.0.0.1 $RPC_HOST" >> /tmp/hosts.new
  mount --bind /tmp/hosts.new /etc/hosts \
    || { log "FATAL: cannot bind-mount /etc/hosts (need root)"; exit 1; }
  log "bind-mounted /etc/hosts: $RPC_HOST -> 127.0.0.1 (relay)"
fi
# sanity: the chain must answer through the relay. --noproxy: this URL
# is the LOCAL relay port; sending it to the egress proxy would make the
# proxy dial the real host on port 18443, which does not exist.
H="$(curl -s -m 15 --noproxy '*' "$RPC/status" 2>/dev/null | grep -o '"latest_block_height": "[0-9]*"' | grep -o '[0-9]*' | head -1)"
[ -n "$H" ] && [ "$H" -ge 1 ] \
  || { log "FATAL: Onyx RPC not reachable via relay"; exit 1; }
log "Onyx RPC reachable, latest height $H"

# --- 1. keys ---------------------------------------------------------------
for k in bob carol; do
  if ! gnokey list --home "$GNO_HOME" 2>/dev/null | grep -q " $k "; then
    log "creating key $k..."
    printf '%s\n%s\n' "$PASS" "$PASS" \
      | gnokey add "$k" --home "$GNO_HOME" --insecure-password-stdin \
      > "$ONYX_DIR/$k-mnemonic.txt" 2>&1
    chmod 600 "$ONYX_DIR/$k-mnemonic.txt"
  fi
done
log "alice(deployer)=$ALICE"
BOB="$(keyaddr bob)"
CAROL="$(keyaddr carol)"
[ -n "$BOB" ] && [ -n "$CAROL" ] \
  || { log "FATAL: could not read bob/carol addresses from keybase"; exit 1; }
log "bob=$BOB"
log "carol=$CAROL"
BAL_A="$(balance "$ALICE")"
log "deployer balance: ${BAL_A:-?} ugnot"

# --- 2. fund bob/carol if low ----------------------------------------------
# 8 GNOT each: each needs 3 GNOT of contributions + ~0.5M ugnot of fees.
for addr in "$BOB" "$CAROL"; do
  bal="$(balance "$addr")"
  if [ "${bal:-0}" -lt 8000000 ]; then
    log "funding $addr (${bal:-?} ugnot) with 8 GNOT from deployer..."
    printf '%s\n' "$PASS" | gnokey maketx send -to "$addr" -send 8000000ugnot \
      -gas-fee "$SEND_FEE" -gas-wanted 2000000 -chainid "$CHAINID" \
      --remote "$RPC" --home "$GNO_HOME" --insecure-password-stdin deployer 2>&1 \
      | grep -E "OK!|TX HASH" | head -2
    bal="$(balance "$addr")"
    [ "${bal:-0}" -ge 8000000 ] || { log "FATAL: funding $addr failed (balance ${bal:-?})"; exit 1; }
    log "$addr balance after funding: $bal ugnot"
  else
    log "$addr balance: $bal ugnot (ok)"
  fi
done

# --- 3. deploy realm if needed ----------------------------------------------
if ! qeval "$PKG.CircleCount()" | grep -q "data:"; then
  log "deploying realm $PKG..."
  printf '%s\n' "$PASS" | gnokey maketx addpkg -pkgdir "$ROOT/r/arisan" -pkgpath "$PKG" \
    -gas-fee "$DEPLOY_FEE" -gas-wanted 60000000 -chainid "$CHAINID" \
    --remote "$RPC" --home "$GNO_HOME" --insecure-password-stdin deployer \
    > "$ROOT/out/live-deploy.out" 2>&1
  grep -E "OK!|TX HASH|PKGPATH|GAS USED|STORAGE FEE|TOTAL TX COST" "$ROOT/out/live-deploy.out"
  # the testnet enables a new package a few seconds after addpkg; retry qeval
  for i in $(seq 1 12); do
    qeval "$PKG.CircleCount()" | grep -q "data:" && break
    sleep 5
  done
  if ! qeval "$PKG.CircleCount()" | grep -q "data:"; then
    log "FATAL: realm deploy failed. Raw output:"
    cat "$ROOT/out/live-deploy.out"
    exit 1
  fi
  log "realm deployed (CircleCount: $(qeval "$PKG.CircleCount()"))"
else
  log "realm already deployed (CircleCount: $(qeval "$PKG.CircleCount()"))"
fi

# --- 4. demo cycle ----------------------------------------------------------
log "--- creating circle: 'Arisan Demo', contribution $CONTRIB ugnot (1 GNOT), 3 members, 60s rounds"
CIRCLE=""
for attempt in 1 2; do
  call deployer CreateCircle -args "Arisan Demo" -args "$CONTRIB" -args 3 -args "$ROUND_NS" \
    > /tmp/arisan-live-create.out 2>&1
  CIRCLE="$(grep -oE "^\([0-9]+ uint64\)" /tmp/arisan-live-create.out | head -1 \
    | sed -E 's/^\(([0-9]+) uint64\)$/\1/')"
  [ -n "$CIRCLE" ] && break
  log "CreateCircle attempt $attempt returned no id; retrying in 5s..."
  sleep 5
done
if [ -z "$CIRCLE" ]; then
  log "FATAL: CreateCircle failed. Raw output:"
  cat /tmp/arisan-live-create.out
  exit 1
fi
log "circle id: $CIRCLE"
log "alice is member #0 (creator) and receives the first pot"

log "--- joins: bob, carol (circle auto-starts at 3 members)"
call bob Join -args "$CIRCLE" | grep -E "OK!|Error" | head -2
call carol Join -args "$CIRCLE" | grep -E "OK!|Error" | head -2
log "status: $(qeval "$PKG.GetStatus($CIRCLE)")"

contribute() { # contribute <key> — 1 GNOT to the current round
  call "$1" Contribute -args "$CIRCLE" -send "${CONTRIB}ugnot" | grep -E "OK!|Error" | head -2
}
round_report() { # round_report <round>
  log "round $1 recipient: $(qeval "$PKG.GetRoundRecipient($CIRCLE, $1)")"
  log "round $1 payout:    $(qeval "$PKG.GetRoundPayout($CIRCLE, $1)") ugnot"
}

log "=== ROUND 1: everyone contributes ==="
contribute deployer; contribute bob; contribute carol
call deployer AdvanceRound -args "$CIRCLE" | grep -E "OK!|Error" | head -2
round_report 1
log "current round: $(qeval "$PKG.GetCurrentRound($CIRCLE)")"

log "=== ROUND 2: bob MISSES his contribution ==="
contribute deployer; contribute carol
log "(bob does not contribute this round)"
log "waiting 65s for the round-2 deadline so the missed turn can be skipped..."
sleep 65
call deployer AdvanceRound -args "$CIRCLE" | grep -E "OK!|Error" | head -2
round_report 2
log "bob missed rounds: $(qeval "$PKG.GetMissedRounds($CIRCLE, address(\"$BOB\"))")"
log "current round: $(qeval "$PKG.GetCurrentRound($CIRCLE)")"

log "=== ROUND 3: everyone contributes (final) ==="
contribute deployer; contribute bob; contribute carol
call carol AdvanceRound -args "$CIRCLE" | grep -E "OK!|Error" | head -2
round_report 3

# --- 5. final state ----------------------------------------------------------
STATUS="$(qeval "$PKG.GetStatus($CIRCLE)" | grep -oE '"[A-Za-z]+"' | tr -d '"')"
TOTAL="$(qeval "$PKG.GetTotalPaidOut($CIRCLE)" | grep -oE "[0-9]+" | head -1)"
RBAL="$(qeval "$PKG.RealmBalance()" | grep -oE "[0-9]+" | head -1)"
log "=== FINAL STATE (circle $CIRCLE) ==="
log "status:        $STATUS"
log "total paid out: $TOTAL ugnot (8 GNOT)"
log "realm balance:  $RBAL ugnot"
log "alice balance:  $(balance "$ALICE") ugnot"
log "bob balance:    $(balance "$BOB") ugnot"
log "carol balance:  $(balance "$CAROL") ugnot"
assert_eq "status" "$STATUS" "Finished"
assert_eq "total paid out (ugnot)" "$TOTAL" "8000000"
assert_eq "realm balance (ugnot)" "$RBAL" "0"

# --- 6. gnoweb render ---------------------------------------------------------
log "gnoweb: https://onyx.testnets.gno.land/r/$ALICE/arisan"
if curl -s -m 20 "https://onyx.testnets.gno.land/r/$ALICE/arisan" -o /tmp/arisan-live-render.html; then
  grep -oE "Arisan Demo|Finished" /tmp/arisan-live-render.html | sort | uniq -c \
    | while read -r n t; do log "  render contains: $t (x$n)"; done
fi

log "=== LIVE DEMO GREEN: circle $CIRCLE Finished, 8 GNOT paid out, realm balance 0 ==="
log "transcript: $LOG"
