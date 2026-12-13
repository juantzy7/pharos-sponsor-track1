// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./ISponsor.sol";
import "./ISponsorRegistry.sol";

/// @title PharosSponsor - policy-enforcing sponsor contract for Pharos native
///        sponsored transactions (type 0x53) on Atlantic Testnet.
/// @author juantzy7 - built for the "Build Gasless on Pharos" Developer Challenge,
///         Track 1: Sponsor Contract Security.
/// @notice This contract is an ORIGINAL implementation. It was written from the
///         protocol specification (PharosNetwork sponsored-transaction proposal) and
///         the live Atlantic PaymentContext layout verified first-hand in
///         ISponsor.sol. The starter kit's QuotaGuardSponsorTemplate.sol was NOT
///         read or copied; only its existence and the general policy pattern
///         (allowlist + per-sender budget + gas cap) described in the research notes
///         informed the feature list. Everything below - reason codes, the
///         caller-mismatch guard, time windows, minimum fee, sender allowlist,
///         multi-call handling, event schema - is this contract's own design.
///
/// @dev How sponsorship works here (see DOCS-RESEARCH.md §2, §6 for the full spec):
///      - The node calls willPay during 0x53 validation, BEFORE the target call,
///        with the transaction sender as msg.sender, non-statically, zero value.
///      - willPay must return canonical `true` (exactly 32 bytes, 0x01) and must not
///        SELFDESTRUCT in its frame, or the transaction is invalid.
///      - State writes made by an ACCEPTED willPay persist even if the sponsored
///        call later reverts. That is why quota is deducted inside willPay: the
///        deduction stands for reverting calls too (boundary test C behaviour).
///      - A REJECTED willPay rolls its frame back: no quota is consumed, no fee is
///        charged, the transaction is never included. (Consequence: rejection events
///        emitted here are only observable in direct/local calls; on a live 0x53
///        rejection the node discards the frame, including its logs.)
///      - Quota is accounted as an upfront worst case: cost = gasLimit * maxFeePerGas.
///        Actual settlement (gasUsed * effectiveGasPrice) is done by the Registry at
///        block level and is always <= the reserved amount.
///
/// @dev Funding gate (the reason ERC-165 matters): SponsorRegistry probes a contract
///      payer with STATICCALLs at lock()/lockFor() time and REQUIRES:
///        supportsInterface(0x01ffc9a7) == true   (ERC-165 itself)
///        supportsInterface(0xffffffff) == false
///        supportsInterface(0x1e0cf379) == true   (ISponsor / willPay selector)
///      Each probe must return exactly one canonical 32-byte bool. A sponsor that
///      fails any probe cannot be funded at all, so supportsInterface below is load
///      bearing, not decorative.
contract PharosSponsor is ISponsor {
    // ------------------------------------------------------------------------
    // Errors
    // ------------------------------------------------------------------------
    error NotOwner();
    error ZeroAddress();
    error RegistryNotSet();

    // ------------------------------------------------------------------------
    // Rejection reason codes (emitted with SponsorshipRejected)
    // ------------------------------------------------------------------------
    uint8 public constant REASON_CALLER_MISMATCH = 1;
    uint8 public constant REASON_WRONG_CHAIN = 2;
    uint8 public constant REASON_NO_CALLS = 3;
    uint8 public constant REASON_SENDER_NOT_ALLOWED = 4;
    uint8 public constant REASON_TARGET_NOT_ALLOWED = 5;
    uint8 public constant REASON_SELECTOR_NOT_ALLOWED = 6;
    uint8 public constant REASON_QUOTA_EXCEEDED = 7;
    uint8 public constant REASON_FEE_TOO_HIGH = 8;
    uint8 public constant REASON_FEE_TOO_LOW = 9;
    uint8 public constant REASON_GAS_LIMIT_TOO_HIGH = 10;
    uint8 public constant REASON_OUTSIDE_TIME_WINDOW = 11;

    // ------------------------------------------------------------------------
    // Events
    // ------------------------------------------------------------------------
    /// @notice Emitted when a sponsored transaction is accepted. `costWei` is the
    ///         upfront reservation (gasLimit * maxFeePerGas) deducted from the
    ///         sender's quota; it persists even if the target call later reverts.
    event SponsorshipAccepted(
        address indexed sender,
        address indexed target,
        bytes4 indexed selector,
        uint256 costWei,
        uint256 remainingQuotaWei
    );
    /// @notice Emitted when a sponsored transaction is rejected. On a live 0x53
    ///         rejection the node discards this frame's logs, so this event is
    ///         observable in direct calls / local simulation, not in finalized
    ///         rejected transactions.
    event SponsorshipRejected(
        address indexed sender,
        address indexed target,
        bytes4 indexed selector,
        uint8 reason
    );
    event QuotaSet(address indexed sender, uint256 quotaWei);
    event TargetAllowed(address indexed target, bool allowed);
    event SelectorAllowed(address indexed target, bytes4 indexed selector, bool allowed);
    event SenderAllowed(address indexed sender, bool allowed);
    event SenderAllowlistEnabled(bool enabled);
    event FeeCapsUpdated(uint256 minFeePerGas, uint256 maxFeePerGas, uint256 maxGasLimit);
    event TimeWindowUpdated(uint64 windowStart, uint64 windowEnd);
    event Funded(uint256 amountWei, uint256 lockedBalanceWei);
    event Withdrawn(uint256 amountWei, uint256 lockedBalanceWei);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    // ------------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------------
    address public owner;
    ISponsorRegistry public registry;

    /// @notice Minimum accepted maxFeePerGas (0 = no floor).
    uint256 public minFeePerGas;
    /// @notice Maximum accepted maxFeePerGas. Must be <= the Registry vault's
    ///         max_gasprice or the node rejects the transaction on funding grounds
    ///         before willPay is even reached.
    uint256 public maxFeePerGasCap;
    /// @notice Maximum accepted gasLimit.
    uint256 public maxGasLimit;

    /// @notice Permitted-transaction time window (unix seconds). Both zero means
    ///         "no window configured". windowEnd == 0 with windowStart != 0 means
    ///         "from windowStart onwards".
    uint64 public windowStart;
    uint64 public windowEnd;

    /// @notice When true, only senders in `allowedSender` may be sponsored.
    ///         When false (default), any sender with quota may be sponsored.
    bool public senderAllowlistEnabled;

    mapping(address => bool) public allowedTarget;
    mapping(address => mapping(bytes4 => bool)) public allowedSelector;
    mapping(address => bool) public allowedSender;

    /// @notice Total sponsorship budget per sender, in wei.
    mapping(address => uint256) public quotaWei;
    /// @notice Wei already reserved by accepted willPay calls, per sender.
    mapping(address => uint256) public spentWei;

    // ------------------------------------------------------------------------
    // Construction / ownership
    // ------------------------------------------------------------------------
    constructor(address registry_, address owner_) {
        if (registry_ == address(0) || owner_ == address(0)) revert ZeroAddress();
        registry = ISponsorRegistry(registry_);
        owner = owner_;
        // Sensible Atlantic-testnet defaults; the owner can tighten them.
        minFeePerGas = 0;
        maxFeePerGasCap = 1_000 gwei;
        maxGasLimit = 5_000_000;
        emit OwnershipTransferred(address(0), owner_);
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    // ------------------------------------------------------------------------
    // ERC-165 - REQUIRED for SponsorRegistry funding (see contract docs above)
    // ------------------------------------------------------------------------
    /// @notice Answers the Registry's deposit-time probes:
    ///         0x01ffc9a7 (ERC165) -> true, 0x1e0cf379 (ISponsor) -> true,
    ///         0xffffffff -> false, anything else -> false.
    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a7 || interfaceId == 0x1e0cf379;
    }

    // ------------------------------------------------------------------------
    // willPay - the sponsorship decision (LIVE Atlantic PaymentContext layout)
    // ------------------------------------------------------------------------
    /// @notice The 0x53 validation hook. The node calls this with the transaction
    ///         sender as msg.sender; a direct ordinary call from anyone else is
    ///         rejected (CALLER_MISMATCH) so quota can only move on the protocol
    ///         path. All policy checks run before any state change, so a rejection
    ///         consumes no quota. On acceptance the upfront cost
    ///         (gasLimit * maxFeePerGas) is deducted from the sender's quota and the
    ///         deduction persists even if the target call reverts.
    /// @dev effectivePriorityFeePerGas is not separately capped; maxFeePerGas is.
    ///      in every public source found (see README "Still unknown"). If Pharos
    ///      publishes the semantics, add a flags check here and bump the version.
    function willPay(PaymentContext calldata ctx) external override returns (bool) {
        // The protocol always invokes willPay with the sender as caller. A direct
        // call from any other address is outside the 0x53 validation path and
        // must not be able to move quota. (A naive `msg.sender == registry`
        // check would break protocol calls - the caller here is the sender.)
        if (msg.sender != ctx.sender) {
            return _reject(ctx, REASON_CALLER_MISMATCH);
        }
        if (ctx.chainId != block.chainid) {
            return _reject(ctx, REASON_WRONG_CHAIN);
        }
        if (ctx.calls.length == 0) {
            return _reject(ctx, REASON_NO_CALLS);
        }
        if (senderAllowlistEnabled && !allowedSender[ctx.sender]) {
            return _reject(ctx, REASON_SENDER_NOT_ALLOWED);
        }
        if (!_insideTimeWindow()) {
            return _reject(ctx, REASON_OUTSIDE_TIME_WINDOW);
        }
        if (ctx.maxFeePerGas > maxFeePerGasCap) {
            return _reject(ctx, REASON_FEE_TOO_HIGH);
        }
        if (ctx.maxFeePerGas < minFeePerGas) {
            return _reject(ctx, REASON_FEE_TOO_LOW);
        }
        if (ctx.gasLimit > maxGasLimit) {
            return _reject(ctx, REASON_GAS_LIMIT_TOO_HIGH);
        }

        // Every call in the transaction must be allowlisted (the node builds
        // exactly one call, but the interface allows more - check all of them).
        for (uint256 i = 0; i < ctx.calls.length; i++) {
            Call calldata call_ = ctx.calls[i];
            if (!allowedTarget[call_.to]) {
                return _reject(ctx, REASON_TARGET_NOT_ALLOWED);
            }
            if (call_.data.length < 4) {
                return _reject(ctx, REASON_SELECTOR_NOT_ALLOWED);
            }
            bytes4 selector = bytes4(call_.data[:4]);
            if (!allowedSelector[call_.to][selector]) {
                return _reject(ctx, REASON_SELECTOR_NOT_ALLOWED);
            }
        }

        // Upfront worst-case reservation. Guard the multiplication: with the
        // fee/gas caps above the product is bounded in practice, but a direct
        // overflow would otherwise silently wrap the cost down.
        if (ctx.maxFeePerGas != 0 && ctx.gasLimit > type(uint256).max / ctx.maxFeePerGas) {
            return _reject(ctx, REASON_QUOTA_EXCEEDED);
        }
        uint256 cost = ctx.gasLimit * ctx.maxFeePerGas;
        if (spentWei[ctx.sender] + cost > quotaWei[ctx.sender]) {
            return _reject(ctx, REASON_QUOTA_EXCEEDED);
        }

        spentWei[ctx.sender] += cost;
        Call calldata first = ctx.calls[0];
        emit SponsorshipAccepted(
            ctx.sender,
            first.to,
            bytes4(first.data[:4]),
            cost,
            quotaWei[ctx.sender] - spentWei[ctx.sender]
        );
        return true;
    }

    function _insideTimeWindow() internal view returns (bool) {
        if (windowStart == 0 && windowEnd == 0) return true;
        if (block.timestamp < windowStart) return false;
        if (windowEnd != 0 && block.timestamp > windowEnd) return false;
        return true;
    }

    /// @dev Emits the rejection event and returns false. The first call (if any)
    ///      is used for the indexed target/selector so the event is still
    ///      attributable when the failure is about the call list itself.
    function _reject(PaymentContext calldata ctx, uint8 reason) internal returns (bool) {
        address target = ctx.calls.length > 0 ? ctx.calls[0].to : address(0);
        bytes4 selector = ctx.calls.length > 0 && ctx.calls[0].data.length >= 4
            ? bytes4(ctx.calls[0].data[:4])
            : bytes4(0);
        emit SponsorshipRejected(ctx.sender, target, selector, reason);
        return false;
    }

    // ------------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------------
    /// @notice Quota still available to a sender (quota minus already-reserved).
    function remainingQuota(address sender) external view returns (uint256) {
        uint256 quota = quotaWei[sender];
        uint256 spent = spentWei[sender];
        return quota > spent ? quota - spent : 0;
    }

    /// @notice The vault balance backing this sponsor in the SponsorRegistry.
    ///         This is the natural before/after read for the quota-exhaustion
    ///         boundary test, alongside remainingQuota(sender).
    function lockedBalance() external view returns (uint256) {
        return registry.lockedBalanceOf(address(this));
    }

    /// @notice Accept plain ETH transfers. Required because Registry.withdraw
    ///         sends the withdrawn PHRS back to this contract; without a
    ///         receive function every withdrawal would revert.
    receive() external payable {}

    // ------------------------------------------------------------------------
    // Funding (owner only) - deposits go through the Registry's ERC-165 probes
    // ------------------------------------------------------------------------
    /// @notice Deposit PHRS into this sponsor's Registry vault. The Registry
    ///         probes supportsInterface at this point; this call reverts if the
    ///         probes fail (i.e. if this contract were ever deployed in a form
    ///         that does not answer them correctly).
    function fund() external payable onlyOwner {
        registry.lockFor{value: msg.value}(address(this));
        emit Funded(msg.value, registry.lockedBalanceOf(address(this)));
    }

    /// @notice Withdraw locked funds back through the Registry. Note: withdrawals
    ///         do NOT depend on interface support (per the proposal), and a
    ///         pending withdrawal blocks new sponsorship until it clears, so do
    ///         not withdraw mid-challenge.
    /// @notice Set this sponsor's Registry vault gas-price cap. Admission
    ///         rejects any sponsored tx whose maxFeePerGas exceeds it, and
    ///         the default cap is 0, so this must be set before funding
    ///         can admit anything. Raising it also raises the water level.
    function setVaultMaxGasPrice(uint256 priceWei) external onlyOwner {
        registry.setMaxGasPrice(priceWei);
    }

    function withdraw(uint256 amount) external onlyOwner {
        registry.withdraw(amount);
        emit Withdrawn(amount, registry.lockedBalanceOf(address(this)));
    }

    // ------------------------------------------------------------------------
    // Owner policy administration
    // ------------------------------------------------------------------------
    function setRegistry(address registry_) external onlyOwner {
        if (registry_ == address(0)) revert ZeroAddress();
        registry = ISponsorRegistry(registry_);
    }

    function setAllowedTarget(address target, bool allowed) external onlyOwner {
        allowedTarget[target] = allowed;
        emit TargetAllowed(target, allowed);
    }

    function setAllowedSelector(address target, bytes4 selector, bool allowed) external onlyOwner {
        allowedSelector[target][selector] = allowed;
        emit SelectorAllowed(target, selector, allowed);
    }

    function setAllowedSender(address sender, bool allowed) external onlyOwner {
        allowedSender[sender] = allowed;
        emit SenderAllowed(sender, allowed);
    }

    function setSenderAllowlistEnabled(bool enabled) external onlyOwner {
        senderAllowlistEnabled = enabled;
        emit SenderAllowlistEnabled(enabled);
    }

    function setQuota(address sender, uint256 quota) external onlyOwner {
        quotaWei[sender] = quota;
        emit QuotaSet(sender, quota);
    }

    function setFeeCaps(uint256 minFee, uint256 maxFee, uint256 maxGas) external onlyOwner {
        minFeePerGas = minFee;
        maxFeePerGasCap = maxFee;
        maxGasLimit = maxGas;
        emit FeeCapsUpdated(minFee, maxFee, maxGas);
    }

    /// @notice Set the permitted window. (0, 0) disables the window entirely.
    function setTimeWindow(uint64 start, uint64 end) external onlyOwner {
        windowStart = start;
        windowEnd = end;
        emit TimeWindowUpdated(start, end);
    }
}
