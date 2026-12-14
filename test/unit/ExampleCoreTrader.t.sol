// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ExampleCoreTrader} from "../../src/examples/ExampleCoreTrader.sol";
import {ICoreWriter} from "../../src/interfaces/ICoreWriter.sol";
import {CoreActionCodec as C} from "../../src/CoreActionCodec.sol";
import {CoreRead as R} from "../../src/CoreRead.sol";
import {MockCoreWriter} from "./CoreActionSender.t.sol";

/// @notice Runs the README example end to end against mocked system contracts.
contract ExampleCoreTraderTest is Test {
    address internal constant CORE_WRITER = 0x3333333333333333333333333333333333333333;
    ExampleCoreTrader internal trader;

    function setUp() public {
        vm.etch(CORE_WRITER, address(new MockCoreWriter()).code);
        trader = new ExampleCoreTrader();
        vm.mockCall(R.CORE_USER_EXISTS, abi.encode(address(trader)), abi.encode(true));
        R.PerpAssetInfo memory info = R.PerpAssetInfo({
            coin: "BTC", marginTableId: 56, szDecimals: 5, maxLeverage: 40, onlyIsolated: false
        });
        vm.mockCall(R.PERP_ASSET_INFO, abi.encode(uint32(0)), abi.encode(info));
        // 47115.3 with szDecimals 5 -> raw 471153.
        vm.mockCall(R.ORACLE_PX, abi.encode(uint32(0)), abi.encode(uint64(471_153)));
    }

    function test_buyAtOracle_emitsValidOrder() public {
        // 47115.3 * 1.001 = 47162.4153 -> floored to five significant figures: 47162.
        uint64 expectedPx = 47_162e8;
        vm.expectEmit(true, false, false, true, CORE_WRITER);
        emit ICoreWriter.RawAction(
            address(trader), C.encodeLimitOrder(0, true, expectedPx, 50_000_000, false, C.Tif.Ioc, 0)
        );
        uint64 px = trader.buyAtOracle(0, 50_000, 10);
        assertEq(px, expectedPx);
    }

    function test_buyAtOracle_requiresCoreAccount() public {
        vm.mockCall(R.CORE_USER_EXISTS, abi.encode(address(trader)), abi.encode(false));
        vm.expectRevert(ExampleCoreTrader.AccountNotOnCore.selector);
        trader.buyAtOracle(0, 1, 10);
    }

    function test_onlyOwner() public {
        vm.prank(address(0xBAD));
        vm.expectRevert(ExampleCoreTrader.NotOwner.selector);
        trader.fundPerp(1);
    }

    function test_tryOraclePx() public {
        (bool ok, uint64 px) = trader.tryOraclePx(0);
        assertTrue(ok);
        assertEq(px, 471_153);
        (ok, px) = trader.tryOraclePx(7); // nothing mocked for index 7
        assertFalse(ok);
        assertEq(px, 0);
    }
}
