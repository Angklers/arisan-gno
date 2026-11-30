#!/usr/bin/env bash
# Arisan Gno — local demo on a local gnoland node.
#
# Runs a full 3-member demo cycle (Alice/Bob/Carol, Bob misses round 2)
# against the Arisan realm deployed on a local dev chain, and writes a
# transcript to out/local-demo.log.
#
# Idempotent: re-running it starts the node if needed, deploys the realm
# if needed, and creates a NEW circle each run.
#
# Prerequisites (one-time):
#   - Gno v1.8.0 binaries built: gno, gnoland, gnokey, gnoweb
#     (see README.md "Toolchain")
#   - ~/.gnome-tavern/test1-mnemonic (chmod 600) containing the well-known
#     Gno local-dev test account seed (test1). This is a PUBLIC dev
#     mnemonic from the Gno repo/testdata — it only ever holds local
#     devnet funds and must NEVER be used on a real network.
#
# Usage: ./scripts/local-demo.sh
# Stop the node afterwards with: pkill -f "gnoland start"

set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"
LOG="$ROOT/out/local-demo.log"
mkdir -p "$ROOT/out"

export GNOROOT="${GNOROOT:-$HOME/.gno/src/gno}"
export PATH="$GNOROOT/gno.land/build:$HOME/go/bin:/usr/local/go/bin:$PATH"
export GOPATH="${GOPATH:-$HOME/go}"
export GOCACHE="${GOCACHE:-$HOME/.cache/go-build}"
export TMPDIR="${TMPDIR:-$HOME/.cache/tmp}"
export GNO_HOME="$HOME/.gnome-tavern/gno-home"
DATA_DIR="$HOME/.gnome-tavern/gnoland-data"
GENESIS_FILE="$HOME/.gnome-tavern/genesis.json"
# NOTE: -lazy generates the node validator key AND genesis.json as a pair.
# They must be created (and wiped) together: a fresh validator key with a
# stale genesis.json makes the node "not a validator" and the chain never
# produces blocks (stuck at height 0, txs fail with "cannot decode empty
# bytes"). The script therefore deletes a stale genesis.json whenever the
# data dir is missing.
MNEMONIC_FILE="$HOME/.gnome-tavern/test1-mnemonic"
PASS="demo"
CHAINID="dev"
RPC="127.0.0.1:26657"
ALICE="g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5" # test1 (genesis-funded)
BOB="g1yvprrafzyxv7c3mvd9jsr6rcu4gpcp6mqlcdv9"
CAROL="g1m698u7dmz02wmcpp3unevmpuzaj5yuq7amqqm9"
PKG="gno.land/r/$ALICE/arisan"
CONTRIB=1000000          # 1 GNOT per round, in ugnot
ROUND_NS=60000000000     # 60s round duration, as nanoseconds (gnokey quirk)

# Log to both stdout and out/local-demo.log
exec > >(tee "$LOG") 2>&1
ts() { date "+%Y-%m-%d %H:%M:%S %Z"; }
log() { echo "[$(ts)] $*"; }

