// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ReferenceShareVault, IERC20Minimal} from "../../src/vault/ReferenceShareVault.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

/// @dev A token whose transfer functions move balances and end the call with configurable
///      return data: nothing, a full word, or a single byte; or fail without return data.
contract ConfigurableReturnERC20 is MockERC20 {
    /// 0: return nothing. 1: return the word `word`. 2: return one byte 0x01. 3: revert with no
    /// data.
    uint256 public mode;
    uint256 public word = 1;

    function set(uint256 mode_, uint256 word_) external {
        mode = mode_;
        word = word_;
    }

    function _finish() private view {
        uint256 m = mode;
        uint256 w = word;
        assembly {
            switch m
            case 0 { return(0, 0) }
            case 1 {
                mstore(0, w)
                return(0, 32)
            }
            case 2 {
                mstore8(0, 1)
                return(0, 1)
            }
            default { revert(0, 0) }
        }
    }

    function transfer(address to, uint256 amount) public override returns (bool) {
        super.transfer(to, amount);
        _finish();
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        super.transferFrom(from, to, amount);
        _finish();
        return true;
    }
}

/// @notice How the vault treats the result of a token call: success with no return data or with
///         the word 1 is accepted; a failed call, a word other than 1 and return data shorter
///         than a word are rejected.
contract VaultAssetCallsTest is Test {
    ReferenceShareVault internal vault;
    ConfigurableReturnERC20 internal token;
    address internal constant MANAGER = address(0xAA11);
    address internal constant ALICE = address(0xA1);

    function setUp() public {
        token = new ConfigurableReturnERC20();
        vault = new ReferenceShareVault(IERC20Minimal(address(token)), MANAGER, 1 hours);
        token.mint(ALICE, 1e30);
        token.mint(MANAGER, 1e30);
        vm.prank(ALICE);
        token.approve(address(vault), type(uint256).max);
        vm.prank(MANAGER);
        token.approve(address(vault), type(uint256).max);
    }

    function _roundTrip() internal {
        vm.prank(ALICE);
        uint256 shares = vault.deposit(1_000e6, ALICE);
        vm.prank(MANAGER);
        vault.deploy(400e6);
        vm.prank(MANAGER);
        vault.recall(400e6);
        vm.prank(ALICE);
        vault.redeem(shares, ALICE);
    }

    function test_tokenWithoutReturnValue_isAccepted() public {
        token.set(0, 0);
        _roundTrip();
        assertEq(vault.totalSupply(), 0);
    }

    function test_tokenReturningTrue_isAccepted() public {
        token.set(1, 1);
        _roundTrip();
        assertEq(vault.totalSupply(), 0);
    }

    function test_tokenReturningFalse_isRejected() public {
        token.set(1, 0);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.deposit(1_000e6, ALICE);
    }

    function test_tokenReturningAnotherWord_isRejected() public {
        token.set(1, 2);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.deposit(1_000e6, ALICE);
    }

    function test_tokenReturningShortData_isRejected() public {
        token.set(2, 0);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.deposit(1_000e6, ALICE);
    }

    function test_failedTokenCall_isRejected() public {
        vm.prank(ALICE);
        token.approve(address(vault), 0);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.deposit(1_000e6, ALICE);
    }

    function test_tokenCallFailingWithoutData_isRejected() public {
        vm.prank(ALICE);
        uint256 shares = vault.deposit(1_000e6, ALICE);
        token.set(3, 0);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.deposit(1_000e6, ALICE);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.redeem(shares, ALICE);
    }

    function test_pushIsCheckedToo() public {
        vm.prank(ALICE);
        uint256 shares = vault.deposit(1_000e6, ALICE);
        token.set(1, 0);
        vm.prank(ALICE);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.redeem(shares, ALICE);
        vm.prank(MANAGER);
        vm.expectRevert(ReferenceShareVault.AssetTransferFailed.selector);
        vault.deploy(1e6);
    }
}
