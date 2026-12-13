// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ISponsor - Pharos Atlantic native sponsorship interface
/// @notice Verified first-hand 2026-12-06 against the live Atlantic layout in the
///         challenge starter kit:
///         https://raw.githubusercontent.com/code-tsao/pharos-sponsored-tx-challenge-starter-kit/main/tracks/01-policy-contract/contracts/ISponsor.sol
/// @dev This is the LIVE Atlantic 8-field layout (campaign baseline v18.0). It DIFFERS
///      from the PharosNetwork EIP draft, which puts `gasLimit uint64` in slot 4 and
///      `maxPriorityFeePerGas` in slot 6. The live layout has `contextFlags uint64` in
///      slot 4 and `gasLimit uint256` in slot 5, with no priority-fee field at all.
///      Both layouts share the same canonical tuple type string, so both produce the
///      same willPay selector 0x1e0cf379 (verified with `cast sig`) - a contract
///      compiled against the draft layout would still be called, and would silently
///      misread gasLimit / maxFeePerGas. Build against THIS layout only.
interface ISponsor {
    struct Call {
        address to;
        uint256 value;
        bytes data;
    }

    struct PaymentContext {
        uint256 chainId;
        address sender;
        uint64 nonce;
        uint64 contextFlags;
        uint256 gasLimit;
        uint256 maxFeePerGas;
        Call[] calls;
        bytes payerData;
    }

    /// @notice Invoked by the node during 0x53 transaction validation, before the
    ///         target call executes. Called non-statically with the transaction sender
    ///         as msg.sender. Must return the canonical ABI encoding of `true`.
    /// @dev Stateful writes made here persist even if the sponsored call later
    ///      reverts - that is what makes in-willPay quota deduction sound. If this
    ///      call fails or returns false, the frame is rolled back and the transaction
    ///      is invalid (no receipt, no fee, no nonce increment).
    function willPay(PaymentContext calldata ctx) external returns (bool);
}
