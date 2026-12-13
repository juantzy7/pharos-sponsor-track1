// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "../contracts/ReferenceApp.sol";

interface RefVm {
    function expectRevert(bytes calldata revertData) external;
}

contract ReferenceAppTest {
    RefVm internal constant vm = RefVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function testRunPositiveSucceedsAndCounts() public {
        ReferenceApp app = new ReferenceApp();
        require(app.run(1) == 1, "run(1) returns input");
        require(app.totalRuns() == 1, "totalRuns increments");
        require(app.runsOf(address(this)) == 1, "runsOf caller increments");
    }

    function testRunZeroReverts() public {
        ReferenceApp app = new ReferenceApp();
        vm.expectRevert(bytes("ReferenceApp: input must be positive"));
        app.run(0);
    }

    function testPing() public {
        ReferenceApp app = new ReferenceApp();
        require(app.ping(), "ping returns true");
    }
}
