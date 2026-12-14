// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockERC20} from "./MockERC20.sol";

/// @notice ERC-20 with a transfer hook: on every transfer it makes one call chosen by the test,
///         as a token with callbacks (for example ERC-777) would let an attacker do.
contract ReentrantERC20 is MockERC20 {
    address public hookTarget;
    bytes public hookData;
    bool public lastHookSucceeded;
    bytes public lastHookReturn;

    function h_setHook(address target, bytes calldata data) external {
        hookTarget = target;
        hookData = data;
    }

    function _hook() internal {
        if (hookTarget == address(0)) return;
        address target = hookTarget;
        hookTarget = address(0);
        (lastHookSucceeded, lastHookReturn) = target.call(hookData);
    }

    function transfer(address to, uint256 amount) public override returns (bool) {
        _hook();
        return super.transfer(to, amount);
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        _hook();
        return super.transferFrom(from, to, amount);
    }
}
