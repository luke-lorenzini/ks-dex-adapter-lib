// SPDX-License-Identifier: GPL-3.0-only
pragma solidity ^0.8.0;

import './IBoltPool.sol';

import '../../libraries/CalldataDecoder.sol';
import '../../libraries/TokenHelper.sol';

/// @notice Swaps through a Bolt EVM Outpost liquidity pool. `tokenIn` is one of the pool's quote
/// tokens and `tokenOut` its base token. The pool sends the base to `recipient` first, then calls
/// `swapCallback` here, which pays the quote it is owed.
contract BoltAdapter is IBoltSwapCallback {
  using TokenHelper for address;
  using CalldataDecoder for bytes;

  error InvalidDataLength();
  error UnexpectedCallback();

  /// @dev Transient slot holding the pool of the swap in progress. The callback pays only that
  /// pool, but the pool is whatever `data` names, so the adapter must not hold funds between calls.
  bytes32 private constant POOL_SLOT = keccak256('BoltAdapter.pool');

  /// @dev `data` is `abi.encode(pool)`. No min out here: the router checks the route's minimum.
  /// `tokenOut` is not checked: the pool only ever sends its base token.
  function executeBolt(
    bytes calldata data,
    uint256 amountIn,
    address tokenIn,
    address,
    address recipient
  ) external payable returns (uint256 amountUnused, uint256 amountOut) {
    if (data.length != 32) revert InvalidDataLength();

    address pool = data.decodeAddress(0);

    bytes32 slot = POOL_SLOT;
    assembly ('memory-safe') {
      tstore(slot, pool)
    }

    (amountOut,,,) = IBoltPool(pool).swap(tokenIn, amountIn, 0, recipient, '');

    assembly ('memory-safe') {
      tstore(slot, 0)
    }
  }

  function swapCallback(address quoteToken_, uint256 quoteOwed_, uint256, bytes calldata) external {
    bytes32 slot = POOL_SLOT;
    address pool;
    assembly ('memory-safe') {
      pool := tload(slot)
    }
    if (msg.sender != pool) revert UnexpectedCallback();

    quoteToken_.safeTransfer(msg.sender, quoteOwed_);
  }
}
