// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "../contracts/PharosSponsor.sol";
import "../contracts/ISponsor.sol";
import "../contracts/ISponsorRegistry.sol";

/// @notice Minimal Foundry cheatcode interface, defined locally because forge-std
///         could not be installed in this environment (its git clone failed on
///         network). Only the cheatcodes this test file uses are declared.
/// @dev Cheatcode address: address(uint160(uint256(keccak256("hevm cheat code")))).
interface Vm {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function prank(address msgSender) external;
    function startPrank(address msgSender) external;
    function stopPrank() external;
    function warp(uint256 newTimestamp) external;
    function deal(address account, uint256 newBalance) external;
    function expectRevert(bytes calldata revertData) external;
    function expectRevert(bytes4 revertData) external;
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
}

/// @notice Tiny assertion base, replacing forge-std's Test for this repo.
abstract contract TestBase {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function assertTrue(bool condition, string memory message) internal pure {
        require(condition, message);
    }

    function assertFalse(bool condition, string memory message) internal pure {
        require(!condition, message);
    }

    function assertEq(uint256 a, uint256 b, string memory message) internal pure {
        require(a == b, message);
    }

    function assertEq(address a, address b, string memory message) internal pure {
        require(a == b, message);
    }

    function assertEq(bytes4 a, bytes4 b, string memory message) internal pure {
        require(a == b, message);
    }

    function assertEq(bool a, bool b, string memory message) internal pure {
        require(a == b, message);
    }
}

/// @notice Stand-in for the SponsorRegistry: holds deposits per sponsor and
///         honours withdrawals. It does NOT implement the Registry's ERC-165
///         probes (those live in the real Registry); the probe behaviour of
///         PharosSponsor itself is tested directly in testSupportsInterfaceProbes.
contract MockRegistry is ISponsorRegistry {
    mapping(address => uint256) public locked;

    function lockFor(address sponsor) external payable override {
        locked[sponsor] += msg.value;
    }

    function lockedBalanceOf(address sponsor) external view override returns (uint256) {
        return locked[sponsor];
    }

    function withdraw(uint256 amount) external override {
        require(locked[msg.sender] >= amount, "MockRegistry: insufficient locked balance");
        locked[msg.sender] -= amount;
        (bool ok, ) = msg.sender.call{value: amount}("");
        require(ok, "MockRegistry: transfer failed");
    }

    mapping(address => uint256) public maxGasPriceOf;
    function setMaxGasPrice(uint256 p) external override { maxGasPriceOf[msg.sender] = p; }
    function claim() external override {}
    receive() external payable {}
}

/// @notice A dummy target contract whose selectors stand in for the reference
///         application's run(uint256) / ping() during policy tests. willPay only
///         inspects `to`/`data`, it never calls the target, so the target's code
///         is irrelevant here - only its address and the calldata matter.
contract DummyTarget {
    function run(uint256 input) external pure returns (uint256) {
        require(input != 0, "DummyTarget: input must be positive");
        return input;
    }

    function ping() external pure returns (bool) {
        return true;
    }
}

