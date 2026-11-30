# Gnome Tavern Hackathon — Research

Source: DoraHacks detail page https://dorahacks.io/hackathon/gnome-tavern (checked live 30 Nov 2026 ~12:59 WIB). Research only — NOT registered, NOT submitted.

## Prize — $40,000 in GNOT (banner confirmed, $20K figure circulating is wrong)
- Upfront (paid after winners announced), total $10,000, 16 winners:
  - 1st $2,000; 2nd $1,500; 3rd $1,000; 4th–10th $500 each ($3,500); 11th–16th $250 each ($1,500).
- Retention (up to $30,000, milestone-based, up to 6 months after hackathon, reviewed by Gno core team):
  - 1st up to $6,000; 2nd up to $4,500; 3rd up to $3,000; 4th–10th up to $1,500 each; 11th–16th up to $1,000 each.
  - Max total per rank: 1st $8,000; 2nd $6,000; 3rd $4,000; 4th–10th $2,000 each; 11th–16th $1,250 each.
  - Retention requires maintaining the repo, responding to the Gno team, completing deliverables, continuing to build on Gno.land; otherwise forfeited.
- Realistic target: upfront. 16 winners means top-16 pays at least $250 upfront.

## Timeline
- Virtual, UTC+7. Submissions opened 23 Nov 2026 08:00. Deadline 18 Dec 2026 08:00 WIB.
- No judging or winner-announcement dates published on the official page (Timeline has only the two entries above).

## What to build
- Must build on Gno.land in the Gno language (realms and packages). Not another chain.
- Four tracks named on the page: (1) Gno.land dApps and infra; (2) GRC20 tokens and ecosystem; (3) AI x Gno; (4) Gaming, Social & Real-World Use Cases.
- Note: on DoraHacks all Builds show as "Default Track".
- Valid submission: original work built during the hackathon (23 Nov–18 Dec 2026), not an old project/fork/clone, open source, publicly accessible, working and testable, deployed live on Gno.land, using Gno realms/packages, GRC20 tokens, gnoweb/Adena.

## Submission requirements
- Register on DoraHacks first, submit before deadline.
- Header: "GitHub/Gitlab/Bitbucket Link Required" and "Demo Video Required".
- Attach: public repo URL, demo video URL, live deployment URL, documentation link, team members, description.
- Live deployment on Gno.land is mandatory (not a prototype only). Video demo mandatory (no duration/format specified).
- README must be comprehensive: project description, setup instructions, usage instructions, deployment details, screenshots/demo, architecture overview.

## Judging — 5 criteria, NO weights published
1. Innovation & Originality
2. Technical Execution (functional, good architecture, safe, performant, clean code)
3. Completeness & Usability
4. Gno.land Integration (realms/packages, GRC20, gnoweb, composability)
5. Presentation & Documentation
- Judges: Gno core team. Gnoland may disqualify rule violations.

## Field (30 Nov 2026 ~12:59 WIB)
- 297 hackers, 109 Builds (will grow; 17 days left).
- Strongest Builds (by completeness: live on Onyx testnet + GitHub + video + depth):
  - Nandloom (olaph58) — https://dorahacks.io/build/52666 — composable on-chain digital logic circuit simulator/verifier + SVG schematic arena, pure Gno; 11 verified chips; live gno.land/r/olaph58/nandloom.
  - Tavern Finance (Xenon_d62) — https://dorahacks.io/build/52645 — full DeFi suite on Onyx: AMM GNOT↔ALE, GNOT↔GNS, AleLend, Mithril Vault staking; Vercel frontend.
  - Smelt (aberdevcrypto) — https://dorahacks.io/build/52511 — deterministic Solidity 0.8.x → Gno transpiler, on-chain EVM runtime (solrt), PortBook migration registry; browser compiler at smeltcli.xyz.
  - Assayer (longbds0108) — realm testing tool pre-deploy: bug rules, state layout, gas growth measurement, repeatable assertions, report.json, testnet deploy simulation.
  - Keel — on-chain credit rating, lending vault, underwriting for autonomous agents.
  - Veil ZK Protocol — first ZK toolkit for Gno.land (native Groth16 verification, Semaphore privacy).
  - Cellar — capture-the-flag wargame for learning Gno by hacking on-chain challenges.
- Saturated (appears repeatedly): bounty/escrow boards (Tavern Tab, TavernBoard, TaskVault, AgentTavern), DeFi AMM/lending (Tavern Finance, GnomeSwap, GnomeBank, DexVision), per-second payment streaming (StreamCask, Trickle), dice/king-of-the-hill/NFT games (Tavern Dice, Tavern Crown, Tavern Brawl), pixel canvas/games (Hearthstitch).
- Relatively unsaturated: dev tooling (Assayer, Smelt), ZK, credit/reputation (Keel, Barkeep), circuit simulators (Nandloom).
- NO rotating-savings / ROSCA / arisan-style project among the 109 Builds.

## Tooling / links
- Docs https://docs.gno.land/ ; site https://gno.land/ ; Adena wallet https://adena.app/
- Gno by Example https://docs.gno.land/gno-tooling/cli/gno-tooling-gno-by-example/
- Realm examples https://docs.gno.land/concepts/realms/
- Community: Discord https://discord.com/invite/gnoland , Telegram https://t.me/gnoland , X https://x.com/_gnoland
- Local workflow: clone gnolang/gno, `gnokey add --recover` for testnet account, `gnoland start` local node, `gnokey maketx call` to call realms, view via gnoweb, test with `gno test`.
- WARNING (verified): the "How to build Gno dApp" workshop link on the page (https://github.com/gnolang/workshop-gnoland-101) returns 404 on GitHub as of 30 Nov 2026 — do not rely on it.

## Eligibility
- No KYC, no location/country restriction, no team-size limit published. Solo or team allowed. Must register on DoraHacks. Original work built during the hackathon; open source, publicly accessible.

## Build angle candidates (30 Nov 2026)
1. **Arisan Gno** — rotating savings circle in GNOT (port of the Aevum arisan-aevum design, already proven: 25/25 Foundry tests, live demo). Track: Real-World Use Cases. Unique in the field (no ROSCA among 109 Builds). Risk: Gno language learning curve + Adena/testnet faucet.
2. **Gno Safe (multisig)** — M-of-N wallet realm + simple web UI. Track: dApps and infra. Genuinely useful infra, not in the saturated list.
