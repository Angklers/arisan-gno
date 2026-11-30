# Arisan Gno

An on-chain **rotating savings circle (arisan)** in native GNOT on Gno.land.

A group agrees on a fixed contribution per round. Every round each member
contributes that amount; the whole pot is paid to one member, rotating in
join order, until every member has received the pot once. This is the
Indonesian arisan pattern, enforced by a Gno realm — no organizer holding
the money, no spreadsheets, no chasing late payers.

Built for the **Gnome Tavern Hackathon** (DoraHacks, $40,000 in GNOT,
deadline 18 Dec 2026 08:00 WIB, track: Gaming, Social & Real-World Use
Cases). See [docs/RESEARCH.md](docs/RESEARCH.md) for the field scan and
[docs/DESIGN.md](docs/DESIGN.md) for design decisions.

**Stage 2 status (live on Onyx):** realm deployed to the Onyx testnet
30 Nov 2026 and a full 3-member demo cycle verified live there (see
[out/live-demo.log](out/live-demo.log)). Not yet registered/submitted on
DoraHacks — that is the parent's next step. No web UI yet (plain-HTML
Adena UI still pending).

## Quickstart

### Toolchain

Gno v1.8.0 (commit `fc79041f`), Go 1.27.4.

```sh
git clone https://github.com/gnolang/gno.git ~/.gno/src/gno
cd ~/.gno/src/gno && git checkout fc79041f
make install            # builds `gno` into ~/go/bin (with GNOROOT set)
make build.gnoland build.gnokey build.gnoweb   # binaries in gno.land/build/
```

`/tmp` on this VM is a 512 MB tmpfs — Go builds exhaust it. Always build
with:

```sh
export GOPATH=$HOME/go GOCACHE=$HOME/.cache/go-build TMPDIR=$HOME/.cache/tmp
export GNOROOT=$HOME/.gno/src/gno
```

### Tests

```sh
cd r/arisan
gno test -v ./...
# 26 tests, 0 failures
```

The suite mirrors the Foundry suite of the proven Aevum (EVM) version:
join, contribute, advance/close round, payout rotation, missed-turn skip,
cancel while Open, full cycle to Finished with zero balance, and guards
(non-member contribute, double contribute, wrong amount, over-max members,
late join, start with one member, contribute before start / after finish,
advance too early, invalid params).

### Local demo

Runs a full 3-member cycle on a local gnoland node — Alice, Bob, Carol;
Bob misses round 2 — and writes a transcript to `out/local-demo.log`.

```sh
./scripts/local-demo.sh
```

The script is idempotent: it starts the node if needed, creates the demo
keys if needed (alice = the well-known public Gno local-dev test account,
see the script header), funds Bob/Carol, deploys the realm if needed, and
creates a new circle each run. Stop the node afterwards with
`pkill -f "gnoland start"`.

Demo result (verified 30 Nov 2026, local chain `dev`):

| Round | Contributors | Recipient | Payout |
|------:|--------------|-----------|-------:|
| 1 | Alice, Bob, Carol | Alice | 3,000,000 ugnot (3 GNOT) |
| 2 | Alice, Carol (Bob missed) | Carol | 2,000,000 ugnot (2 GNOT) |
| 3 | Alice, Bob, Carol | Carol | 3,000,000 ugnot (3 GNOT) |

Final state: status **Finished**, total paid out **8,000,000 ugnot
(8 GNOT)**, realm balance **0**. Bob's missed turn went to the next
contributing member (Carol), exactly as designed — Bob was not expelled
and owed nothing for the missed round.

## Architecture

```
r/arisan/
  gnomod.toml     module gno.land/r/arisan, gno 0.9
  arisan.gno      the realm: circle registry + lifecycle
  render.gno      gnoweb Render() — human-readable circle list
  arisan_test.gno 26 tests (gno test)
```

One realm holds a registry of circles (`map uint64 -> *Circle`); the
realm itself is the factory (`CreateCircle`, `CircleCount`, `CircleIDs`).
A Gno realm cannot deploy new realms at runtime, so there is no
per-circle contract as in the EVM version — see DESIGN.md.

### Exported functions

