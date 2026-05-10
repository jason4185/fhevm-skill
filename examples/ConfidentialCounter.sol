// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import { FHE, euint32, externalEuint32, ebool } from "@fhevm/solidity/lib/FHE.sol";
import { ZamaEthereumConfig } from "@fhevm/solidity/config/ZamaConfig.sol";

/// @notice Per-user encrypted counter. Each address owns a private euint32 that
///         is never readable on-chain — only the holder can decrypt it via Zama KMS.
contract ConfidentialCounter is ZamaEthereumConfig {
    mapping(address => euint32) private counters;
    mapping(address => bool) public initialized;
    uint256 public userCount;

    event CounterIncremented(address indexed user);
    event CounterDecremented(address indexed user);
    event CounterReset(address indexed user);

    /// @notice Increment the caller's counter by exactly 1.
    function increment() external {
        if (!initialized[msg.sender]) {
            counters[msg.sender] = FHE.asEuint32(1);
            initialized[msg.sender] = true;
            userCount++;
        } else {
            counters[msg.sender] = FHE.add(counters[msg.sender], FHE.asEuint32(1));
        }
        FHE.allowThis(counters[msg.sender]);
        FHE.allow(counters[msg.sender], msg.sender);
        emit CounterIncremented(msg.sender);
    }

    /// @notice Increment the caller's counter by an encrypted amount.
    function incrementBy(externalEuint32 encryptedAmount, bytes calldata inputProof) external {
        euint32 enc = FHE.fromExternal(encryptedAmount, inputProof);
        if (!initialized[msg.sender]) {
            counters[msg.sender] = enc;
            initialized[msg.sender] = true;
            userCount++;
        } else {
            counters[msg.sender] = FHE.add(counters[msg.sender], enc);
        }
        FHE.allowThis(counters[msg.sender]);
        FHE.allow(counters[msg.sender], msg.sender);
        emit CounterIncremented(msg.sender);
    }

    /// @notice Decrement the caller's counter by 1. Saturates at 0 — never underflows.
    function decrement() external {
        require(initialized[msg.sender], "Counter not initialized");
        // FHE.lt(0, counter) → true when counter > 0; use select to clamp at zero
        ebool isPositive = FHE.lt(FHE.asEuint32(0), counters[msg.sender]);
        euint32 decremented = FHE.sub(counters[msg.sender], FHE.asEuint32(1));
        counters[msg.sender] = FHE.select(isPositive, decremented, FHE.asEuint32(0));
        FHE.allowThis(counters[msg.sender]);
        FHE.allow(counters[msg.sender], msg.sender);
        emit CounterDecremented(msg.sender);
    }

    /// @notice Reset the caller's counter to 0.
    function reset() external {
        if (!initialized[msg.sender]) {
            initialized[msg.sender] = true;
            userCount++;
        }
        counters[msg.sender] = FHE.asEuint32(0);
        FHE.allowThis(counters[msg.sender]);
        FHE.allow(counters[msg.sender], msg.sender);
        emit CounterReset(msg.sender);
    }

    /// @notice Returns the encrypted handle for the caller's counter.
    ///         Decrypt off-chain using the Zama KMS userDecrypt flow.
    function getMyCount() external view returns (euint32) {
        return counters[msg.sender];
    }
}