contract PharosSponsorTest is TestBase {
    PharosSponsor internal sponsor;
    MockRegistry internal registry;
    DummyTarget internal target;

    address internal owner = address(this);
    address internal sender = address(0xBEEF);
    address internal stranger = address(0xDEAD);

    uint256 internal constant GAS_LIMIT = 100_000;
    uint256 internal constant MAX_FEE = 1 gwei;
    uint256 internal constant COST = GAS_LIMIT * MAX_FEE; // 1e14 wei = 0.0001 PHRS

    bytes4 internal constant RUN_SELECTOR = DummyTarget.run.selector;
    bytes4 internal constant PING_SELECTOR = DummyTarget.ping.selector;

    function setUp() public {
        registry = new MockRegistry();
        sponsor = new PharosSponsor(address(registry), owner);
        target = new DummyTarget();

        sponsor.setAllowedTarget(address(target), true);
        sponsor.setAllowedSelector(address(target), RUN_SELECTOR, true);
        sponsor.setAllowedSelector(address(target), PING_SELECTOR, true);
        sponsor.setQuota(sender, 1 ether);
    }

    // -- helpers ---------------------------------------------------------------

    function _ctx(
        address sender_,
        address to_,
        bytes memory data_,
        uint256 gasLimit_,
        uint256 maxFee_
    ) internal view returns (ISponsor.PaymentContext memory) {
        ISponsor.Call[] memory calls = new ISponsor.Call[](1);
        calls[0] = ISponsor.Call({to: to_, value: 0, data: data_});
        return ISponsor.PaymentContext({
            chainId: block.chainid,
            sender: sender_,
            nonce: 0,
            effectivePriorityFeePerGas: 0,
            gasLimit: uint64(gasLimit_),
            maxFeePerGas: maxFee_,
            calls: calls,
            payerData: ""
        });
    }

    function _validCtx() internal view returns (ISponsor.PaymentContext memory) {
        return _ctx(sender, address(target), abi.encodeWithSelector(RUN_SELECTOR, uint256(1)), GAS_LIMIT, MAX_FEE);
    }

    /// @dev willPay must be invoked with the sender as msg.sender - that is how
    ///      the node calls it during 0x53 validation.
    function _willPayAs(ISponsor.PaymentContext memory ctx, address caller) internal returns (bool) {
        vm.prank(caller);
        return sponsor.willPay(ctx);
    }

    // -- acceptance paths ------------------------------------------------------

    function testAcceptsValidCallAndDeductsQuota() public {
        bool ok = _willPayAs(_validCtx(), sender);
        assertTrue(ok, "valid sponsored call must be accepted");
        assertEq(sponsor.spentWei(sender), COST, "quota must be deducted by gasLimit * maxFeePerGas");
        assertEq(sponsor.remainingQuota(sender), 1 ether - COST, "remaining quota must drop by the cost");
    }

    function testAcceptsWhenQuotaExactlyEqualsCost() public {
        sponsor.setQuota(sender, COST);
        bool ok = _willPayAs(_validCtx(), sender);
        assertTrue(ok, "quota exactly equal to cost must be accepted");
        assertEq(sponsor.remainingQuota(sender), 0, "remaining quota must be zero");
    }

    function testAcceptsSecondCallWhileQuotaRemains() public {
        assertTrue(_willPayAs(_validCtx(), sender), "first call must be accepted");
        assertTrue(_willPayAs(_validCtx(), sender), "second call must be accepted while quota remains");
        assertEq(sponsor.spentWei(sender), 2 * COST, "spending must accumulate across calls");
    }

    function testAcceptsMultiCallAndDeductsOnce() public {
        ISponsor.Call[] memory calls = new ISponsor.Call[](2);
        calls[0] = ISponsor.Call({
            to: address(target),
            value: 0,
            data: abi.encodeWithSelector(RUN_SELECTOR, uint256(1))
        });
        calls[1] = ISponsor.Call({
            to: address(target),
            value: 0,
            data: abi.encodeWithSelector(PING_SELECTOR)
        });
        ISponsor.PaymentContext memory ctx = ISponsor.PaymentContext({
            chainId: block.chainid,
            sender: sender,
            nonce: 0,
            effectivePriorityFeePerGas: 0,
            gasLimit: uint64(GAS_LIMIT),
            maxFeePerGas: MAX_FEE,
            calls: calls,
            payerData: ""
        });
        assertTrue(_willPayAs(ctx, sender), "multi-call with all-allowed calls must be accepted");
        assertEq(sponsor.spentWei(sender), COST, "multi-call must deduct the cost once, not per call");
    }

    function testAcceptedEventCarriesCostAndRemainingQuota() public {
        vm.recordLogs();
        assertTrue(_willPayAs(_validCtx(), sender), "valid call must be accepted");
        Vm.Log[] memory logs = vm.getRecordedLogs();
        bytes32 acceptedTopic = keccak256(
            "SponsorshipAccepted(address,address,bytes4,uint256,uint256)"
        );
        bool found;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics.length > 0 && logs[i].topics[0] == acceptedTopic) {
                found = true;
                (uint256 cost, uint256 remaining) = abi.decode(logs[i].data, (uint256, uint256));
                assertEq(cost, COST, "event cost must equal gasLimit * maxFeePerGas");
                assertEq(remaining, 1 ether - COST, "event remaining quota must match state");
            }
        }
        assertTrue(found, "SponsorshipAccepted event must be emitted");
    }

    // -- rejection: identity / shape -------------------------------------------

    function testRejectsCallerMismatch() public {
        // Called directly without pranking the sender: msg.sender is this test
        // contract, not ctx.sender. The protocol path always has msg.sender ==
        // ctx.sender, so a direct call must not move quota.
        bool ok = sponsor.willPay(_validCtx());
        assertFalse(ok, "direct call with msg.sender != ctx.sender must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    function testRejectsWrongChainId() public {
        ISponsor.PaymentContext memory ctx = _validCtx();
        ctx.chainId = block.chainid + 1;
        assertFalse(_willPayAs(ctx, sender), "wrong chainId must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    function testRejectsEmptyCallList() public {
        ISponsor.PaymentContext memory ctx = ISponsor.PaymentContext({
            chainId: block.chainid,
            sender: sender,
            nonce: 0,
            effectivePriorityFeePerGas: 0,
            gasLimit: uint64(GAS_LIMIT),
            maxFeePerGas: MAX_FEE,
            calls: new ISponsor.Call[](0),
            payerData: ""
        });
        assertFalse(_willPayAs(ctx, sender), "empty call list must be rejected");
    }

    function testRejectsUnauthorizedSenderWhenAllowlistEnabled() public {
        sponsor.setSenderAllowlistEnabled(true);
        sponsor.setAllowedSender(sender, true);
        assertFalse(
            _willPayAs(_validCtx(), stranger),
            "sender not on the allowlist must be rejected when the allowlist is on"
        );
        // The sender in ctx is `sender` (allowlisted), but the CALLER is the
        // stranger - this hits the caller-mismatch guard first, which is also a
        // rejection. Build the ctx for the stranger to test the allowlist itself.
        ISponsor.PaymentContext memory ctx = _ctx(
            stranger,
            address(target),
            abi.encodeWithSelector(RUN_SELECTOR, uint256(1)),
            GAS_LIMIT,
            MAX_FEE
        );
        assertFalse(_willPayAs(ctx, stranger), "unlisted sender must be rejected by the allowlist");
        assertEq(sponsor.spentWei(stranger), 0, "rejection must not deduct quota");
    }

    function testAcceptsAnySenderWhenAllowlistDisabled() public {
        sponsor.setQuota(stranger, 1 ether);
        ISponsor.PaymentContext memory ctx = _ctx(
            stranger,
            address(target),
            abi.encodeWithSelector(RUN_SELECTOR, uint256(1)),
            GAS_LIMIT,
            MAX_FEE
        );
        assertTrue(_willPayAs(ctx, stranger), "any sender with quota must be accepted while allowlist is off");
    }

    // -- rejection: allowlist ---------------------------------------------------

    function testRejectsInvalidTarget() public {
        address other = address(0x1234);
        ISponsor.PaymentContext memory ctx = _ctx(
            sender,
            other,
            abi.encodeWithSelector(RUN_SELECTOR, uint256(1)),
            GAS_LIMIT,
            MAX_FEE
        );
        assertFalse(_willPayAs(ctx, sender), "non-allowlisted target must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    function testRejectsInvalidSelector() public {
        bytes4 unknownSelector = bytes4(0xdeadbeef);
        ISponsor.PaymentContext memory ctx = _ctx(
            sender,
            address(target),
            abi.encodeWithSelector(unknownSelector, uint256(1)),
            GAS_LIMIT,
            MAX_FEE
        );
        assertFalse(_willPayAs(ctx, sender), "non-allowlisted selector must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    function testRejectsCalldataShorterThanSelector() public {
        ISponsor.PaymentContext memory ctx = _ctx(sender, address(target), bytes(""), GAS_LIMIT, MAX_FEE);
        assertFalse(_willPayAs(ctx, sender), "calldata shorter than 4 bytes has no selector and must be rejected");
    }

    function testRejectsSecondCallWhenItIsNotAllowlisted() public {
        ISponsor.Call[] memory calls = new ISponsor.Call[](2);
        calls[0] = ISponsor.Call({
            to: address(target),
            value: 0,
            data: abi.encodeWithSelector(RUN_SELECTOR, uint256(1))
        });
        calls[1] = ISponsor.Call({
            to: address(0x1234),
            value: 0,
            data: abi.encodeWithSelector(RUN_SELECTOR, uint256(1))
        });
        ISponsor.PaymentContext memory ctx = ISponsor.PaymentContext({
            chainId: block.chainid,
            sender: sender,
            nonce: 0,
            effectivePriorityFeePerGas: 0,
            gasLimit: uint64(GAS_LIMIT),
            maxFeePerGas: MAX_FEE,
            calls: calls,
            payerData: ""
        });
        assertFalse(_willPayAs(ctx, sender), "multi-call with any disallowed call must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    // -- rejection: quota -------------------------------------------------------

    function testRejectsWhenQuotaExceededByOneWei() public {
        sponsor.setQuota(sender, COST - 1);
        assertFalse(_willPayAs(_validCtx(), sender), "quota one wei short of cost must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    function testRejectsWhenQuotaRunsOut() public {
        sponsor.setQuota(sender, COST);
        assertTrue(_willPayAs(_validCtx(), sender), "first call within quota must be accepted");
        assertFalse(_willPayAs(_validCtx(), sender), "second call after quota exhaustion must be rejected");
        assertEq(sponsor.spentWei(sender), COST, "spending must stop at the quota");
    }

    function testRejectsZeroQuotaSender() public {
        // A zero-quota sender is the on-chain shape of the challenge's Account C
        // (unauthorized account): every sponsored attempt is rejected, nothing is
        // consumed.
        ISponsor.PaymentContext memory ctx = _ctx(
            stranger,
            address(target),
            abi.encodeWithSelector(RUN_SELECTOR, uint256(1)),
            GAS_LIMIT,
            MAX_FEE
        );
        assertFalse(_willPayAs(ctx, stranger), "zero-quota sender must be rejected");
        assertEq(sponsor.spentWei(stranger), 0, "zero-quota sender must spend nothing");
    }

    // -- rejection: fee caps / gas limit ----------------------------------------

    function testRejectsFeeTooHigh() public {
        sponsor.setFeeCaps(0, 1 gwei, 5_000_000);
        ISponsor.PaymentContext memory ctx = _ctx(
            sender,
            address(target),
            abi.encodeWithSelector(RUN_SELECTOR, uint256(1)),
            GAS_LIMIT,
            2 gwei
        );
        assertFalse(_willPayAs(ctx, sender), "maxFeePerGas above the cap must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    function testRejectsFeeTooLow() public {
        sponsor.setFeeCaps(1 gwei, 1_000 gwei, 5_000_000);
        ISponsor.PaymentContext memory ctx = _ctx(
            sender,
            address(target),
            abi.encodeWithSelector(RUN_SELECTOR, uint256(1)),
            GAS_LIMIT,
            0.5 gwei
        );
        assertFalse(_willPayAs(ctx, sender), "maxFeePerGas below the floor must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    function testRejectsGasLimitTooHigh() public {
        sponsor.setFeeCaps(0, 1_000 gwei, 50_000);
        ISponsor.PaymentContext memory ctx = _ctx(
            sender,
            address(target),
            abi.encodeWithSelector(RUN_SELECTOR, uint256(1)),
            100_000,
            MAX_FEE
        );
        assertFalse(_willPayAs(ctx, sender), "gasLimit above the cap must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejection must not deduct quota");
    }

    // -- rejection: time window ---------------------------------------------------

    function testRejectsOutsideTimeWindow() public {
        // Foundry's default block.timestamp is 1; set a window in the future.
        sponsor.setTimeWindow(1_000, 2_000);
        assertFalse(_willPayAs(_validCtx(), sender), "call before the window opens must be rejected");
        vm.warp(2_001);
        assertFalse(_willPayAs(_validCtx(), sender), "call after the window closes must be rejected");
        assertEq(sponsor.spentWei(sender), 0, "rejections must not deduct quota");
    }

    function testAcceptsInsideTimeWindow() public {
        sponsor.setTimeWindow(1_000, 2_000);
        vm.warp(1_500);
        assertTrue(_willPayAs(_validCtx(), sender), "call inside the window must be accepted");
    }

    function testAcceptsWhenNoWindowConfigured() public {
        sponsor.setTimeWindow(0, 0);
        assertTrue(_willPayAs(_validCtx(), sender), "call with no window configured must be accepted");
    }

    // -- ERC-165 funding gate -----------------------------------------------------

    function testSupportsInterfaceProbes() public {
        // The exact three probes SponsorRegistry runs at lock()/lockFor() time,
        // plus a negative control. If any of these is wrong, the Registry refuses
        // to fund this sponsor at all.
        assertTrue(sponsor.supportsInterface(0x01ffc9a7), "ERC165 itself must be supported");
        assertFalse(sponsor.supportsInterface(0xffffffff), "0xffffffff must NOT be supported");
        assertTrue(sponsor.supportsInterface(0x1e0cf379), "ISponsor (willPay) must be supported");
        assertFalse(sponsor.supportsInterface(0x12345678), "arbitrary interface must NOT be supported");
    }

    function testWillPaySelectorIs0x1e0cf379() public {
        assertEq(ISponsor.willPay.selector, bytes4(0x1e0cf379), "willPay selector must be 0x1e0cf379");
        assertEq(
            sponsor.supportsInterface(0x1e0cf379),
            true,
            "ISponsor interface id equals the willPay selector and must be supported"
        );
    }

    // -- funding ------------------------------------------------------------------

    function testFundAndLockedBalance() public {
        vm.deal(address(this), 10 ether);
        sponsor.fund{value: 2 ether}();
        assertEq(sponsor.lockedBalance(), 2 ether, "lockedBalance must reflect the deposit");
        assertEq(registry.lockedBalanceOf(address(sponsor)), 2 ether, "registry vault must hold the deposit");
    }

    function testWithdrawReducesLockedBalance() public {
        vm.deal(address(this), 10 ether);
        sponsor.fund{value: 2 ether}();
        sponsor.withdraw(1 ether);
        assertEq(sponsor.lockedBalance(), 1 ether, "withdrawal must reduce the locked balance");
    }

    // -- access control -------------------------------------------------------------

    function testOnlyOwnerCanSetPolicy() public {
        vm.prank(stranger);
        vm.expectRevert(PharosSponsor.NotOwner.selector);
        sponsor.setQuota(sender, 5 ether);
    }

    function testOnlyOwnerCanFund() public {
        vm.deal(stranger, 1 ether);
        vm.prank(stranger);
        vm.expectRevert(PharosSponsor.NotOwner.selector);
        sponsor.fund{value: 1 ether}();
    }

    function testTransferOwnership() public {
        sponsor.transferOwnership(stranger);
        assertEq(sponsor.owner(), stranger, "owner must change");
        vm.expectRevert(PharosSponsor.NotOwner.selector);
        sponsor.setQuota(sender, 5 ether);
    }
}
