// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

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
    /// @notice The only address allowed to act through this contract.
    address public immutable owner;

    /// @notice The caller is not the owner.
    error NotOwner();
    /// @notice This contract has no HyperCore account yet.
    error AccountNotOnCore();
    /// @notice The oracle price with slippage has no valid wire representation.
    error PriceUnavailable();

    /// @notice Sets the deployer as owner.
    constructor() {
        owner = msg.sender;
    }

    /// @dev Reverts with `NotOwner` unless the caller is the owner.
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /// @notice Places an immediate-or-cancel buy on the perp with asset id `asset` for `lots`
    ///         units of `10^-szDecimals`, at the oracle price plus `slippageBps`.
    /// @dev `asset` is the id used in orders: the index for a default-dex perp,
    ///      `100000 + dex * 10000 + index` for a builder-deployed perp. The reads take the perp
    ///      index derived from it; the order takes the asset id. Reverts with
    ///      `CoreAssetIds.NotAPerpAssetId` for a spot or outcome id.
    ///
    ///      The order is only submitted here. HyperCore processes it after the block is built
    ///      and may reject it; nothing in this transaction shows whether it filled.
    function buyAtOracle(uint32 asset, uint64 lots, uint16 slippageBps)
        external
        onlyOwner
        returns (uint64 limitPx)
    {
        // CoreWriter actions from an account that does not exist on HyperCore are dropped.
        if (!CoreRead.coreUserExists(address(this))) revert AccountNotOnCore();

        uint8 szDecimals = CoreRead.perpAssetInfoOfAsset(asset).szDecimals;

        // Raw precompile price (scaled by 10^(6 - szDecimals)) -> wire format (scaled by 10^8).
        uint64 oracleWire = CoreUnits.perpPxToWire(CoreRead.oraclePxOfAsset(asset), szDecimals);
        uint256 withSlippage = (uint256(oracleWire) * (10_000 + slippageBps)) / 10_000;
        if (withSlippage > type(uint64).max) revert PriceUnavailable();

        // Round down to a price HyperCore accepts (5 significant figures, decimal limit).
        limitPx = CoreUnits.floorWirePx(uint64(withSlippage), szDecimals, false);
        if (limitPx == 0) revert PriceUnavailable();

        CoreActionSender.limitOrderChecked({
            szDecimals: szDecimals,
            isSpot: false,
            asset: asset,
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

    /// @notice Reads the oracle price of perp index `perp` (not an asset id) without reverting
    ///         when the precompile fails.
    /// @dev A failed precompile call consumes the gas forwarded to it, so the call is given an
    ///      explicit gas limit. 20,000 is several times the documented cost of this read
    ///      (2000 + 65 * (32 + 32) = 6160 gas).
    function tryOraclePx(uint32 perp) external view returns (bool ok, uint64 px) {
        (bool success, bytes memory response) =
            CoreRead.rawReadBounded(CoreRead.ORACLE_PX, abi.encode(perp), 20_000, 32);
        return CoreRead.decodeUint64(success, response);
    }
}
