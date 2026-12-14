// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";

/// @notice Test-only extension of the vault that can be placed in an arbitrary accounting state.
/// @dev Used by the symbolic tests to prove inductive steps: "from any state, each operation
///      has exactly the specified effect".
contract VaultHarness is ReferenceShareVault {
    constructor(IERC20Minimal asset_, address manager_, uint256 maxReportAge_)
        ReferenceShareVault(asset_, manager_, maxReportAge_)
    {}

    function h_setState(uint256 idle, uint256 external_, uint256 supply, uint256 reportAt) external {
        idleAssets = idle;
        externalAssets = external_;
        totalSupply = supply;
        lastReportAt = reportAt;
    }

    function h_setBalance(address account, uint256 shares) external {
        balanceOf[account] = shares;
    }
}
