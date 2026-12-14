// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ShareMath} from "./ShareMath.sol";

/// @notice The subset of ERC-20 used by the vault.
interface IERC20Minimal {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// @title ReferenceShareVault
/// @notice A minimal share vault whose total value is the assets it holds plus a value held
///         elsewhere (for example on HyperCore) that a manager reports.
/// @dev This contract exists to demonstrate machine-checked accounting properties. It is a
///      reference, it has not been audited, and it is not intended for production use as is.
///
///      Model:
///        - `idleAssets` is the amount of the asset token the vault accounts for as held by
///          itself. It changes only through the functions below, so tokens sent directly to the
///          contract are ignored and cannot move the share price.
///        - `externalAssets` is the value held outside the contract, as last reported by the
///          manager. The manager is trusted to report honestly; the proofs cover the accounting
///          given a report, not the truth of the report.
///        - `totalAssets() = idleAssets + externalAssets`.
///
///      Shares are internal balances with a `transfer` function. The contract is not a complete
///      ERC-20 or ERC-4626 implementation.
contract ReferenceShareVault {
    /// @notice The asset token.
    IERC20Minimal public immutable asset;
    /// @notice The account that moves assets out of and into the vault and reports their value.
    address public immutable manager;
    /// @notice Maximum age of the external value report for deposits and redemptions.
    uint256 public immutable maxReportAge;

    /// @notice Upper bound on `totalAssets()`. Together with the cap on the share supply enforced in
    ///         `deposit`, it keeps every conversion inside the supported range of `ShareMath`.
    uint256 public constant MAX_TOTAL_ASSETS = type(uint112).max;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    uint256 public idleAssets;
    uint256 public externalAssets;
    uint256 public lastReportAt;

    bool private _entered;

    event Deposit(address indexed sender, address indexed receiver, uint256 assets, uint256 shares);
    event Redeem(address indexed owner, address indexed receiver, uint256 shares, uint256 assets);
    event Transfer(address indexed from, address indexed to, uint256 shares);
    event Report(uint256 externalAssets);
    event Deployed(uint256 assets);
    event Recalled(uint256 assets);

    error NotManager();
    error ZeroAddress();
    error AssetNotContract();
    error ZeroShares();
    error StaleReport();
    error TotalAssetsCapExceeded();
    error ShareSupplyCapExceeded();
    error InsufficientShares();
    error InsufficientIdleAssets();
    error InsufficientExternalAssets();
    error AssetTransferFailed();
    error Reentrancy();

    /// @dev Rejects re-entry into any state-changing function, for example from a token with
    ///      transfer hooks. State is also updated before every token transfer.
    modifier nonReentrant() {
        if (_entered) revert Reentrancy();
        _entered = true;
        _;
        _entered = false;
    }

    modifier onlyManager() {
        if (msg.sender != manager) revert NotManager();
        _;
    }

    constructor(IERC20Minimal asset_, address manager_, uint256 maxReportAge_) {
        if (address(asset_) == address(0) || manager_ == address(0)) revert ZeroAddress();
        // A call to an address without code succeeds and returns nothing, which `_callAsset` would
        // accept as a successful transfer.
        if (address(asset_).code.length == 0) revert AssetNotContract();
        asset = asset_;
        manager = manager_;
        maxReportAge = maxReportAge_;
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    function totalAssets() public view returns (uint256) {
        return idleAssets + externalAssets;
    }

    /// @notice Shares that a deposit of `assets` would mint now.
    function previewDeposit(uint256 assets) public view returns (uint256) {
        return ShareMath.toShares(assets, totalAssets(), totalSupply);
    }

    /// @notice Assets that a redemption of `shares` would pay now.
    function previewRedeem(uint256 shares) public view returns (uint256) {
        return ShareMath.toAssets(shares, totalAssets(), totalSupply);
    }

    // ---------------------------------------------------------------------
    // Depositor functions
    // ---------------------------------------------------------------------

    /// @notice Deposits `assets` from the caller and mints shares to `receiver`.
    /// @dev Reverts if the deposit would mint zero shares, so a depositor never pays for nothing.
    function deposit(uint256 assets, address receiver) external nonReentrant returns (uint256 shares) {
        if (receiver == address(0)) revert ZeroAddress();
        _requireFreshReport();
        uint256 assetsBefore = totalAssets();
        if (assetsBefore + assets > MAX_TOTAL_ASSETS) revert TotalAssetsCapExceeded();

        shares = ShareMath.toShares(assets, assetsBefore, totalSupply);
        if (shares == 0) revert ZeroShares();
        // Keeps every later conversion inside the supported range of ShareMath, so that shares can
        // always be redeemed.
        if (totalSupply + shares > ShareMath.MAX_AMOUNT) revert ShareSupplyCapExceeded();

        idleAssets += assets;
        totalSupply += shares;
        balanceOf[receiver] += shares;

        emit Deposit(msg.sender, receiver, assets, shares);
        emit Transfer(address(0), receiver, shares);
        _pull(msg.sender, assets);
    }

    /// @notice Burns `shares` of the caller and pays the corresponding assets to `receiver`.
    /// @dev Pays from idle assets only and reverts if they do not cover the payment.
    function redeem(uint256 shares, address receiver) external nonReentrant returns (uint256 assets) {
        if (receiver == address(0)) revert ZeroAddress();
        _requireFreshReport();
        if (shares > balanceOf[msg.sender]) revert InsufficientShares();

        assets = ShareMath.toAssets(shares, totalAssets(), totalSupply);
        if (assets > idleAssets) revert InsufficientIdleAssets();

        balanceOf[msg.sender] -= shares;
        totalSupply -= shares;
        idleAssets -= assets;

        emit Redeem(msg.sender, receiver, shares, assets);
        emit Transfer(msg.sender, address(0), shares);
        _push(receiver, assets);
    }

    /// @notice Transfers `shares` from the caller to `to`.
    function transfer(address to, uint256 shares) external nonReentrant returns (bool) {
        if (to == address(0)) revert ZeroAddress();
        if (shares > balanceOf[msg.sender]) revert InsufficientShares();
        balanceOf[msg.sender] -= shares;
        balanceOf[to] += shares;
        emit Transfer(msg.sender, to, shares);
        return true;
    }

    // ---------------------------------------------------------------------
    // Manager functions
    // ---------------------------------------------------------------------

    /// @notice Sets the value of the assets held outside the vault.
    function report(uint256 newExternalAssets) external nonReentrant onlyManager {
        if (idleAssets + newExternalAssets > MAX_TOTAL_ASSETS) revert TotalAssetsCapExceeded();
        externalAssets = newExternalAssets;
        lastReportAt = block.timestamp;
        emit Report(newExternalAssets);
    }

    /// @notice Moves `assets` from the vault to the manager. `totalAssets()` is unchanged.
    function deploy(uint256 assets) external nonReentrant onlyManager {
        if (assets > idleAssets) revert InsufficientIdleAssets();
        // With nothing held outside, the external value is known exactly at this moment.
        if (externalAssets == 0) lastReportAt = block.timestamp;
        idleAssets -= assets;
        externalAssets += assets;
        emit Deployed(assets);
        _push(manager, assets);
    }

    /// @notice Moves `assets` from the manager back to the vault. `totalAssets()` is unchanged.
    function recall(uint256 assets) external nonReentrant onlyManager {
        if (assets > externalAssets) revert InsufficientExternalAssets();
        externalAssets -= assets;
        idleAssets += assets;
        emit Recalled(assets);
        _pull(manager, assets);
    }

    // ---------------------------------------------------------------------
    // Internal
    // ---------------------------------------------------------------------

    function _requireFreshReport() internal view {
        if (externalAssets != 0 && block.timestamp - lastReportAt > maxReportAge) revert StaleReport();
    }

    function _pull(address from, uint256 amount) internal {
        _callAsset(abi.encodeCall(IERC20Minimal.transferFrom, (from, address(this), amount)));
    }

    function _push(address to, uint256 amount) internal {
        _callAsset(abi.encodeCall(IERC20Minimal.transfer, (to, amount)));
    }

    /// @dev Accepts tokens that return true and tokens that return nothing.
    function _callAsset(bytes memory data) private {
        (bool success, bytes memory ret) = address(asset).call(data);
        if (!success || (ret.length != 0 && (ret.length < 32 || abi.decode(ret, (uint256)) != 1))) {
            revert AssetTransferFailed();
        }
    }
}