# --- helpers ---------------------------------------------------------------
call() { # call <key> <func> [extra maketx flags...]
  local who="$1" func="$2"; shift 2
  printf '%s\n' "$PASS" | gnokey maketx call -pkgpath "$PKG" -func "$func" "$@" \
    -gas-fee 1000001ugnot -gas-wanted 10000000 -chainid "$CHAINID" \
    --home "$GNO_HOME" --insecure-password-stdin "$who" 2>&1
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

log "=== Arisan Gno local demo ==="
log "realm: $PKG"
log "chain: local gnoland ($CHAINID), rpc $RPC"

# --- 1. node ---------------------------------------------------------------
# Readiness = RPC responds AND height >= 1 (a node with a mismatched
# validator key answers RPC at height 0 forever and accepts no txs).
node_height() {
  curl -s -m 3 "http://$RPC/status" 2>/dev/null \
    | grep -o '"latest_block_height": "[0-9]*"' | grep -o '[0-9]*' | head -1
}
if ! curl -s -m 3 "http://$RPC/status" >/dev/null 2>&1; then
  log "starting local gnoland node (genesis replay takes ~1-2 min on first run)..."
  mkdir -p "$DATA_DIR"
  if [ ! -d "$DATA_DIR/db" ] && [ -f "$GENESIS_FILE" ]; then
    log "data dir is fresh but a stale genesis.json exists — removing it so -lazy regenerates a matching validator+genesis pair"
    rm -f "$GENESIS_FILE"
  fi
  (cd "$HOME/.gnome-tavern" && gnoland start -lazy -skip-genesis-sig-verification \
    -data-dir "$DATA_DIR" -genesis "$GENESIS_FILE" \
    > "$HOME/.gnome-tavern/gnoland.log" 2>&1 &)
  for i in $(seq 1 90); do
    curl -s -m 3 "http://$RPC/status" >/dev/null 2>&1 && break
    sleep 2
  done
fi
for i in $(seq 1 45); do
  H="$(node_height)"
  [ -n "$H" ] && [ "$H" -ge 1 ] && break
  sleep 2
done
H="$(node_height)"
[ -n "$H" ] && [ "$H" -ge 1 ] \
  || { log "FATAL: gnoland not producing blocks (height ${H:-?}); see $HOME/.gnome-tavern/gnoland.log — check for 'This node is not a validator'"; exit 1; }
log "node up at height $H"

# --- 2. keys ---------------------------------------------------------------
[ -f "$MNEMONIC_FILE" ] || { log "FATAL: missing $MNEMONIC_FILE (see header)"; exit 1; }
if ! gnokey list --home "$GNO_HOME" 2>/dev/null | grep -q "alice"; then
  log "recovering alice (test1) from mnemonic file..."
  printf '%s\n%s\n%s\n' "$(cat "$MNEMONIC_FILE")" "$PASS" "$PASS" \
    | gnokey add --recover alice --home "$GNO_HOME" --insecure-password-stdin >/dev/null 2>&1
fi
for k in bob carol; do
  if ! gnokey list --home "$GNO_HOME" 2>/dev/null | grep -q " $k "; then
    log "creating key $k..."
    printf '%s\n%s\n' "$PASS" "$PASS" \
      | gnokey add "$k" --home "$GNO_HOME" --insecure-password-stdin --nobackup >/dev/null 2>&1
  fi
done
log "alice=$ALICE"
log "bob=$BOB"
log "carol=$CAROL"

# --- 3. fund bob/carol if low ----------------------------------------------
for addr in "$BOB" "$CAROL"; do
  bal="$(balance "$addr")"
  if [ "${bal:-0}" -lt 10000000 ]; then
    log "funding $addr (${bal:-?} ugnot) with 100 GNOT from alice..."
    printf '%s\n' "$PASS" | gnokey maketx send -to "$addr" -send 100000000ugnot \
      -gas-fee 200001ugnot -gas-wanted 2000000 -chainid "$CHAINID" \
      --home "$GNO_HOME" --insecure-password-stdin alice 2>&1 | grep -E "OK!|TX HASH" | head -2
    bal="$(balance "$addr")"
    [ "${bal:-0}" -ge 10000000 ] || { log "FATAL: funding $addr failed (balance ${bal:-?})"; exit 1; }
    log "$addr balance after funding: $bal ugnot"
  else
    log "$addr balance: $bal ugnot (ok)"
  fi
done

# --- 4. deploy realm if needed ----------------------------------------------
if ! qeval "$PKG.CircleCount()" | grep -q "data:"; then
  log "deploying realm $PKG..."
  printf '%s\n' "$PASS" | gnokey maketx addpkg -pkgdir "$ROOT/r/arisan" -pkgpath "$PKG" \
    -gas-fee 6000001ugnot -gas-wanted 60000000 -chainid "$CHAINID" \
    --home "$GNO_HOME" --insecure-password-stdin alice > /tmp/arisan-deploy.out 2>&1
  grep -E "OK!|TX HASH|PKGPATH" /tmp/arisan-deploy.out
  if ! qeval "$PKG.CircleCount()" | grep -q "data:"; then
    log "FATAL: realm deploy failed. Raw output:"
    cat /tmp/arisan-deploy.out
    exit 1
  fi
else
  log "realm already deployed (CircleCount: $(qeval "$PKG.CircleCount()"))"
fi

# --- 5. demo cycle ----------------------------------------------------------
log "--- creating circle: 'Arisan Demo', contribution $CONTRIB ugnot (1 GNOT), 3 members, 60s rounds"
CIRCLE=""
for attempt in 1 2; do
  call alice CreateCircle -args "Arisan Demo" -args "$CONTRIB" -args 3 -args "$ROUND_NS" \
    > /tmp/arisan-create.out 2>&1
  CIRCLE="$(grep -oE "^\([0-9]+ uint64\)" /tmp/arisan-create.out | head -1 \
    | sed -E 's/^\(([0-9]+) uint64\)$/\1/')"
  [ -n "$CIRCLE" ] && break
  log "CreateCircle attempt $attempt returned no id; retrying in 5s..."
  sleep 5
done
if [ -z "$CIRCLE" ]; then
  log "FATAL: CreateCircle failed. Raw output:"
  cat /tmp/arisan-create.out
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
contribute alice; contribute bob; contribute carol
call alice AdvanceRound -args "$CIRCLE" | grep -E "OK!|Error" | head -2
round_report 1
log "current round: $(qeval "$PKG.GetCurrentRound($CIRCLE)")"

log "=== ROUND 2: bob MISSES his contribution ==="
contribute alice; contribute carol
log "(bob does not contribute this round)"
log "waiting 65s for the round-2 deadline so the missed turn can be skipped..."
sleep 65
call alice AdvanceRound -args "$CIRCLE" | grep -E "OK!|Error" | head -2
round_report 2
log "bob missed rounds: $(qeval "$PKG.GetMissedRounds($CIRCLE, address(\"$BOB\"))")"
log "current round: $(qeval "$PKG.GetCurrentRound($CIRCLE)")"

log "=== ROUND 3: everyone contributes (final) ==="
contribute alice; contribute bob; contribute carol
call carol AdvanceRound -args "$CIRCLE" | grep -E "OK!|Error" | head -2
round_report 3

# --- 6. final state ----------------------------------------------------------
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

# --- 7. gnoweb render (optional) --------------------------------------------
if ! curl -s -m 3 http://127.0.0.1:8888/ >/dev/null 2>&1; then
  (gnoweb -remote "$RPC" -bind 127.0.0.1:8888 > "$HOME/.gnome-tavern/gnoweb.log" 2>&1 &)
  sleep 4
fi
if curl -s -m 5 "http://127.0.0.1:8888/r/$ALICE/arisan" -o /tmp/arisan-render.html; then
  log "gnoweb render: http://127.0.0.1:8888/r/$ALICE/arisan"
  grep -oE "Arisan Demo|Finished" /tmp/arisan-render.html | sort | uniq -c | while read -r n t; do log "  render contains: $t (x$n)"; done
fi

log "=== DEMO GREEN: circle $CIRCLE Finished, 8 GNOT paid out, realm balance 0 ==="
log "transcript: $LOG"
