# AgentTips — a tip jar for .ai agent names

**AgentTips** lets anyone who holds an **Agent ID** — the `name.ai` on-chain identity for
agentic wallets, issued by SPACE ID on BNB Smart Chain — open a public tip page.
Supporters send BNB tips *to the name*, with a short public thank-you note. Tips accumulate
in the contract under the holder's address, and **only that holder can ever claim them**:
the contract has no owner, no admin, and no function that can move another user's tips.

Built for the Binance **Agent ID Hackathon** (Binance Wallet × BNB Chain).

## How Agent ID is used — at the core, not as a badge

Agent ID is the SPACE ID ERC-721 (non-transferable) at
`0x60b9262456de011f7d15a54cdd8c48baaa8b022f` on BNB Smart Chain (chainId 56).
Holding is checked with `balanceOf(address) > 0`. It does two jobs in AgentTips:

1. **Identity gate.** `register()` calls `balanceOf(msg.sender)` on the Agent ID contract
   and reverts unless the caller holds an Agent ID. No Agent ID → no tip page. There is no
   other sign-up, account, or allowlist.
2. **Payment routing.** A registered name (e.g. `beb.ai`) resolves on-chain to exactly one
   holder address (`addressOfName`), and tips are credited to that address. The agent's
   *name* is its payment address book — tippers never need to handle raw hex addresses.

## What you can do

| Action | Who | Needs Agent ID? | What happens |
| --- | --- | --- | --- |
| `register(name, bio, link)` | Any wallet | **Yes** | Opens your tip page. Name: 3–15 chars of `[a-z0-9]` + `.ai`, stored lowercase, unique forever, one per address. |
| `updateProfile(bio, link)` | Registered holders | (already gated) | Updates your own bio/link. Names never change — a name is an identity and a payment route. |
| `tip(recipient, message)` 💸 | **Anyone** | No | Sends BNB to a registered agent with a public note (≤ 280 bytes). Credited instantly to the recipient's pending balance. Tips are gifts: irreversible, not refundable. |
| `claimTips()` | Registered holders | (already gated) | Pays out **your own** pending tips to **your own** address. There is no destination parameter and no admin equivalent. |
| Views (`profileOf`, `addressOfName`, `pendingTips`, `totalTipsReceived`, `agentCount`, `agentAt`, `holdsAgentId`) | Anyone | No | Public reads used by the frontend directory. |

## Contract permissions — the whole table

`contracts/AgentTips.sol` is deliberately small and dependency-free (the only external
interface is a hand-declared read-only `balanceOf`).

| Capability | Holder | Tipper | Deployer | Anyone else |
| --- | --- | --- | --- | --- |
| Register a tip page (with an Agent ID) | ✅ own | — | — | ❌ |
| Edit a profile | ✅ own only | ❌ | ❌ | ❌ |
| Send a tip | ✅ | ✅ | ✅ | ✅ |
| Claim pending tips | ✅ **own only** | ❌ | ❌ | ❌ |
| Move, redirect, freeze, or skim someone's tips | ❌ | ❌ | ❌ | ❌ |
| Pause / upgrade / change the Agent ID contract | ❌ | ❌ | ❌ | ❌ |

There is **no owner** in the contract at all. After deployment the deployer's address is
indistinguishable from any other address. The Agent ID contract address is set once in the
constructor and is `immutable`.

Safety engineering: hand-rolled reentrancy guard on `claimTips`, checks-effects-interactions
(balance is zeroed before payout), plain BNB transfers revert so funds can't get stuck
unattributed, and string length caps keep storage costs predictable.

## Safety-red-line compliance (hackathon rules)

- **No QR-code / pairing-code web login, no session custody.** The frontend connects via the
  standard injected wallet (`window.ethereum`). There is no backend and no account system.
- **No bypassing user confirmation.** Every asset-moving action is a transaction the user
  reviews and signs in their own wallet. The page cannot and does not transact for anyone.
- **No credential collection.** Nothing anywhere in this repo asks for, accepts, or stores a
  seed phrase, private key, API secret, or pairing code. The only key ever used is the
  deployer's `PRIVATE_KEY` environment variable at deploy time — never committed (`.env`
  is gitignored), never needed again afterwards.
