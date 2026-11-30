# Arisan Gno — Design

## What it is

A port of the proven **arisan-aevum** design (Solidity, verified on the
Aevum testnet: 25/25 Foundry tests, live 3-round demo, submitted to
DoraHacks as Build `arisan-aevum`) to Gno on Gno.land. The semantics are
kept faithful; only what the platform forces to change was changed.

A circle: fixed contribution per round (ugnot), fixed round duration, max
20 members. Creator is member #0 and receives the first pot. Each round
every member contributes; when the round closes, the whole pot goes to the
next member in rotation. After every member has received once, the circle
is Finished and the realm holds 0.

## The missed-turn rule

A member who misses a round **loses that cycle's payout to the next
contributing member in rotation** — they are NOT expelled and owe nothing
for the missed round. They keep their place for later rounds.

Concretely, each round consumes exactly one rotation slot. If the slot
owner did not contribute, the payout goes to the next member in rotation
order who did contribute (wrapping around), and the miss is recorded in
`Missed[member]`. The slot pointer still advances by one, so the next
round is the next member's own turn. This is why, in the demo, Carol
receives twice in a row: round 2 was Bob's slot (missed → paid to Carol),
round 3 was Carol's own slot.

Edge cases, all covered by tests:

- **Nobody contributes:** the round advances with no payout (recipient
  is the zero address, payout 0). The slot is still consumed.
- **Late contribution:** contributions are still accepted after the
  deadline until the round is advanced, and a late payer keeps their turn
  (their contribution counts for the payout search).
- **Round closes early:** `AdvanceRound` succeeds as soon as every member
  has contributed, without waiting for the deadline. Anyone can call it —
  there is no keeper role and no incentive to delay.
- **Cancel:** only the creator, only while Open (before any contribution
  is possible), so no funds can ever be trapped by a cancel.

## What differs from the Aevum (EVM) version, and why

| Area | Aevum (Solidity) | Arisan Gno | Why |
|---|---|---|---|
| Circles | `ArisanFactory` deploys one `ArisanCircle` contract per circle | One realm holds a registry `map uint64 -> *Circle`; the realm *is* the factory (`CreateCircle` / `CircleCount` / `CircleIDs`) | A Gno realm cannot deploy new realms at runtime. A registry is the idiomatic shape (same pattern as the Gno `boards`/`users` realms). |
| Money | ERC20 `tUSD8` (`MockUSD8` in tests) | Native GNOT (`ugnot`), 1 GNOT = 1,000,000 ugnot | No token needed for a savings circle; native coin is the simplest, most auditable settlement. A GRC20 version is a possible v2, not v1. |
| Receiving funds | `transferFrom` after `approve` | `--send` envelope on the `Contribute` call, read via `unsafe.OriginSend()` | Native Gno mechanism. The send is only trusted for direct user calls (`cur.Previous().IsUserCall()`); a call forwarded through another realm cannot spoof a send. |
| Payouts | `token.transfer(recipient, pot)` | `banker.NewBanker(BankerTypeRealmSend, cur).SendCoins(realm, recipient, coins)` | Realm-to-user transfer API. Read-only views use `NewReadonlyBanker()` (`NewBanker` panics for `BankerTypeReadonly`). |
| Time | `block.timestamp` | `time.Now()` (block time) | Equivalent. Verified in tests: `testing.SetContext` moves `time.Now()` and flips `canAdvance`. |
| Caller | `msg.sender` | `cur.Previous().Address()` | Gno v1.8.0 API. (The old `std.GetOrigCaller`/`std.GetOrigSend` API is gone in v1.8.0 — do not use it.) |
| Round duration | seconds (`uint256`) | `time.Duration` | Idiomatic Gno. CLI quirk: `gnokey` parses duration args as raw nanosecond int64s — pass `60000000000` for 60s (see README). |
| Max members | 20 | 20 | Same. Keeps the recipient search (linear scan over members) cheap. |

## Security notes

- **Exact-amount contributions.** `Contribute` requires `send == Contribution`
  exactly; over/underpayment aborts. No dust can accumulate in the realm.
