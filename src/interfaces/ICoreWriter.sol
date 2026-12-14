// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title ICoreWriter
/// @notice Interface of the HyperEVM system contract that forwards actions to HyperCore.
/// @dev Matches the `CoreWriter.sol` reference file attached to the Hyperliquid documentation
///      ("Interacting with HyperCore"). The system contract is deployed at
///      0x3333333333333333333333333333333333333333 on HyperEVM mainnet and testnet.
interface ICoreWriter {
    /// @notice Emitted for every raw action. HyperCore processes the action from this log.
    /// @param user The caller of `sendRawAction`; the action is executed on HyperCore for this address.
    /// @param data The encoded action: version byte, 3-byte action id, ABI-encoded fields.
    event RawAction(address indexed user, bytes data);

    /// @notice Submits an encoded action to HyperCore on behalf of `msg.sender`.
    /// @dev The call itself does not validate `data`. An action may still be rejected or delayed by
    ///      HyperCore after the EVM transaction has succeeded.
    function sendRawAction(bytes calldata data) external;
}
