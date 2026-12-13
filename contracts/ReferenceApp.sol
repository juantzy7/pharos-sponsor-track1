// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ReferenceApp - boundary-test target with the challenge interface
/// @notice Mirrors the documented reference-application interface
///         (`run(uint256) returns (uint256)`, `ping() returns (bool)`;
///         `run(0)` reverts, positive input succeeds) so the Track 1
///         boundary tests can run against a target we control if the
///         official reference-app address is not available. If Pharos
///         supplies the official address, prefer that target instead
///         (set TARGET_APP in script/Setup.s.sol) and say so in the README.
contract ReferenceApp {
    event Ran(address indexed caller, uint256 input, uint256 runs);

    uint256 public totalRuns;
    mapping(address => uint256) public runsOf;

    function run(uint256 input) external returns (uint256) {
        require(input != 0, "ReferenceApp: input must be positive");
        totalRuns += 1;
        runsOf[msg.sender] += 1;
        emit Ran(msg.sender, input, totalRuns);
        return input;
    }

    function ping() external pure returns (bool) {
        return true;
    }
}
