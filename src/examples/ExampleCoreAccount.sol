// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {CoreActionCodec} from "../CoreActionCodec.sol";
import {CoreActionSender} from "../CoreActionSender.sol";
import {CoreAssetIds} from "../CoreAssetIds.sol";
import {CoreRead} from "../CoreRead.sol";

/// @title ExampleCoreAccount
/// @notice A contract that is a HyperCore account: its owner makes it send CoreWriter actions and
///         it reads its own HyperCore state through the precompiles. Not audited and not meant
///         for production.
/// @dev The HyperCore account is this contract's address. Every action is owner-gated. `sweep`
///      and `sendRaw` let the owner recover whatever the contract holds on HyperEVM and on
///      HyperCore. A build of this contract sent the transactions of the contract-sender testnet
///      session recorded in docs/CONTRACT_SENDER.md.
contract ExampleCoreAccount {
    /// @notice The only address allowed to act through this contract.
    address public immutable owner;

    /// @notice HyperCore state of this contract as the read precompiles returned it in one call.
    /// @dev Values are passed through unscaled. `exists` is `coreUserExists`; `spotTotal` and
    ///      `spotHold` are the spot balance of `token`; `withdrawable` is precompile `0x803`;
    ///      `accountValue`, `marginUsed`, `ntlPos` and `rawUsd` are the margin summary of the
    ///      perp dex of `asset`; `szi`, `entryNtl`, `leverage` and `isIsolated` are the position
    ///      in `asset`; `l1Block` is the HyperCore block number.
    struct Snapshot {
        bool exists;
        uint64 l1Block;
        uint64 spotTotal;
        uint64 spotHold;
        uint64 withdrawable;
        int64 accountValue;
        uint64 marginUsed;
        uint64 ntlPos;
        int64 rawUsd;
        int64 szi;
        uint64 entryNtl;
        uint32 leverage;
        bool isIsolated;
    }

    /// @notice Emitted by `observe` and by `sendRawAndObserve` with what the contract read.
    /// @param afterAction True when the read follows a CoreWriter call of the same transaction.
    /// @param asset Asset id the position and margin summary refer to.
    /// @param token Token index the spot balance refers to.
    /// @param snapshot The values read.
    event Observed(bool afterAction, uint32 asset, uint64 token, Snapshot snapshot);

    /// @notice The caller is not the owner.
    error NotOwner();
    /// @notice A transfer of native HYPE to the owner failed.
    error SweepFailed();
    /// @notice The owner given to the constructor is the zero address.
    error ZeroOwner();

    /// @param owner_ The address allowed to act through this contract.
    constructor(address owner_) {
        if (owner_ == address(0)) revert ZeroOwner();
        owner = owner_;
    }

    /// @dev Reverts with `NotOwner` unless the caller is the owner.
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /// @notice Accepts native HYPE.
    receive() external payable {}

    /// @notice Reads this contract's HyperCore state.
    /// @param asset Perp asset id (default dex or builder-deployed).
    /// @param token Token index for the spot balance.
    /// @return s The values read. They are HyperCore state as of the start of the EVM block.
    function snapshot(uint32 asset, uint64 token) public view returns (Snapshot memory s) {
        address self = address(this);
        s.exists = CoreRead.coreUserExists(self);
        s.l1Block = CoreRead.l1BlockNumber();
        CoreRead.SpotBalance memory b = CoreRead.spotBalance(self, token);
        (s.spotTotal, s.spotHold) = (b.total, b.hold);
        s.withdrawable = CoreRead.withdrawable(self);
        (uint32 dex,) = CoreAssetIds.perpDexOfAssetId(asset);
        CoreRead.AccountMarginSummary memory m = CoreRead.accountMarginSummary(dex, self);
        (s.accountValue, s.marginUsed, s.ntlPos, s.rawUsd) =
        (m.accountValue, m.marginUsed, m.ntlPos, m.rawUsd);
        CoreRead.Position memory p = CoreRead.positionOfAsset(self, asset);
        (s.szi, s.entryNtl, s.leverage, s.isIsolated) = (p.szi, p.entryNtl, p.leverage, p.isIsolated);
    }

    /// @notice Reads this contract's HyperCore state inside a transaction and logs it.
    /// @param asset Perp asset id.
    /// @param token Token index for the spot balance.
    function observe(uint32 asset, uint64 token) external onlyOwner {
        emit Observed(false, asset, token, snapshot(asset, token));
    }

    /// @notice Sends an encoded action to CoreWriter.
    /// @param action Bytes produced by a `CoreActionCodec.encode*` function.
    function sendRaw(bytes calldata action) external onlyOwner {
        CoreActionSender.sendRaw(action);
    }

    /// @notice Sends an encoded action, then reads and logs the state in the same transaction.
    /// @dev The logged values do not include the effect of `action`: HyperCore processes it
    ///      after the EVM block.
    /// @param action Bytes produced by a `CoreActionCodec.encode*` function.
    /// @param asset Perp asset id for the read.
    /// @param token Token index for the read.
    function sendRawAndObserve(bytes calldata action, uint32 asset, uint64 token) external onlyOwner {
        CoreActionSender.sendRaw(action);
        emit Observed(true, asset, token, snapshot(asset, token));
    }

    /// @notice Places a limit order as this contract.
    /// @param asset Asset id.
    /// @param isBuy True for a buy.
    /// @param limitPx Limit price, wire format (human price times 10^8).
    /// @param sz Size, wire format (human size times 10^8).
    /// @param reduceOnly True for a reduce-only order.
    /// @param tif Time in force.
    /// @param cloid Client order id, or `CoreActionCodec.NO_CLOID`.
    function limitOrder(
        uint32 asset,
        bool isBuy,
        uint64 limitPx,
        uint64 sz,
        bool reduceOnly,
        CoreActionCodec.Tif tif,
        uint128 cloid
    ) external onlyOwner {
        CoreActionSender.limitOrder(asset, isBuy, limitPx, sz, reduceOnly, tif, cloid);
    }

    /// @notice Cancels an order of this contract by client order id.
    /// @param asset Asset id of the order.
    /// @param cloid Client order id.
    function cancelByCloid(uint32 asset, uint128 cloid) external onlyOwner {
        CoreActionSender.cancelByCloid(asset, cloid);
    }

    /// @notice Moves USDC between this contract's spot balance and its default-dex perp balance.
    /// @param ntl Amount in perp USD units (6 decimals).
    /// @param toPerp True for spot to perp.
    function usdClassTransfer(uint64 ntl, bool toPerp) external onlyOwner {
        CoreActionSender.usdClassTransfer(ntl, toPerp);
    }

    /// @notice Moves USDC between this contract's own balances: spot, default dex, builder dexes.
    /// @param sourceDex Perp dex index, or `CoreActionCodec.SPOT_DEX`.
    /// @param destinationDex Perp dex index, or `CoreActionCodec.SPOT_DEX`.
    /// @param usd Amount in perp USD units (6 decimals).
    function dexUsdcTransfer(uint32 sourceDex, uint32 destinationDex, uint64 usd) external onlyOwner {
        CoreActionSender.dexUsdcTransfer(sourceDex, destinationDex, usd);
    }

    /// @notice Sends a spot token from this contract's HyperCore balance.
    /// @param destination Recipient on HyperCore.
    /// @param token Token index.
    /// @param weiAmount Amount in HyperCore wei of the token.
    function spotSend(address destination, uint64 token, uint64 weiAmount) external onlyOwner {
        CoreActionSender.spotSend(destination, token, weiAmount);
    }

    /// @notice Sets the account mode of this contract.
    /// @param abstraction The mode.
    function setAbstraction(CoreActionCodec.Abstraction abstraction) external onlyOwner {
        CoreActionSender.setAbstraction(address(this), abstraction);
    }

    /// @notice Sends this contract's native HYPE on HyperEVM to the owner.
    function sweep() external onlyOwner {
        (bool ok,) = owner.call{value: address(this).balance}("");
        if (!ok) revert SweepFailed();
    }
}