| Function | What it does |
|---|---|
| `CreateCircle(name, contribution, maxMembers, roundDuration)` | Create an Open circle; creator is member #0. Returns the circle id. |
| `Join(id)` | Join an Open circle. Auto-starts when full. |
| `Start(id)` | Creator starts early with >= 2 members. |
| `Contribute(id)` | Contribute exactly `Contribution` ugnot (`--send`). |
| `AdvanceRound(id)` | Settle the current round once everyone contributed or the deadline passed. Anyone can call it. |
| `Cancel(id)` | Creator cancels while Open only. |
| `GetStatus / GetMembers / GetCurrentRound / GetCurrentPot / GetTotalPaidOut / GetRoundRecipient / GetRoundPayout / GetMissedRounds / CircleCount / CircleIDs` | Read-only views (free via `gnokey query vm/qeval`). |
| `RealmBalance()` | ugnot held by the realm (0 after every settled round). |
| `Render(path)` | gnoweb page for the realm. |

### Calling the realm

```sh
PKG=gno.land/r/<your-address>/arisan   # realm path is namespaced by deployer
# deploy
gnokey maketx addpkg -pkgdir r/arisan -pkgpath $PKG \
  -gas-fee 6000001ugnot -gas-wanted 60000000 -chainid dev alice
# create a circle: 1 GNOT/round, 3 members, 60s rounds
# NOTE: duration args are raw nanoseconds to gnokey (60s = 60000000000)
gnokey maketx call -pkgpath $PKG -func CreateCircle \
  -args "Arisan Demo" -args 1000000 -args 3 -args 60000000000 \
  -gas-fee 1000001ugnot -gas-wanted 10000000 -chainid dev alice
# contribute 1 GNOT
gnokey maketx call -pkgpath $PKG -func Contribute -args 1 \
  -send 1000000ugnot -gas-fee 1000001ugnot -gas-wanted 10000000 \
  -chainid dev alice
# read-only view (no gas, no password)
gnokey query "vm/qeval" -data "$PKG.GetStatus(1)"
# view in a browser
gnoweb -remote 127.0.0.1:26657 -bind 127.0.0.1:8888
# → http://127.0.0.1:8888/r/<your-address>/arisan
```

Gas measured on the local node: deploy ~54M gas (+ ~3.08M ugnot storage
fee), calls ~1.3–3.9M gas. The fee rule of thumb that worked:
`gas-fee ≈ gas-wanted / 10` ugnot.

## Live deployment (Onyx testnet — Stage 2, done 30 Nov 2026)

- **Realm:** `gno.land/r/g1mcnlh8epazfa2ryf76r8uv9an8a6exp5phl43a/arisan`
- **Network:** Onyx testnet, chain id `onyx-1`, RPC
  `https://rpc.onyx.testnets.gno.land:443`
- **Deploy tx:** `cCY9by3EdQ89bVoGF387KKFJTa9TDkakBIX63B9eyiQ=`
  (height 1518992, gas used 49,754,725 of 60,000,000 wanted,
  gas-fee 600,001 ugnot). Full output in `out/live-deploy.out`.
- **Browse it:** https://onyx.testnets.gno.land/r/g1mcnlh8epazfa2ryf76r8uv9an8a6exp5phl43a/arisan
- **Faucet:** 50 GNOT from the agent faucet
  (`POST https://faucet-agent.onyx.testnets.gno.land/fund`,
  tx `c96013b9d8784ee7a9ff7be754d01b90002573d83ebd45eac600953532b31a19`).
  The web faucet at faucet.gno.land was not used (it needs a captcha).
- **Deployer key:** `deployer` in `~/.gnome-tavern/onyx/gno-home`,
  address `g1mcnlh8epazfa2ryf76r8uv9an8a6exp5phl43a`; mnemonic in
  `~/.gnome-tavern/onyx/deployer-mnemonic.txt` (chmod 600, never in the repo).
  Demo keys `bob` / `carol` live in the same keybase
  (Bob `g1puzg7ewjum0c2cr6ft7hrrq50xpdyyvh4p42gr`,
  Carol `g1nvg7rarq93kwxncl9ynnkyszeqcxxpzewhaces`).

### Live demo (circle 2, "Arisan Demo", 30 Nov 2026 ~14.22–14.24 WIB)

Run with `./scripts/live-demo.sh`, transcript in `out/live-demo.log`.
3 members × 1 GNOT/round, 60s rounds:

| Round | Contributors | Recipient | Payout |
|------:|--------------|-----------|-------:|
| 1 | Alice, Bob, Carol | Alice (deployer) | 3,000,000 ugnot (3 GNOT) |
| 2 | Alice, Carol (Bob missed) | Carol | 2,000,000 ugnot (2 GNOT) |
| 3 | Alice, Bob, Carol | Carol | 3,000,000 ugnot (3 GNOT) |

Final state: status **Finished**, total paid out **8,000,000 ugnot
(8 GNOT)**, realm balance **0**. Bob's missed round recorded
(`Missed[Bob] = 1`), Bob not expelled. Final balances: Alice 8,723,388,
Bob 5,657,497, Carol 9,466,395 ugnot.

