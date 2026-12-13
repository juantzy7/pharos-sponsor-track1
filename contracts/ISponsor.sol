// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ISponsor - Pharos Atlantic native sponsorship interface
/// @notice Verified first-hand 2026-12-06 against the live Atlantic layout in the
///         challenge starter kit:
///         https://raw.githubusercontent.com/code-tsao/pharos-sponsored-tx-challenge-starter-kit/main/tracks/01-policy-contract/contracts/ISponsor.sol
/// @dev Layout per starter kit Atlantic v0.19.0: gasLimit uint64 slot 4,
///      maxFeePerGas slot 5, effectivePriorityFeePerGas slot 6.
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
        uint64 gasLimit;
        uint256 maxFeePerGas;
        uint256 effectivePriorityFeePerGas;
        Call[] calls;
        bytes payerData;
    }

    /// @notice Invoked by the node during 0x53 transaction validation, before the
    ///         target call executes. Called non-statically with the transaction sender
    ///         as msg.sender. Must return the canonical ABI encoding of `true`.
    /// @dev Stateful writes made here persist even if the sponsored call later
    ///      reverts - that is what makes in-willPay quota deduction sound. If this
    ///      call fails or returns false, the frame is rolled back and the transaction
    ///      is declined at execution: the transaction is still included with a
    ///      failed receipt and the sender pays its gas (observed on-chain).
    function willPay(PaymentContext calldata ctx) external returns (bool);
}
