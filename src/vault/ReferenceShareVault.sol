// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ShareMath} from "./ShareMath.sol";

/// @notice The subset of ERC-20 used by the vault.
interface IERC20Minimal {
    /// @notice Token balance of `account`.
    function balanceOf(address account) external view returns (uint256);
    /// @notice Transfers `amount` tokens to `to`.
    function transfer(address to, uint256 amount) external returns (bool);
    /// @notice Transfers `amount` tokens from `from` to `to` using the caller's allowance.
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// @title ReferenceShareVault
/// @notice A minimal share vault whose total value is the assets it holds plus a value held
///         elsewhere (for example on HyperCore) that a manager reports.
/// @dev A reference example of share accounting over a reported value. It has not been audited
///      and is not a production design.
///
///      Deposits and redemptions execute at the last reported value, in the transaction that
///      requests them. A deposit made before a report of a gain shares that gain, and a
///      redemption made before a report of a loss avoids it, at the expense of the other
///      holders (`test/unit/VaultDesign.t.sol`). A production vault needs a request queue
///      settled at the next report, or an equivalent.
///
///      While value is held outside and the last report is older than `maxReportAge`, deposits
///      and redemptions both revert: holders cannot exit until the manager reports.
///
///      Model:
///        - `idleAssets` is the amount of the asset token the vault accounts for as held by
///          itself. It changes only through the functions below, so tokens sent directly to the
///          contract are ignored and cannot move the share price.
///        - `externalAssets` is the value held outside the contract, as last reported by the
///          manager. The manager is trusted to report honestly and to return what was deployed;
///          the checks in proofs/PROPERTIES.md concern the accounting given a report.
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
    /// @notice Upper bound on `maxReportAge`.
    uint256 public constant MAX_REPORT_AGE = 30 days;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    uint256 public idleAssets;
    uint256 public externalAssets;
    uint256 public lastReportAt;

    bool private _entered;

    /// @notice `sender` deposited `assets` and `receiver` received `shares`.
    event Deposit(address indexed sender, address indexed receiver, uint256 assets, uint256 shares);
    /// @notice `owner` burned `shares` and `receiver` received `assets`.
    event Redeem(address indexed owner, address indexed receiver, uint256 shares, uint256 assets);
    /// @notice `shares` moved from `from` to `to`.
    event Transfer(address indexed from, address indexed to, uint256 shares);
    /// @notice The manager reported `externalAssets` as the value held outside the vault.
    event Report(uint256 externalAssets);
    /// @notice The manager took `assets` out of the vault to deploy them.
    event Deployed(uint256 assets);
    /// @notice The manager returned `assets` to the vault.
    event Recalled(uint256 assets);

    /// @notice The caller is not the manager.
    error NotManager();
    /// @notice An address argument is zero.
    error ZeroAddress();
    /// @notice The asset address holds no code.
    error AssetNotContract();
    /// @notice The deposit would mint no shares, or zero shares were passed.
    error ZeroShares();
    /// @notice The last report is older than `maxReportAge` while assets are held externally.
    error StaleReport();
    /// @notice Total assets would exceed `MAX_TOTAL_ASSETS`.
    error TotalAssetsCapExceeded();
    /// @notice The share supply would exceed `ShareMath.MAX_AMOUNT`.
    error ShareSupplyCapExceeded();
    /// @notice The caller holds fewer shares than requested.
    error InsufficientShares();
    /// @notice The vault holds fewer idle assets than requested.
    error InsufficientIdleAssets();
    /// @notice Fewer assets are accounted as external than requested.
    error InsufficientExternalAssets();
    /// @notice A call to the asset token failed or returned false.
    error AssetTransferFailed();
    /// @notice A state-changing function was entered while another was running.
    error Reentrancy();
    /// @notice The redemption would pay no assets.
    error ZeroAssets();
    /// @notice The receiver of shares or assets is the vault itself.
    error ReceiverIsVault();
    /// @notice The result is below the minimum the caller accepts.
    error SlippageExceeded();
    /// @notice `maxReportAge` is zero or above `MAX_REPORT_AGE`.
    error ReportAgeOutOfRange();
    /// @notice The asset token credited the vault with an amount other than the one transferred.
    error UnexpectedAssetAmount();

