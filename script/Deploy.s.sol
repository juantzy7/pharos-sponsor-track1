// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./ScriptBase.sol";
import "../contracts/PharosSponsor.sol";

/// @title Deploy PharosSponsor to Pharos Atlantic Testnet
/// @notice Deploys the sponsor contract and applies the initial policy. Nothing
///         is deployed by preparing this script - deployment happens only when
///         someone runs `forge script` with --broadcast and a funded key.
///
/// @dev Configuration (all via environment variables; defaults are the Atlantic
///      values from DOCS-RESEARCH.md):
///        PHAROS_REGISTRY   SponsorRegistry address (default: Atlantic Registry
///                          0x6971878d08a820dcd2ac83a879752788ade4f6c5)
///        SPONSOR_OWNER     Owner of the sponsor (default: the broadcasting account)
///        TARGET_APP        Reference/target app address to allowlist
///                          (default: zero - set it once the reference app address
///                          is published; the deploy does NOT fail without it, but
///                          willPay will reject everything until a target is set)
///        TARGET_SELECTOR   Function selector to allowlist, as a 4-byte hex string
///                          is NOT supported by envOr - pass it as uint256
///                          (default: run(uint256) = 0x41b6c4e5 - see note below)
///        MIN_FEE_PER_GAS   Minimum accepted maxFeePerGas, wei (default: 0)
///        MAX_FEE_PER_GAS   Maximum accepted maxFeePerGas, wei (default: 1000 gwei)
///        MAX_GAS_LIMIT     Maximum accepted gasLimit (default: 5000000)
///        WINDOW_START      Permitted-window start, unix seconds (default: 0 = none)
///        WINDOW_END        Permitted-window end, unix seconds (default: 0 = none)
///        SENDER_ALLOWLIST  "true" to enable the sender allowlist (default: false)
///
///      NOTE on TARGET_SELECTOR: run(uint256) = bytes4(keccak256("run(uint256)"))
///      = 0xa444f5e9. Verify with: cast sig "run(uint256)".
///      The script allows exactly ONE target+selector pair at deploy time; add
///      more afterwards with `cast send <sponsor> "setAllowedTarget(address,bool)"`
///      / `setAllowedSelector(address,bytes4,bool)`.
///
///      Run (dry run first - no broadcast, no transaction):
///        forge script script/Deploy.s.sol:DeployPharosSponsor \
///          --rpc-url https://atlantic.dplabs-internal.com
///      Then deploy for real:
///        forge script script/Deploy.s.sol:DeployPharosSponsor \
///          --rpc-url https://atlantic.dplabs-internal.com \
///          --account <your-cast-wallet> --sender <address> --broadcast
///      NEVER put a private key in a file or an environment variable in this repo.
contract DeployPharosSponsor is ScriptBase {
    // Atlantic SponsorRegistry (verified on-chain 2026-12-06).
    address internal constant ATLANTIC_REGISTRY = 0x6971878D08a820dCd2ac83a879752788aDE4F6C5;
    // run(uint256) selector, verified with `cast sig "run(uint256)"`.
    uint256 internal constant RUN_SELECTOR_UINT = 0xa444f5e9;

    function run() external returns (address sponsorAddress) {
        address registry = vm.envOr("PHAROS_REGISTRY", ATLANTIC_REGISTRY);
        address owner = vm.envOr("SPONSOR_OWNER", msg.sender);
        address targetApp = vm.envOr("TARGET_APP", address(0));
        uint256 selectorUint = vm.envOr("TARGET_SELECTOR", RUN_SELECTOR_UINT);
        uint256 minFee = vm.envOr("MIN_FEE_PER_GAS", uint256(0));
        uint256 maxFee = vm.envOr("MAX_FEE_PER_GAS", uint256(1_000 gwei));
        uint256 maxGas = vm.envOr("MAX_GAS_LIMIT", uint256(5_000_000));
        uint64 windowStart = uint64(vm.envOr("WINDOW_START", uint256(0)));
        uint64 windowEnd = uint64(vm.envOr("WINDOW_END", uint256(0)));
        bool senderAllowlist = vm.envOr("SENDER_ALLOWLIST", false);

        vm.startBroadcast();

        PharosSponsor sponsor = new PharosSponsor(registry, owner);
        sponsor.setFeeCaps(minFee, maxFee, maxGas);
        sponsor.setTimeWindow(windowStart, windowEnd);
        if (senderAllowlist) {
            sponsor.setSenderAllowlistEnabled(true);
        }
        if (targetApp != address(0)) {
            sponsor.setAllowedTarget(targetApp, true);
            sponsor.setAllowedSelector(targetApp, bytes4(uint32(selectorUint)), true);
        }

        vm.stopBroadcast();
        sponsorAddress = address(sponsor);
    }
}
