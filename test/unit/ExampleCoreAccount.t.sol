// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ExampleCoreAccount} from "../../src/examples/ExampleCoreAccount.sol";
import {ICoreWriter} from "../../src/interfaces/ICoreWriter.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";
import {MockCoreWriter} from "./CoreActionSender.t.sol";

/// @notice The contract-account example against mocked system contracts: owner gating, the bytes
///         of each action, and reads at the perp index of the asset and the margin of its dex.
contract ExampleCoreAccountTest is Test {
    address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333333;
    address internal constant OWNER = address(0xA11CE);
    uint32 internal constant BUILDER_ASSET = 700_002; // dex 60, market 2
    ExampleCoreAccount internal account;

    function setUp() public {
        vm.etch(CORE_WRITER, address(new MockCoreWriter()).code);
        account = new ExampleCoreAccount(OWNER);
        address self = address(account);
        vm.mockCall(R.CORE_USER_EXISTS, abi.encode(self), abi.encode(true));
        vm.mockCall(R.L1_BLOCK_NUMBER, bytes(""), abi.encode(uint64(123)));
        vm.mockCall(
            R.SPOT_BALANCE, abi.encode(self, uint64(0)), abi.encode(uint64(46e8), uint64(0), uint64(0))
        );
        vm.mockCall(R.WITHDRAWABLE, abi.encode(self), abi.encode(uint64(5e6)));
        // Margin of dex 60 and the position at perp index 600002.
        vm.mockCall(
            R.ACCOUNT_MARGIN_SUMMARY,
            abi.encode(uint32(60), self),
            abi.encode(int64(13_970_000), uint64(900_000), uint64(13_500_000), int64(470_000))
        );
        vm.mockCall(
            R.POSITION2,
            abi.encode(self, uint32(600_002)),
            abi.encode(int64(130), uint64(13_500_000), int64(900_000), uint32(15), true)
        );
    }

    function _expectAction(bytes memory action) internal {
        vm.expectEmit(true, false, false, true, CORE_WRITER);
        emit ICoreWriter.RawAction(address(account), action);
    }

    function test_snapshot_readsBuilderMarketAtItsIndexAndDex() public view {
        ExampleCoreAccount.Snapshot memory s = account.snapshot(BUILDER_ASSET, 0);
        assertTrue(s.exists);
        assertEq(s.l1Block, 123);
        assertEq(s.spotTotal, 46e8);
        assertEq(s.withdrawable, 5e6);
        assertEq(s.accountValue, 13_970_000);
        assertEq(s.szi, 130);
        assertEq(s.leverage, 15);
        assertTrue(s.isIsolated);
    }

    function test_actions_emitEncoderBytesAsTheContract() public {
        vm.startPrank(OWNER);
        _expectAction(C.encodeLimitOrder(BUILDER_ASSET, true, 105e6, 13e8, false, C.Tif.Ioc, 7));
        account.limitOrder(BUILDER_ASSET, true, 105e6, 13e8, false, C.Tif.Ioc, 7);
        _expectAction(C.encodeCancelByCloid(3, 7));
        account.cancelByCloid(3, 7);
        _expectAction(C.encodeUsdClassTransfer(20e6, true));
        account.usdClassTransfer(20e6, true);
        _expectAction(C.encodeDexUsdcTransfer(address(account), 0, 60, 14e6));
        account.dexUsdcTransfer(0, 60, 14e6);
        _expectAction(C.encodeSpotSend(OWNER, 0, 1e8));
        account.spotSend(OWNER, 0, 1e8);
        _expectAction(C.encodeSetAbstraction(address(account), C.Abstraction.UnifiedAccount));
        account.setAbstraction(C.Abstraction.UnifiedAccount);
        bytes memory raw = C.encodeSendAsset(address(account), address(0), C.SPOT_DEX, 152, 1452, 15e8);
        _expectAction(raw);
        account.sendRaw(raw);
        vm.stopPrank();
    }

    function test_sendRawAndObserve_logsTheRead() public {
        bytes memory action = C.encodeUsdClassTransfer(5e6, true);
        vm.expectEmit(false, false, false, true, address(account));
        emit ExampleCoreAccount.Observed(true, BUILDER_ASSET, 0, account.snapshot(BUILDER_ASSET, 0));
        vm.prank(OWNER);
        account.sendRawAndObserve(action, BUILDER_ASSET, 0);
    }

    function test_onlyOwner() public {
        vm.expectRevert(ExampleCoreAccount.NotOwner.selector);
        account.observe(0, 0);
        vm.expectRevert(ExampleCoreAccount.NotOwner.selector);
        account.sendRaw(hex"01");
        vm.expectRevert(ExampleCoreAccount.NotOwner.selector);
        account.usdClassTransfer(1, true);
        vm.expectRevert(ExampleCoreAccount.NotOwner.selector);
        account.sweep();
    }

    function test_constructor_rejectsZeroOwner() public {
        vm.expectRevert(ExampleCoreAccount.ZeroOwner.selector);
        new ExampleCoreAccount(address(0));
    }

    function test_sweep_sendsNativeBalanceToOwner() public {
        vm.deal(address(account), 3 ether);
        vm.prank(OWNER);
        account.sweep();
        assertEq(OWNER.balance, 3 ether);
        assertEq(address(account).balance, 0);
    }
}
