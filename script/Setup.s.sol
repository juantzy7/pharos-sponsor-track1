// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./ScriptBase.sol";
import "../contracts/PharosSponsor.sol";
import "../contracts/ReferenceApp.sol";

/// @title Post-deploy setup for PharosSponsor (one broadcast)
/// @notice Run AFTER Deploy.s.sol, with the same owner key (account A).
///         In one broadcast it:
///           1. uses TARGET_APP if set, otherwise deploys contracts/ReferenceApp.sol
///              (the documented run/ping interface) as the boundary-test target;
///           2. allowlists that target + the run(uint256) selector;
///           3. sets quota for accounts A and B, and explicitly zeroes C
///              (C is the unauthorized / zero-quota boundary account);
///           4. funds the sponsor vault via fund() -> Registry.lockFor(),
///              which is also where the Registry ERC-165 probes run.
///         Funding only takes effect from the NEXT block (Registry reads the
///         vault at block N-1), so wait one block before sponsored txs.
///
/// @dev Env vars:
///        SPONSOR_ADDRESS  deployed PharosSponsor (REQUIRED)
///        TARGET_APP       official reference app, if Pharos supplied one
///                         (default: zero = deploy our ReferenceApp)
///        ACCOUNT_A/B/C    issued accounts (defaults: cohort_23 pack, 2026-12-13)
///        QUOTA_A_WEI      default 0.01 ether
///        QUOTA_B_WEI      default 0.01 ether
///        FUND_AMOUNT_WEI  default 0.05 ether (0 = skip funding)
///      Quota is an accounting cap deducted upfront as gasLimit*maxFeePerGas,
///      not locked funds. Check the live base fee first
///      (`cast base-fee --rpc-url https://atlantic.dplabs-internal.com`) and
///      raise the quotas if one sponsored tx would exceed them.
///      NEVER put a private key in a file or an environment variable in this repo.
contract SetupPharosSponsor is ScriptBase {
    address internal constant DEFAULT_A = 0x7AaA07D3B20f537bB81D53C170Aa6B532B6BD050;
    address internal constant DEFAULT_B = 0x538f522896B9342dC7090D36e95A06d5bE41d48A;
    address internal constant DEFAULT_C = 0xee49591eA858612C774aBdc823c60dB92aad3832;
    bytes4 internal constant RUN_SELECTOR = 0xa444f5e9; // run(uint256)

    function run() external returns (address sponsorAddress, address targetApp) {
        sponsorAddress = vm.envOr("SPONSOR_ADDRESS", address(0));
        require(sponsorAddress != address(0), "SetupPharosSponsor: set SPONSOR_ADDRESS");
        targetApp = vm.envOr("TARGET_APP", address(0));
        address accountA = vm.envOr("ACCOUNT_A", DEFAULT_A);
        address accountB = vm.envOr("ACCOUNT_B", DEFAULT_B);
        address accountC = vm.envOr("ACCOUNT_C", DEFAULT_C);
        uint256 quotaA = vm.envOr("QUOTA_A_WEI", uint256(0.01 ether));
        uint256 quotaB = vm.envOr("QUOTA_B_WEI", uint256(0.01 ether));
        uint256 fundAmount = vm.envOr("FUND_AMOUNT_WEI", uint256(0.05 ether));

        PharosSponsor sponsor = PharosSponsor(payable(sponsorAddress));

        vm.startBroadcast();
        if (targetApp == address(0)) {
            targetApp = address(new ReferenceApp());
        }
        sponsor.setAllowedTarget(targetApp, true);
        sponsor.setAllowedSelector(targetApp, RUN_SELECTOR, true);
        sponsor.setQuota(accountA, quotaA);
        sponsor.setQuota(accountB, quotaB);
        sponsor.setQuota(accountC, 0);
        if (fundAmount != 0) {
            sponsor.fund{value: fundAmount}();
        }
        vm.stopBroadcast();
    }
}
