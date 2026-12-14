// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CoreActionCodec} from "../CoreActionCodec.sol";
import {CoreActionSender} from "../CoreActionSender.sol";
import {CoreRead} from "../CoreRead.sol";
import {CoreUnits} from "../CoreUnits.sol";

/// @title ExampleCoreTrader
/// @notice Illustrates how the libraries fit together. Not audited and not meant for production.
/// @dev The contract trades on HyperCore as itself: the HyperCore account is this contract's
///      address, which must already exist on HyperCore and hold margin there. Access control is
///      reduced to a single owner to keep the example short.
contract ExampleCoreTrader {
    address public immutable owner;

    error NotOwner();
    error AccountNotOnCore();
    error PriceUnavailable();

    constructor() {
        owner = msg.sender;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /// @notice Places an immediate-or-cancel buy on perp `perp` for `lots` units of
    ///         `10^-szDecimals`, at the oracle price plus `slippageBps`.
    /// @dev The order is only submitted here. HyperCore processes it after the block is built
    ///      and may reject it; nothing in this transaction shows whether it filled.
    function buyAtOracle(uint32 perp, uint64 lots, uint16 slippageBps)
        external
        onlyOwner
        returns (uint64 limitPx)
    {
        // CoreWriter actions from an account that does not exist on HyperCore are dropped.
        if (!CoreRead.coreUserExists(address(this))) revert AccountNotOnCore();

        uint8 szDecimals = CoreRead.perpAssetInfo(perp).szDecimals;

        // Raw precompile price (scaled by 10^(6 - szDecimals)) -> wire format (scaled by 10^8).
        uint64 oracleWire = CoreUnits.perpPxToWire(CoreRead.oraclePx(perp), szDecimals);
        uint256 withSlippage = (uint256(oracleWire) * (10_000 + slippageBps)) / 10_000;
        if (withSlippage > type(uint64).max) revert PriceUnavailable();

        // Round down to a price HyperCore accepts (5 significant figures, decimal limit).
        limitPx = CoreUnits.floorWirePx(uint64(withSlippage), szDecimals, false);
        if (limitPx == 0) revert PriceUnavailable();

        CoreActionSender.limitOrder({
            asset: perp,
            isBuy: true,
            limitPx: limitPx,
            sz: CoreUnits.lotsToWireSz(lots, szDecimals),
            reduceOnly: false,
            tif: CoreActionCodec.Tif.Ioc,
            cloid: CoreActionCodec.NO_CLOID
        });
    }

    /// @notice Moves `ntl` (raw USD units) from the spot balance to the perp balance.
    function fundPerp(uint64 ntl) external onlyOwner {
        CoreActionSender.usdClassTransfer(ntl, true);
    }

    /// @notice Reads a price without reverting when the precompile fails.
    /// @dev A failed precompile call consumes the gas forwarded to it, so the call is given an
    ///      explicit gas limit. 20,000 is several times the documented cost of this read
    ///      (2000 + 65 * (32 + 32) = 6160 gas).
    function tryOraclePx(uint32 perp) external view returns (bool ok, uint64 px) {
        (bool success, bytes memory response) = CoreRead.rawRead(CoreRead.ORACLE_PX, abi.encode(perp), 20_000);
        return CoreRead.decodeUint64(success, response);
    }
}