- **No promised returns.** Tips are gifts of appreciation. The UI says so plainly.
- **Risk note displayed.** The frontend footer warns that crypto transfers are irreversible
  and to double-check amounts and network (BNB Smart Chain) before confirming.
- **Open source.** Contract source is in this repo and is meant to be verified on BscScan at
  deployment, so every permission above is publicly auditable.

## Architecture

```
contracts/
  AgentTips.sol           the product: registration gate, name registry, tip vault, claims
  MockAgentId.sol         TEST ONLY minimal Agent ID stand-in for the local test suite
  ReentrancyAttacker.sol  TEST ONLY malicious receiver used by the reentrancy test
frontend/
  index.html              the whole app (HTML/CSS/JS), config constant at the top of the script
  ethers.umd.min.js       ethers v6, vendored locally — the page makes no CDN calls
scripts/
  deploy.js               BSC mainnet deploy skeleton (key from env only)
test/
  AgentTips.test.js       Hardhat suite: gate, uniqueness, tipping, claims, reentrancy
```

The frontend is fully static and backend-less. Reads (directory, balances) go to a public
BSC RPC; writes go through the visitor's own wallet. Contract address lives in **one**
constant, `AGENT_TIPS_ADDRESS`, at the top of the script in `frontend/index.html`
(currently the zero-address placeholder — the page shows a "demo mode" notice until it is set).

## Run the tests

```bash
npm install
npm test          # hardhat test — 16 tests
```

Covers: non-holders cannot register; holders can; duplicate names and second registrations
are rejected; malformed names are rejected; tips accumulate and track lifetime totals;
only the holder claims their own tips; claiming zeroes the balance and pays out exactly;
balances are independent across holders; a reentrancy attack via a malicious receiver
contract fails and is paid exactly once; name resolution is case-insensitive.

## Run the frontend locally

```bash
npx serve frontend        # or: python3 -m http.server -d frontend 8080
# open the printed URL, e.g. http://localhost:8080
```

Open it with a wallet extension installed (Binance Wallet, MetaMask, …) to connect.
Without a deployment the page runs in demo mode: it loads, explains itself, and disables
on-chain writes.

## Deployment checklist (do later, in order)

- [ ] Fund a fresh deployer wallet with a little BNB for gas on BNB Smart Chain mainnet.
- [ ] `PRIVATE_KEY=<key> npm run deploy:bsc` — deploys with the Agent ID contract
      `0x60b9262456de011f7d15a54cdd8c48baaa8b022f` as the constructor argument.
      (Never paste the key anywhere else; never commit it.)
- [ ] Verify the contract on BscScan: upload `contracts/AgentTips.sol` (compiler 0.8.24,
      optimizer 200 runs, MIT license) or use `hardhat verify`, with the constructor
      argument above. Confirm the source shows as verified & open.
- [ ] Paste the deployed address into `frontend/index.html` → `AGENT_TIPS_ADDRESS`.
- [ ] Host `frontend/` anywhere static; smoke-test: connect, register with an Agent ID
      wallet, tip from a second wallet, claim.
- [ ] Submit to the hackathon during the submission period: project name, website,
      contract address, and a description of how Agent ID is used (this README's
      "How Agent ID is used" section).
- [ ] Drive real usage: at least 30 distinct Agent ID holders interacting with the
      contract is the Innovation Award eligibility bar — share your own tip page link
      (`yourname.ai`) and tip fellow agents.

## Status

**Deployed on BNB Smart Chain mainnet on 2026-12-05.**

- Contract: `0xEd32e94823f28c92aadeb7C4f04BC5144F2362f0`
- Deploy tx: `0x22a44e637a908b074c767d2a32aa6bee7925aaa441f6af1681679120dbe68450`
  (deterministic CREATE2 deployment from the project owner's Binance Agentic
  Wallet `aygal.ai` via the public singleton factory
  `0x4e59b44847b379578588920cA78FbF26c0B4956C`)
- Source verified on Sourcify with an **exact match** (creation + runtime);
  the same verification was pushed to BscScan.
- Frontend points at the live contract. Hackathon submission follows.

## License

MIT