    /// @dev Rejects re-entry into any state-changing function, for example from a token with
    ///      transfer hooks. State is also updated before every token transfer.
    modifier nonReentrant() {
        if (_entered) revert Reentrancy();
        _entered = true;
        _;
        _entered = false;
    }

    /// @dev Reverts with `NotManager` unless the caller is the manager.
    modifier onlyManager() {
        if (msg.sender != manager) revert NotManager();
        _;
    }

    /// @notice Creates an empty vault.
    /// @param asset_ The ERC-20 asset. Must hold code. Fee-on-transfer and rebasing tokens are not supported.
    /// @param manager_ The trusted address that deploys assets and reports their value.
    /// @param maxReportAge_ Age in seconds after which a report is stale, in `(0, MAX_REPORT_AGE]`.
    constructor(IERC20Minimal asset_, address manager_, uint256 maxReportAge_) {
        if (address(asset_) == address(0) || manager_ == address(0)) revert ZeroAddress();
        // A call to an address without code succeeds and returns nothing, which `_callAsset` would
        // accept as a successful transfer.
        if (address(asset_).code.length == 0) revert AssetNotContract();
        if (maxReportAge_ == 0 || maxReportAge_ > MAX_REPORT_AGE) revert ReportAgeOutOfRange();
        asset = asset_;
        manager = manager_;
        maxReportAge = maxReportAge_;
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    /// @notice Idle assets plus the externally held value last reported by the manager.
    function totalAssets() public view returns (uint256) {
        return idleAssets + externalAssets;
    }

    /// @notice Shares that a deposit of `assets` would mint now.
    /// @param assets Amount of the asset.
    /// @return Shares, rounded down.
    function previewDeposit(uint256 assets) public view returns (uint256) {
        return ShareMath.toShares(assets, totalAssets(), totalSupply);
    }

    /// @notice Assets that a redemption of `shares` would pay now.
    /// @param shares Number of shares.
    /// @return Assets, rounded down.
    function previewRedeem(uint256 shares) public view returns (uint256) {
        return ShareMath.toAssets(shares, totalAssets(), totalSupply);
    }

    // ---------------------------------------------------------------------
    // Depositor functions
    // ---------------------------------------------------------------------

    /// @notice Deposits `assets` from the caller and mints shares to `receiver`.
    /// @dev Executes at the price of the last report. Reverts if the deposit would mint zero
    ///      shares, so a depositor never pays for nothing.
    /// @param assets Amount of the asset to deposit.
    /// @param receiver Account that receives the shares. Not the zero address, not the vault.
    /// @return shares Shares minted.
    function deposit(uint256 assets, address receiver) external nonReentrant returns (uint256 shares) {
        return _deposit(assets, receiver, 0);
    }

    /// @notice As `deposit`, reverting with `SlippageExceeded` when fewer than `minShares` would be minted.
    /// @param assets Amount of the asset to deposit.
    /// @param receiver Account that receives the shares.
    /// @param minShares Smallest number of shares the caller accepts.
    /// @return shares Shares minted.
    function depositMin(uint256 assets, address receiver, uint256 minShares)
        external
        nonReentrant
        returns (uint256 shares)
    {
        return _deposit(assets, receiver, minShares);
    }

    /// @notice Burns `shares` of the caller and pays the corresponding assets to `receiver`.
    /// @dev Executes at the price of the last report. Pays from idle assets only and reverts if
    ///      they do not cover the payment, if the report is stale, or if the payment would be zero.
    /// @param shares Shares to burn.
    /// @param receiver Account that receives the assets. Not the zero address, not the vault.
    /// @return assets Assets paid.
    function redeem(uint256 shares, address receiver) external nonReentrant returns (uint256 assets) {
        return _redeem(shares, receiver, 0);
    }

    /// @notice As `redeem`, reverting with `SlippageExceeded` when less than `minAssets` would be paid.
    /// @param shares Shares to burn.
    /// @param receiver Account that receives the assets.
    /// @param minAssets Smallest payment the caller accepts.
    /// @return assets Assets paid.
    function redeemMin(uint256 shares, address receiver, uint256 minAssets)
        external
        nonReentrant
        returns (uint256 assets)
    {
        return _redeem(shares, receiver, minAssets);
    }

    /// @dev Body of `deposit` and `depositMin`.
    function _deposit(uint256 assets, address receiver, uint256 minShares) private returns (uint256 shares) {
        if (receiver == address(0)) revert ZeroAddress();
        if (receiver == address(this)) revert ReceiverIsVault();
        _requireFreshReport();
        uint256 assetsBefore = totalAssets();
        if (assets > MAX_TOTAL_ASSETS - assetsBefore) revert TotalAssetsCapExceeded();

        shares = ShareMath.toShares(assets, assetsBefore, totalSupply);
        if (shares == 0) revert ZeroShares();
        if (shares < minShares) revert SlippageExceeded();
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

    /// @dev Body of `redeem` and `redeemMin`.
    function _redeem(uint256 shares, address receiver, uint256 minAssets) private returns (uint256 assets) {
        if (receiver == address(0)) revert ZeroAddress();
        if (receiver == address(this)) revert ReceiverIsVault();
        _requireFreshReport();
        if (shares > balanceOf[msg.sender]) revert InsufficientShares();

        assets = ShareMath.toAssets(shares, totalAssets(), totalSupply);
        if (assets == 0) revert ZeroAssets();
        if (assets < minAssets) revert SlippageExceeded();
        if (assets > idleAssets) revert InsufficientIdleAssets();

        balanceOf[msg.sender] -= shares;
        totalSupply -= shares;
        idleAssets -= assets;

        emit Redeem(msg.sender, receiver, shares, assets);
        emit Transfer(msg.sender, address(0), shares);
        _push(receiver, assets);
    }

    /// @notice Transfers `shares` from the caller to `to`.
    /// @param to Recipient. Not the zero address, not the vault.
    /// @param shares Shares to transfer.
    /// @return Always true.
    function transfer(address to, uint256 shares) external nonReentrant returns (bool) {
        if (to == address(0)) revert ZeroAddress();
        if (to == address(this)) revert ReceiverIsVault();
        if (shares > balanceOf[msg.sender]) revert InsufficientShares();
        balanceOf[msg.sender] -= shares;
        balanceOf[to] += shares;
        emit Transfer(msg.sender, to, shares);
        return true;
    }

    // ---------------------------------------------------------------------
    // Manager functions
    // ---------------------------------------------------------------------

    /// @notice Sets the value of the assets held outside the vault and restarts the report clock.
    /// @dev Deposits and redemptions made before the next report execute at this value.
    /// @param newExternalAssets The value, in asset units.
    function report(uint256 newExternalAssets) external nonReentrant onlyManager {
        if (newExternalAssets > MAX_TOTAL_ASSETS - idleAssets) revert TotalAssetsCapExceeded();
        externalAssets = newExternalAssets;
        lastReportAt = block.timestamp;
        emit Report(newExternalAssets);
    }

    /// @notice Moves `assets` from the vault to the manager. `totalAssets()` is unchanged.
    /// @dev Restarts the report clock only when nothing was held externally before the call.
    /// @param assets Amount to move.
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
    /// @param assets Amount to move.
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

    /// @dev Reverts with `StaleReport` when assets are held externally and the report is too old.
    function _requireFreshReport() internal view {
        if (
            externalAssets != 0 && block.timestamp > lastReportAt
                && block.timestamp - lastReportAt > maxReportAge
        ) {
            revert StaleReport();
        }
    }

    /// @dev Transfers `amount` of the asset from `from` to the vault and requires that the vault's
    ///      balance grew by exactly `amount`.
    function _pull(address from, uint256 amount) internal {
        uint256 balanceBefore = asset.balanceOf(address(this));
        _callAsset(abi.encodeCall(IERC20Minimal.transferFrom, (from, address(this), amount)));
        if (asset.balanceOf(address(this)) - balanceBefore != amount) revert UnexpectedAssetAmount();
    }

    /// @dev Transfers `amount` of the asset from the vault to `to`.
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