Circle 1 on the same realm is an abandoned circle from the first live
run (its Joins failed — see quirks below) and was cancelled by the
creator afterwards (tx `7CgvaCNIlpbJEljZKtufzUeL65Mq22RO5AHocqcjRLg=`).

### Re-running the live demo

```sh
./scripts/live-demo.sh   # reuses the deployed realm, creates a new circle
```

The script starts `scripts/onyx-relay.py` if needed (see quirks) and
bind-mounts `/etc/hosts` in its own mount namespace. It needs root for
the bind mount. Each run funds Bob/Carol with 8 GNOT from the deployer
if their balances are low; the deployer was funded once with 50 GNOT
from the faucet and is not re-funded automatically.

## Deployment notes (Stage 2 — Onyx testnet)

Done — see "Live deployment" above. What was learned while doing it:

1. The **agent faucet** (`faucet-agent.onyx.testnets.gno.land`, `POST /fund`
   with `{"address", "chain_id": "onyx-1"}`) dispenses test GNOT with no
   captcha and no interaction — 50,000,000 ugnot per drip in our case.
   The web faucet at faucet.gno.land was not tried beyond reading it.
2. Onyx gas-price floor is 1 ugnot / 1000 gas. Fees at **10x floor**
   (`gas-fee = gas-wanted / 100`) were accepted for every tx (deploy,
   sends, calls). The local-demo rule of thumb (100x floor) still works
   but overpays 10x.
3. `addpkg` output on Onyx omits the STORAGE FEE / TOTAL TX COST lines
   the local node prints; gas used is reported normally.

## Known quirks (learned the hard way)

- **Duration args are nanoseconds.** `gnokey maketx call` parses a
  `time.Duration` argument as a raw int64 of nanoseconds — `60` means
  60ns (rejected: "roundDuration must be at least 60s"), `60s` is
  rejected as unparseable. Pass `60000000000` for 60s.
- **Validator + genesis are a pair.** `gnoland start -lazy` generates a
  validator key and a genesis.json together. If you wipe the data dir
  but keep a stale genesis.json, the node logs "This node is not a
  validator" and stays at height 0 forever; txs fail with
  "cannot decode empty bytes". Wipe both together (the demo script does).
- **Readiness is height ≥ 1, not RPC responding.** The RPC answers while
  the chain is stuck at height 0.
- **`/tmp` is tiny.** Use `GOCACHE=$HOME/.cache/go-build` and
  `TMPDIR=$HOME/.cache/tmp` for all Go builds.
- **gnokey ignores proxy env vars (VM network workaround).** The
  Tendermint RPC client in `tm2/pkg/bft/rpc/lib/client/http/client.go`
  builds a custom `http.Transport` whose `DialContext` does a raw
  `net.Dial` and never consults `ProxyFromEnvironment`. On this VM, which
  only reaches the internet via the egress proxy, direct dials to the
  Onyx RPC are intercepted and gnokey fails with
  "tls: first record does not look like a TLS handshake".
  Workaround (all inside `scripts/live-demo.sh`): `scripts/onyx-relay.py`
  listens on 127.0.0.1:18443 and forwards gnokey's TLS bytes through the
  egress proxy via HTTP CONNECT, and the script bind-mounts a copy of
  `/etc/hosts` mapping `rpc.onyx.testnets.gno.land` to 127.0.0.1 in its
  own mount namespace so the TLS ServerName still matches the real RPC
  certificate. The bind mount does NOT persist across shells (the hosts
  file is a read-only squashfs mount), so it must happen in the same
  invocation as the gnokey calls. The relay is started with nohup and
  keeps running; `curl` to the relay URL needs `--noproxy '*'` or the
  proxy tries to dial the real host on port 18443.
- **Demo addresses must come from the keybase, not the local demo.**
  The first live run copied the hardcoded Bob/Carol addresses from
  `local-demo.sh` but created fresh random keys, so funding went to
  addresses no key holds (20 GNOT stranded on testnet, no real loss)
  and the real Bob/Carol keys had 0 balance — both `Join` calls failed
  with "deliver transaction failed". `live-demo.sh` now reads Bob/Carol
  addresses back from `gnokey list` after creating the keys.
- **Test-machine coin model.** In `gno test`, `testing.SetOriginSend`
  is metadata-only — coins are not moved. Tests pre-fund the realm with
  `testing.IssueCoins` and assert payout deltas; the real coin flow was
  verified by the local demo on a live node instead.
