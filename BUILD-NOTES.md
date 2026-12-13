# Build notes — PharosSponsor (Track 1 skeleton)

Built 2026-12-06/07 (WIB) in `~/workspace/pharos-gasless/track1/`, a FRESH
Foundry project. No repo was cloned. Nothing was deployed, no transaction was
sent, no wallet or key was created or used. All work is local compile + test
only.

## 1. Which PaymentContext layout this contract builds against

**The LIVE Atlantic layout**, verified first-hand on 2026-12-06 by fetching the
kit's interface file as text (no clone):

- Source: https://raw.githubusercontent.com/code-tsao/pharos-sponsored-tx-challenge-starter-kit/main/tracks/01-policy-contract/contracts/ISponsor.sol
- Layout: `chainId uint256, sender address, nonce uint64, contextFlags uint64,
  gasLimit uint256, maxFeePerGas uint256, calls Call[], payerData bytes`
- This is the layout in `contracts/ISponsor.sol`, with the divergence from the
  EIP draft documented in its header comment.

**Selector check (cast, local):**

- `cast sig "willPay((uint256,address,uint64,uint64,uint256,uint256,(address,uint256,bytes)[],bytes))"`
  → `0x1e0cf379`
- `cast sig "run(uint256)"` → `0xa444f5e9` (used as the default
  `TARGET_SELECTOR` in `script/Deploy.s.sol`)

The draft EIP layout (gasLimit uint64 in slot 4, maxPriorityFeePerGas in slot 6)
was deliberately NOT used: it shares the same selector, so a contract built on
it would be called and would silently misread the fee fields. See
`DOCS-RESEARCH.md` §2 for the full analysis.

## 2. ERC-165 probe values satisfied

The SponsorRegistry probes a contract payer at `lock()`/`lockFor()` time with
30,000-gas STATICCALLs, in order, and reverts the deposit on any failure:

| Probe | Required | This contract | Test |
| --- | --- | --- | --- |
| `supportsInterface(0x01ffc9a7)` | `true` | `true` | `testSupportsInterfaceProbes` |
| `supportsInterface(0xffffffff)` | `false` | `false` | `testSupportsInterfaceProbes` |
| `supportsInterface(0x1e0cf379)` | `true` | `true` | `testSupportsInterfaceProbes`, `testWillPaySelectorIs0x1e0cf379` |

`supportsInterface` is implemented in `PharosSponsor` as a pure function
returning true only for `0x01ffc9a7` and `0x1e0cf379`. The ISponsor interface
id equals the `willPay` selector because `ISponsor` has exactly one function.

## 3. What was deliberately NOT copied from the template

The starter kit's `QuotaGuardSponsorTemplate.sol` was **not read and not
copied**. Its header forbids submitting it unmodified, and this contract is an
original implementation written from the protocol spec + the live interface.
Only the general policy pattern described in `DOCS-RESEARCH.md` §5 (allowlist
+ per-sender budget + gas cap) informed the feature list. Features that are
this contract's own design, not the template's:

- Numeric **rejection reason codes** (11 codes) with a `SponsorshipRejected`
  event carrying the reason, target, and selector.
- **Caller-mismatch guard**: `willPay` requires `msg.sender == ctx.sender`.
  The protocol invokes `willPay` with the sender as caller, so a direct
  ordinary call cannot move quota. (The template's TODO warns that a naive
  `msg.sender == registry` check would break protocol calls — this design
  avoids that mistake.)
- **Time windows** (`windowStart`/`windowEnd`, `(0,0)` = disabled).
- **Minimum fee** floor alongside the maximum fee cap.
- **Optional sender allowlist** (disabled by default).
- **Multi-call handling**: every call in `ctx.calls` is allowlist-checked;
  quota is deducted once per transaction, not per call.
- **Overflow guard** on `gasLimit * maxFeePerGas` (rejected as
  `QUOTA_EXCEEDED` instead of wrapping).
- **Event schema**: `SponsorshipAccepted` carries cost + remaining quota;
  `Funded`/`Withdrawn` carry the post-call vault balance.
- A `receive()` function (found by a failing test — see §5).

## 4. Toolchain notes

