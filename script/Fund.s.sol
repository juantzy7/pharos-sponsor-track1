// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./ScriptBase.sol";
import "../contracts/PharosSponsor.sol";

/// @title Fund PharosSponsor in the SponsorRegistry
/// @notice Sends PHRS to the deployed sponsor's Registry vault via its fund()
///         function, which calls Registry.lockFor(address(this)). This is the
///         step where the Registry runs its ERC-165 probes against the sponsor
///         (supportsInterface 0x01ffc9a7 == true, 0xffffffff == false,
///         0x1e0cf379 == true) - if the probes fail, this transaction reverts
///         and nothing is funded.
///
/// @dev Configuration via environment variables:
///        SPONSOR_ADDRESS  Deployed PharosSponsor address (REQUIRED - no default)
///        FUND_AMOUNT_WEI  PHRS to deposit, in wei (default: 0.1 ether)
///
///      The vault must satisfy the funding water level before any sponsored
///      transaction is accepted (see DOCS-RESEARCH.md §2): lock_balance must
///      cover min(M*G*P, 2^256-1) with no pending withdrawal, and top-ups only
///      take effect from the NEXT block. Fund generously and fund early.
///
///      Dry run:
///        SPONSOR_ADDRESS=0x... forge script script/Fund.s.sol:FundPharosSponsor \
///          --rpc-url https://atlantic.dplabs-internal.com
///      Fund for real:
///        SPONSOR_ADDRESS=0x... FUND_AMOUNT_WEI=100000000000000000 \
///          forge script script/Fund.s.sol:FundPharosSponsor \
///          --rpc-url https://atlantic.dplabs-internal.com \
///          --account <your-cast-wallet> --sender <address> --broadcast
///      NEVER put a private key in a file or an environment variable in this repo.
contract FundPharosSponsor is ScriptBase {
    function run() external {
        address sponsorAddress = vm.envOr("SPONSOR_ADDRESS", address(0));
        require(sponsorAddress != address(0), "FundPharosSponsor: set SPONSOR_ADDRESS");
        uint256 amount = vm.envOr("FUND_AMOUNT_WEI", uint256(0.1 ether));

        vm.startBroadcast();
        PharosSponsor(payable(sponsorAddress)).fund{value: amount}();
        vm.stopBroadcast();
    }
}