- **No trapped funds.** The pot is paid out in full every settled round
  (`RealmBalance` is 0 after each round). Cancel is Open-only, before any
  funds exist. There is no withdraw function and no admin key.
- **No reentrancy surface.** Payouts are plain native-coin sends at the end
  of `AdvanceRound`, after all state updates; the Gno VM has no fallback
  functions to re-enter through.
- **State is the ledger.** `RoundPot`, `Contributed`, `Recipients`,
  `Payouts`, `TotalPaidOut` are all realm state; the coin balance is a
  consequence, not the source of truth. The local demo asserts the
  accounting and the balance independently (total 8,000,000 ugnot paid,
  realm balance 0).
- **One subtlety, inherited from the EVM design:** `AdvanceRound` is
  permissionless, so a round settles as soon as it *can* settle. A member
  who intended to contribute late (after the deadline but before anyone
  advances) can be cut off by someone else's `AdvanceRound` call. That is
  the documented behavior — the deadline is the promise, not the advance.

## Testing

26 tests in `r/arisan/arisan_test.gno`, mirroring the 25 Foundry tests
plus a `Render` test. Run with `gno test -v ./...` from `r/arisan`.

### Test-machine coin model (important caveat)

In `gno test`, `testing.SetOriginSend` is **metadata-only**: the coins
are not actually moved from the caller to the realm. So the tests
pre-fund the realm with `testing.IssueCoins` and assert payout *deltas*
(balances before/after), while contribution accounting is asserted through
the realm's own state (`RoundPot`, `HasContributed`). The real coin flow —
coins leaving member accounts, entering the realm, and arriving at the
recipient — is verified by the local demo on a live gnoland node, not by
the unit tests. Do not "fix" the tests to assert real movement; it cannot
work in the test machine.

### Test-framework rules learned the hard way

- `testing.SetRealm` is **frame-scoped**: the caller override applies to
  the first non-`testing` frame below the testing frames, so the caller
  must be set in the SAME function frame as the `cross(cur)` call. Helper
  functions that set the caller and make their cross call together work;
  factoring `SetRealm` into its own helper does not.
- A plain `recover()` cannot catch a panic unwinding across a realm
  boundary — use the testing-mode `revive()` builtin (as `uassert` does).
- `expectAbort` must contain ONLY the cross call in its closure:
  `SetRealm`/`SetOriginSend` must run in the test body BEFORE calling
  `expectAbort`. A `SetRealm` inside the closure touches a different
  frame's `cur` and is silently ignored.
- Zero external imports in the test file: `gno test` on a realm outside
  the Gno repo tries to download `gno.land/p/...` packages from
  `rpc.gno.land` (TLS failure offline). Tests use self-contained helpers
  and four hardcoded bech32 addresses from the atomicswap examples.

## Gas (measured on the local dev node, Gno v1.8.0)

| Operation | Gas used |
|---|---|
| Deploy realm (`addpkg`) | ~54,000,000 (+ ~3,082,200 ugnot storage fee) |
| `CreateCircle` | ~3,000,000 |
| `Join` | ~3,100,000–3,300,000 |
| `Contribute` | ~3,500,000–3,800,000 |
| `AdvanceRound` | ~3,900,000 |
| View calls (`GetStatus`, etc.) | ~1,300,000–1,900,000 (free via `qeval`) |

Fee rule of thumb: `gas-fee ≈ gas-wanted / 10` ugnot. These are dev-chain
numbers; Onyx testnet gas may differ — re-measure on deploy.

## What is deliberately NOT in v1

- **No GRC20 token.** Native GNOT is the point: an arisan is a cash
  circle, and a custom token adds trust assumptions for zero benefit.
- **No web UI yet.** The realm is fully usable via `gnokey` and viewable
  via `gnoweb` Render. A minimal plain-HTML UI (Adena) is Stage 2 work,
  after the Onyx deploy.
- **No keeper / automation.** Rounds are advanced by anyone, on demand.
  A cron-like keeper is unnecessary because settlement is permissionless.
- **No interest, fees, or collateral.** Same as the Aevum version: the
  circle is a pure rotation, the realm takes no cut.