- Foundry 1.9.0 (`~/.foundry/bin/forge`, solc 0.8.24, optimizer on, 200 runs).
- **forge-std is NOT installed.** `forge init` created the project skeleton,
  then its `forge-std` git clone failed (network: `curl 56 Connection died`,
  git exit 128) and `lib/` stayed empty. Rather than retrying the clone, the
  tests use a self-contained harness: a minimal `Vm` cheatcode interface and
  assertion base written for this repo in `test/PharosSponsor.t.sol`, and a
  minimal script base in `script/ScriptBase.sol`. Consequence: no `console.log`
  in scripts/tests, no `Test`/`Script` base contracts from forge-std, and the
  `expectRevert`/`recordLogs` cheatcodes used here are declared locally.
- `forge build` compiles contracts, tests, and scripts (7 files). Two compile
  errors were found and fixed during the build:
  1. The `run(uint256)` selector I first wrote from memory (`0x41b6c4e5`) was
     wrong; `cast sig` gives `0xa444f5e9`. Fixed in `Deploy.s.sol`.
  2. The Registry address literal needed its EIP-55 checksum
     (`0x6971878D08a820dCd2ac83a879752788aDE4F6C5`). Fixed in `Deploy.s.sol`.
  3. A duplicate `envOr` overload (`uint64` vs `uint256`) was ambiguous after
     argument-dependent lookup; the `uint64` overload was removed and the
     caller casts. Fixed in `ScriptBase.sol` / `Deploy.s.sol`.
- Linter warnings (informational, not errors): `forge build` flags the
  `Funded`/`Withdrawn` events as emitted after an external call. That is
  intentional — the events report the post-call vault balance.

## 5. Test results

`forge test` — **30 passed, 0 failed** (run 2026-12-07, Foundry 1.9.0):

- Acceptance: valid call + quota deduction, exact-quota boundary, second call
  while quota remains, multi-call deducts once, accepted-event contents.
- Rejections (each asserting `false` AND zero quota deducted): caller
  mismatch, wrong chain ID, empty call list, unauthorized sender (allowlist
  on), invalid target, invalid selector, calldata < 4 bytes, disallowed
  second call in a multi-call, quota exceeded by 1 wei, quota runs out on the
  second call, zero-quota sender (the Account C shape), fee too high, fee too
  low, gas limit too high, outside time window (before start and after end).
- Time window: accepts inside the window, accepts when no window configured.
- ERC-165: the three Registry probes + a negative control; selector check.
- Funding: `fund()` + `lockedBalance()` against a mock Registry; withdrawal.
- Access control: non-owner cannot set policy or fund; ownership transfer.

One test failed on the first run and caught a real bug:
`testWithdrawReducesLockedBalance` failed with "MockRegistry: transfer failed"
because `PharosSponsor` had no `receive()` function, so the Registry's
withdrawal ETH transfer to it reverted. Fixed by adding `receive() external
payable {}` to the contract; all 30 tests pass after the fix.

## 6. What still needs the account pack before any live test can run

1. The **A/B/C account pack** from Pharos (registration submitted 2026-12-07
   with the address-pack option; accounts arrive pre-activated). No private
   keys exist in this repo and none should ever be added.
2. The **reference application address** (not published anywhere found; needed
   as `TARGET_APP` and for boundary tests B/C). Interface known:
   `run(uint256)` / `ping()`, `run(0)` reverts.
3. **A funded deployer wallet** on Atlantic (PHRS for deployment gas + the
   sponsor vault funding). Deployment and funding scripts are ready
   (`script/Deploy.s.sol`, `script/Fund.s.sol`) but have only been
   compile-checked, never executed.
4. **`contextFlags` bit semantics** — undocumented everywhere found; the
   contract ignores the field. If Pharos publishes the semantics, add a flags
   check in `willPay` and re-test.
5. **Starter-kit provenance confirmation** via the Pharos Discord (the kit is
   under a personal account, not the PharosNetwork org, and is not linked from
   the challenge page).
6. **Live verification of the rejected-but-included question**: the challenge
   page says a rejected transaction that is included on-chain "may charge gas
   to the sender", while the proposal says a rejected transaction is never
   included and charges nothing. Settle empirically with the warmup's
   rejected-tx experiment once accounts arrive (see DOCS-RESEARCH.md §6.3).
