// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Minimal Foundry script base, defined locally (no forge-std in this
///         repo - see BUILD-NOTES.md). Only the cheatcodes the scripts use.
interface ScriptVm {
    function startBroadcast() external;
    function stopBroadcast() external;
    function envOr(string calldata key, address defaultValue) external returns (address);
    function envOr(string calldata key, uint256 defaultValue) external returns (uint256);
    function envOr(string calldata key, bool defaultValue) external returns (bool);
}

abstract contract ScriptBase {
    ScriptVm internal constant vm = ScriptVm(address(uint160(uint256(keccak256("hevm cheat code")))));
}
