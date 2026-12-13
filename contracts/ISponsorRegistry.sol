// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ISponsorRegistry - minimal SponsorRegistry interface (subset)
/// @notice Only the functions this sponsor needs: funding via lockFor, the
///         locked-balance read, and withdrawal. The full Registry ABI is not
///         published; see DOCS-RESEARCH.md §2-§3.
interface ISponsorRegistry {
    function lockFor(address sponsor) external payable;
    function lockedBalanceOf(address sponsor) external view returns (uint256);
    function withdraw(uint256 amount) external;
    function setMaxGasPrice(uint256 maxGasPrice) external;
    function maxGasPriceOf(address sponsor) external view returns (uint256);
    function claim() external;
}
