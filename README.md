# PharosSponsor — Track 1: Sponsor Contract Security

A policy-enforcing sponsor contract for Pharos native sponsored transactions
(type `0x53`) on the Atlantic Testnet, built for the **"Build Gasless on
Pharos" Developer Challenge**, Track 1.

The sponsor decides, during `0x53` validation and before the target call runs,
whether a transaction's gas is covered. It enforces:

- **Target + function-selector allowlist** — only approved contracts and
  approved functions can be sponsored.
- **Per-address quota (wei)** — deducted inside `willPay` as the upfront worst
  case `gasLimit * maxFeePerGas`. The deduction persists even if the sponsored
  call later reverts (that is the protocol's rule for accepted authorizations).
- **Fee caps** — minimum and maximum `maxFeePerGas`, plus a maximum `gasLimit`.
- **Time windows** — sponsorship only inside a configured `[start, end]` window.
- **Optional sender allowlist** — when enabled, only listed senders can be
  sponsored.
- **Rejection reason codes** — every rejection emits `SponsorshipRejected` with
  a reason code (see `contracts/PharosSponsor.sol` for the code table).
- **ERC-165** — `supportsInterface` answers the exact probes the
  SponsorRegistry runs at funding time (`0x01ffc9a7` → true,
  `0xffffffff` → false, `0x1e0cf379` → true). Without this, the Registry
  refuses to fund the sponsor at all.

## Layout

| Path | What it is |
| --- | --- |
| `contracts/ISponsor.sol` | The **live Atlantic** 8-field `PaymentContext` + `willPay` interface (selector `0x1e0cf379`), verified first-hand against the kit repo |
| `contracts/ISponsorRegistry.sol` | Minimal Registry interface (`lockFor`, `lockedBalanceOf`, `withdraw`) |
| `contracts/PharosSponsor.sol` | The sponsor contract |
| `test/PharosSponsor.t.sol` | 30 Foundry tests (self-contained harness, no forge-std) |
| `script/Deploy.s.sol` | Deployment + initial policy, parameterized by env vars |
| `script/Fund.s.sol` | Registry funding via `fund()` |

## Setup

```bash
# Foundry 1.9.0 (forge/cast in ~/.foundry/bin)
export PATH="$HOME/.foundry/bin:$PATH"
forge build
forge test
```

No external dependencies: the repo has no `lib/` packages. The test harness is
a minimal cheatcode interface + assertion base written for this repo (see
forge-std is deliberately absent).

## How it works

1. A sender builds a type `0x53` transaction naming this contract as `payer`.
2. During validation the node calls `willPay(ctx)` with the sender as
   `msg.sender`, before the target call executes.
3. `willPay` checks, in order: caller is the sender, chain ID, non-empty call
   list, sender allowlist (if enabled), time window, fee caps, gas-limit cap,
   target/selector allowlist for **every** call, then quota.
4. On acceptance it deducts `gasLimit * maxFeePerGas` from the sender's quota
   and returns `true`. On any failure it returns `false` and deducts nothing.

PaymentContext follows the starter-kit Atlantic v0.19.0 layout
(gasLimit uint64, maxFeePerGas, effectivePriorityFeePerGas).
effectivePriorityFeePerGas is not separately capped; maxFeePerGas is.

## Deploy on Atlantic Testnet

Network: Pharos Atlantic Testnet, chain ID **688689**,
RPC `https://atlantic.dplabs-internal.com`,
explorer `https://atlantic.pharosscan.xyz`.

```bash
# 1. Dry run (no transaction is sent)
forge script script/Deploy.s.sol:DeployPharosSponsor \
  --rpc-url https://atlantic.dplabs-internal.com

# 2. Deploy for real (use a cast wallet; NEVER paste a private key anywhere)
# 3. Configure: setAllowedTarget, setAllowedSelector, setQuota per sender,
#    then setVaultMaxGasPrice(10 gwei) BEFORE fund() - the Registry cap
#    defaults to 0 and admission rejects every sponsored tx until it is set.
#    Note the water level: locked balance must cover a full block at the cap
#    (about 200 PROS at 10 gwei on Atlantic) before admission accepts.
TARGET_APP=0x... \
forge script script/Deploy.s.sol:DeployPharosSponsor \
  --rpc-url https://atlantic.dplabs-internal.com \
  --account <your-cast-wallet> --sender <address> --broadcast
```

Deploy-time env vars (see `script/Deploy.s.sol` for the full list and defaults):
`PHAROS_REGISTRY` (default: Atlantic Registry),
`SPONSOR_OWNER`, `TARGET_APP`, `TARGET_SELECTOR` (default: `run(uint256)`),
`MIN_FEE_PER_GAS`, `MAX_FEE_PER_GAS`, `MAX_GAS_LIMIT`,
`WINDOW_START`, `WINDOW_END`, `SENDER_ALLOWLIST`.

After deploying, allowlist the target and set quotas (owner only):

```bash
cast send <SPONSOR> "setAllowedTarget(address,bool)" <TARGET> true --rpc-url ... --account ...
cast send <SPONSOR> "setAllowedSelector(address,bytes4,bool)" <TARGET> 0xa444f5e9 true --rpc-url ... --account ...
cast send <SPONSOR> "setQuota(address,uint256)" <ACCOUNT_A> <WEI> --rpc-url ... --account ...
```

## Fund the sponsor

```bash
SPONSOR_ADDRESS=0x... FUND_AMOUNT_WEI=100000000000000000 \
forge script script/Fund.s.sol:FundPharosSponsor \
  --rpc-url https://atlantic.dplabs-internal.com \
  --account <your-cast-wallet> --sender <address> --broadcast
```

Fund generously and early: the Registry reads the vault at block `N-1`, so a
top-up in block N only enables sponsorship from block N+1, and the vault must
cover the funding water level `min(M*G*P, 2^256-1)`. Do **not** withdraw
mid-challenge — a pending withdrawal blocks new sponsorship until it clears.

## Boundary tests (challenge Section 5, mapped to this contract)

| Challenge test | How this sponsor demonstrates it |
| --- | --- |
| A. Account B control | Valid sponsored tx from B → accepted, `remainingQuota(B)` decreases by `gasLimit * maxFeePerGas`, `SponsorshipAccepted` emitted |
| B. Account C unauthorized | C has zero quota → declined at execution, no quota consumed, sender still pays gas (observed on-chain, see EVIDENCE.md) |
| C. Application-level revert | `run(0)` reverts in the target, but the accepted `willPay` already deducted quota — compare the quota change with test A |
| D. Quota exhaustion (Track 1) | Repeated sponsored txs until `remainingQuota` hits 0 → later txs are rejected with reason `QUOTA_EXCEEDED` (7) |

Quota reads: `remainingQuota(address)` / `quotaWei(address)` / `spentWei(address)`
on this contract, plus `lockedBalance()` (Registry vault). Record tx hashes,
explorer links, and before/after quota values for every test.

## Deployed addresses

| Item | Address |
| --- | --- |
| PharosSponsor (this contract) | 0x28307a4d74C15aB1f352D06Cf285e11bcfc4A614 (v2, corrected PaymentContext) |
| SponsorRegistry (Atlantic) | `0x6971878D08a820dCd2ac83a879752788aDE4F6C5` |
| Warmup sponsor (FaucetSponsor) | `0x0873E89858D3B08da1B7Bd63a8846a12FfdB1356` |
| ChallengeSponsor (boundary evidence) | `0xfa219F1493D5ee63cEbC266327E40F0A299D431B` |
| Official ReferenceApp | `0x8C8bd92385A2945b1C9Dc3e6E33b4b24E09c0983` |
| Own ReferenceApp (v1 target) | 0x8cd72Cc77b2804D5554e4DC24C0Eb99543Bb9207 |
| Account A | `0x7AaA07D3B20f537bB81D53C170Aa6B532B6BD050` |
| Account B | `0x538f522896B9342dC7090D36e95A06d5bE41d48A` |
| Account C | `0xee49591eA858612C774aBdc823c60dB92aad3832` |

## Threat model and known limitations

- Quota is deducted upfront at worst case (gasLimit x maxFeePerGas) inside
  willPay and persists if the sponsored call reverts. This is a deliberate
  design decision: it prevents free-griefing via reverting calls. Actual
  settlement by the Registry is always at or below the reserved amount.
- The pool runs willPay at admission only to infer read/write sets and
  never rejects on that result (starter kit v0.19.0); a decision counts
  at execution, so admission runs do not consume quota.
- A direct (non-0x53) call to willPay can emit a SponsorshipAccepted event
  without any real sponsorship. Events are therefore not proof of payment;
  the Registry vault balance and the transaction receipt are.
- calls[].value is not separately capped; value is always supplied by the
  sender from its own balance, the payer funds gas only.
- transferOwnership is single-step and setRegistry is an owner trust point.
- Quota is an authorization ceiling, not a solvency guarantee; the
  Registry water level (below) is the binding funding constraint.

## Live boundary test status (2026-12-13)

Sponsor v2 deployed and configured on Atlantic Testnet against the
official ReferenceApp, vault gas-price cap set to 10 gwei. Its own
vault is unfunded: Registry admission requires a locked balance above
the water level (about 200 PROS at a 10 gwei cap), far beyond the
cohort wallet pack, so own-sponsor 0x53 evidence awaits organizer
funding. On-chain boundary evidence was completed through
ChallengeSponsor instead, per starter-kit guidance: B control run(1)
succeeded with sender balance unchanged, C unauthorized run(1) was
declined and C still paid gas, A run(0) reverted in the application
with quota deducted and sender balance unchanged. Full tx hashes,
receipts and quota deltas are in EVIDENCE.md.
