# FHEVM Developer Skill
### Build Confidential Smart Contracts with Zama — Production-Tested Patterns

> Every pattern in this document was tested and deployed on Ethereum Sepolia in May 2026.
> Every anti-pattern caused a real failure. Trust the patterns. Follow them exactly.

---

## 1. What You Are Building

FHEVM lets Solidity contracts store and compute on **encrypted values on-chain**. A number stored as `euint64` is unreadable by anyone — not Etherscan, not other contracts, not node operators. Only a wallet with explicit permission can decrypt it.

This is not zero-knowledge proofs. This is real encrypted arithmetic where the contract adds, subtracts, and compares ciphertexts without ever seeing the actual numbers.

**The result:** user balances, loan amounts, and voting weights that exist on a public blockchain but are completely private.

---

## 2. Live Sepolia Addresses

| Contract | Address |
|---|---|
| FHE Coprocessor | `0xc9990FEfE0c27D31D0C2aa36196b085c0c4d456c` |
| ACL Contract | `0xFee8407e2f5e3Ee68ad77cAE98c434e637f516EC` |
| KMS Verifier | `0x9D6AdBE8395Cd8714e46CE0C635C65B4FF35C14f` |
| Input Verifier | `0x3a2DA6f1daE9eF988B48d9CF27523FA31a8eBE50` |
| cUSDT Mock (fhERC20) | `0x4E7B06D78965594eB5EF5414c357ca21E1554491` |
| Underlying USDT | `0xa7dA08FafDC9097Cc0E7D4f113A61e31d7e8e9b0` |

---

## 3. Project Setup

```bash
# Clone the official Hardhat template
git clone https://github.com/zama-ai/fhevm-hardhat-template
cd fhevm-hardhat-template
npm install

# Set your credentials
npx hardhat vars set INFURA_API_KEY <your-key>
npx hardhat vars set PRIVATE_KEY <your-key>

# Optional: install OpenZeppelin confidential contracts for fhERC20
npm install @openzeppelin/confidential-contracts
```

---

## 4. Solidity — The Golden Rules

### Rule 1: Always inherit ZamaEthereumConfig

Without this, the FHE coprocessor address is not set and all operations silently fail.

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import { FHE, euint64, externalEuint64, ebool } from "@fhevm/solidity/lib/FHE.sol";
import { ZamaEthereumConfig } from "@fhevm/solidity/config/ZamaConfig.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

// ✅ CORRECT
contract MyContract is ZamaEthereumConfig, Ownable {
    constructor() Ownable(msg.sender) {}
}

// ❌ WRONG — ZamaSepoliaConfig was deprecated
contract MyContract is ZamaSepoliaConfig, Ownable {}
```

### Rule 2: Always call allowThis + allow after every FHE operation

This is the single most common mistake. Without it, the encrypted value becomes permanently inaccessible in future transactions.

```solidity
// ❌ WRONG — balance becomes inaccessible after this transaction
balances[msg.sender] = FHE.add(balances[msg.sender], amount);

// ✅ CORRECT — grant access immediately after every operation
balances[msg.sender] = FHE.add(balances[msg.sender], amount);
FHE.allowThis(balances[msg.sender]);          // contract can use it again
FHE.allow(balances[msg.sender], msg.sender);  // user can decrypt it
```

### Rule 3: Never branch on encrypted values — use FHE.select

```solidity
// ❌ WRONG — you cannot use if statements with encrypted conditions
if (encryptedBalance > 1000) { ... }

// ✅ CORRECT — FHE.select returns a if condition is true, b if false
ebool isEnough = FHE.le(requested, maxAllowed);
euint64 approved = FHE.select(isEnough, requested, FHE.asEuint64(0));
```

### Rule 4: Use msg.sender for encrypted getters — never an address parameter

```solidity
// ❌ WRONG — leaks that anyone can query anyone's handle
function getBalance(address user) external view returns (euint64) {
    return balances[user];
}

// ✅ CORRECT — only the caller can retrieve their own encrypted handle
function getMyBalance() external view returns (euint64) {
    return balances[msg.sender];
}
```

---

## 5. Encrypted Types

| Type | Size | Best used for |
|---|---|---|
| `euint8` | 8-bit | Pool IDs, flags, small counters |
| `euint32` | 32-bit | Moderate values |
| `euint64` | 64-bit | Token balances (supports 6-decimal USDT up to ~18 trillion) |
| `ebool` | 1-bit | Comparison results, approval flags |
| `externalEuint64` | — | Encrypted input from user wallet (paired with `inputProof`) |

---

## 6. FHE Operations — All Verified on Sepolia

```solidity
// ── Arithmetic ──────────────────────────────────────────────────
euint64 sum   = FHE.add(a, b);
euint64 diff  = FHE.sub(a, b);
euint64 prod  = FHE.mul(a, FHE.asEuint64(70));   // multiply by plain value

// ── Comparisons (return ebool) ──────────────────────────────────
ebool lt  = FHE.lt(a, b);    // a < b
ebool lte = FHE.le(a, b);    // a <= b

// ── Conditional selection ───────────────────────────────────────
euint64 result = FHE.select(condition, valueIfTrue, valueIfFalse);

// ── Type conversion ─────────────────────────────────────────────
euint64 enc  = FHE.asEuint64(100);     // plain uint → encrypted
ebool   flag = FHE.asEbool(true);      // plain bool → encrypted

// ── Accepting user input ─────────────────────────────────────────
euint64 val = FHE.fromExternal(encryptedInput, inputProof);

// ── ACL ──────────────────────────────────────────────────────────
FHE.allowThis(val);               // let this contract use val again
FHE.allow(val, someAddress);      // let someAddress decrypt val
```

---

## 7. Complete Contract Pattern — Confidential Vault

This is a stripped-down version of the Velucrum vault, proven working on Sepolia.

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import { FHE, euint64, externalEuint64, ebool } from "@fhevm/solidity/lib/FHE.sol";
import { ZamaEthereumConfig } from "@fhevm/solidity/config/ZamaConfig.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract ConfidentialVault is ZamaEthereumConfig, Ownable {

    IERC20 public immutable token;

    struct Holder {
        euint64 balance;   // encrypted — invisible on-chain
        bool    exists;    // plain — visible on-chain
    }

    mapping(address => Holder)  private holders;
    mapping(address => uint256) public  userDeposited;  // plain, for accounting
    uint256 public holderCount;

    event Deposited(address indexed holder);
    event Withdrawn(address indexed holder);

    constructor(address _token) Ownable(msg.sender) {
        token = IERC20(_token);
    }

    function deposit(
        externalEuint64 encryptedAmount,
        bytes calldata  inputProof,
        uint256         plainAmount      // used for ERC20 transfer
    ) external {
        require(plainAmount > 0, "Amount must be > 0");

        // Transfer plain tokens into vault
        token.transferFrom(msg.sender, address(this), plainAmount);

        // Decrypt and store encrypted balance
        euint64 enc = FHE.fromExternal(encryptedAmount, inputProof);

        if (!holders[msg.sender].exists) {
            holders[msg.sender] = Holder({ balance: enc, exists: true });
            holderCount++;
        } else {
            holders[msg.sender].balance = FHE.add(holders[msg.sender].balance, enc);
        }

        // ✅ Always grant ACL after every FHE write
        FHE.allowThis(holders[msg.sender].balance);
        FHE.allow(holders[msg.sender].balance, msg.sender);

        userDeposited[msg.sender] += plainAmount;
        emit Deposited(msg.sender);
    }

    function withdraw(
        externalEuint64 encryptedAmount,
        bytes calldata  inputProof,
        uint256         plainAmount
    ) external {
        require(holders[msg.sender].exists, "Not a holder");
        require(userDeposited[msg.sender] >= plainAmount, "Exceeds deposit");

        euint64 enc = FHE.fromExternal(encryptedAmount, inputProof);
        holders[msg.sender].balance = FHE.sub(holders[msg.sender].balance, enc);

        // ✅ Always grant ACL after every FHE write
        FHE.allowThis(holders[msg.sender].balance);
        FHE.allow(holders[msg.sender].balance, msg.sender);

        userDeposited[msg.sender] -= plainAmount;
        token.transfer(msg.sender, plainAmount);
        emit Withdrawn(msg.sender);
    }

    // Returns encrypted handle — user decrypts off-chain via Zama KMS
    function getMyBalance() external view returns (euint64) {
        return holders[msg.sender].balance;
    }

    function isHolder(address a) external view returns (bool) {
        return holders[a].exists;
    }
}
```

---

## 8. Blind Lending Pattern (FHE Collateral Check)

The most powerful FHEVM pattern — approve or reject a loan without revealing the user's balance.

```solidity
function openLoan(
    externalEuint64 encryptedLoanAmt,
    bytes calldata  inputProof,
    uint256         plainLoanAmt
) external {
    require(holders[msg.sender].exists, "Not a holder");
    require(!loans[msg.sender].active,  "Loan already open");

    // Plain sanity check — fast and gas efficient
    require(
        plainLoanAmt <= userDeposited[msg.sender] * collateralRatio / 100,
        "Exceeds collateral limit"
    );

    euint64 loanEnc = FHE.fromExternal(encryptedLoanAmt, inputProof);

    // ✅ FHE collateral check — balance is NEVER revealed
    euint64 maxBorrow = FHE.mul(
        holders[msg.sender].balance,
        FHE.asEuint64(uint64(collateralRatio))
    );
    ebool   canBorrow = FHE.le(loanEnc, maxBorrow);
    euint64 effective = FHE.select(canBorrow, loanEnc, FHE.asEuint64(0));

    loans[msg.sender] = Loan({ amount: effective, active: true, plainAmount: plainLoanAmt });
    FHE.allowThis(loans[msg.sender].amount);
    FHE.allow(loans[msg.sender].amount, msg.sender);
}
```

---

## 9. Hardhat Configuration

```typescript
// hardhat.config.ts
import "@nomicfoundation/hardhat-toolbox";
import "@fhevm/hardhat-plugin";
import { vars } from "hardhat/config";

module.exports = {
  solidity: {
    version: "0.8.27",
    settings: {
      optimizer: { enabled: true, runs: 200 },
      evmVersion: "cancun",   // ✅ REQUIRED — FHEVM uses transient storage (EIP-1153)
    },
  },
  networks: {
    sepolia: {
      url: `https://sepolia.infura.io/v3/${vars.get("INFURA_API_KEY")}`,
      accounts: [`0x${vars.get("PRIVATE_KEY")}`],
      chainId: 11155111,
    },
  },
};
```

---

## 10. Deploy Script

```typescript
// scripts/deploy.ts
import { ethers } from "hardhat";

async function main() {
  const [deployer] = await ethers.getSigners();
  console.log("Deploying with:", deployer.address);

  const Token = await ethers.getContractFactory("MockERC20");
  const token = await Token.deploy();
  await token.waitForDeployment();
  console.log("Token:", await token.getAddress());

  const Vault = await ethers.getContractFactory("ConfidentialVault");
  const vault = await Vault.deploy(await token.getAddress());
  await vault.waitForDeployment();
  console.log("Vault:", await vault.getAddress());
}

main().catch(console.error);
```

```bash
npx hardhat run scripts/deploy.ts --network sepolia
```

---

## 11. Frontend Integration — Zama Relayer SDK

### Install

```bash
npm install @zama-fhe/relayer-sdk ethers
```

### Initialize the SDK

```typescript
// fhevm.ts

export const getFhevmInstance = async () => {
  const ethereum = (window as any).ethereum;

  // ✅ Always check for wallet first
  if (!ethereum) throw new Error("No wallet detected. Please install MetaMask.");

  const { createInstance, SepoliaConfig, initSDK } = await import("@zama-fhe/relayer-sdk/web");
  await initSDK();

  return createInstance({
    ...SepoliaConfig,
    network: ethereum,  // ✅ CORRECT: pass the EIP-1193 provider object
  } as any);
  // ❌ WRONG: do NOT pass a string like "https://sepolia.infura.io/..."
  // ❌ WRONG: do NOT cache this instance — create fresh every call
};
```

### Encrypt a value before sending to contract

```typescript
export const encryptUint64 = async (
  value:           number,
  contractAddress: string,  // ✅ MUST match the contract you will call
  userAddress:     string
) => {
  const instance = await getFhevmInstance();
  const input = instance.createEncryptedInput(contractAddress, userAddress);
  input.add64(value);
  const encrypted = await input.encrypt();

  // ✅ Browser-safe hex conversion — do NOT use Buffer.from()
  const toHex = (v: any): string => {
    if (typeof v === "string") return v;
    return "0x" + Array.from(v as Uint8Array)
      .map((b: number) => b.toString(16).padStart(2, "0"))
      .join("");
  };

  return {
    handle: toHex(encrypted.handles[0]),
    proof:  toHex(encrypted.inputProof),
  };
};
```

### Reveal an encrypted balance (userDecrypt flow)

```typescript
const revealBalance = async (
  signer:          ethers.Signer,
  vaultAddress:    string,
  userAddress:     string
) => {
  const instance       = await getFhevmInstance();
  const keypair        = instance.generateKeypair();
  const startTimestamp = Math.floor(Date.now() / 1000);
  const durationDays   = 1;

  // Step 1 — Create EIP712 signing request
  const eip712 = instance.createEIP712(
    keypair.publicKey,
    [vaultAddress],
    userAddress,
    startTimestamp,
    durationDays
  );

  // Step 2 — User signs with MetaMask
  const sig = await (signer as any).provider.send("eth_signTypedData_v4", [
    userAddress,
    JSON.stringify(eip712),
  ]);

  // Step 3 — Get encrypted handle from contract
  const vault     = new ethers.Contract(vaultAddress, VAULT_ABI, signer);
  const balHandle = await vault.getMyBalance();

  const toHex = (v: any): string => {
    if (typeof v === "string") return v;
    return "0x" + Array.from(v as Uint8Array)
      .map((b: number) => b.toString(16).padStart(2, "0"))
      .join("");
  };

  // Step 4 — Decrypt via Zama KMS (only this wallet can do this)
  const result = await instance.userDecrypt(
    [{ handle: toHex(balHandle), contractAddress: vaultAddress }],
    keypair.privateKey,
    keypair.publicKey,
    sig,
    [vaultAddress],
    userAddress,
    startTimestamp,
    durationDays
  );

  const keys = Object.keys(result);
  return Number(result[keys[0]]) / 1e6;  // convert 6-decimal fixed point
};
```

### ABI for encrypted functions

```typescript
// ✅ Use uint256 for euint64 return types — ethers.js does not understand euint64
const VAULT_ABI = [
  "function deposit(bytes32 encryptedAmount, bytes calldata inputProof, uint256 plainAmount) external",
  "function withdraw(bytes32 encryptedAmount, bytes calldata inputProof, uint256 plainAmount) external",
  "function getMyBalance() external view returns (uint256)",   // euint64 → uint256 in ABI
  "function getMyLoan() external view returns (uint256)",      // euint64 → uint256 in ABI
  "function isHolder(address a) external view returns (bool)",
  "function hasActiveLoan() external view returns (bool)",
  "function userDeposited(address a) external view returns (uint256)",
  "function holderCount() external view returns (uint256)",
];
```

---

## 12. Testing

```typescript
// test/ConfidentialVault.ts
import { ethers, fhevm } from "hardhat";
import { FhevmType } from "@fhevm/hardhat-plugin";
import { expect } from "chai";

describe("ConfidentialVault", () => {
  it("deposits encrypted and decrypts correctly", async () => {
    const [, alice] = await ethers.getSigners();

    const token = await (await ethers.getContractFactory("MockERC20")).deploy();
    const vault = await (await ethers.getContractFactory("ConfidentialVault"))
      .deploy(await token.getAddress());

    const vaultAddress = await vault.getAddress();
    const amount = 500n * 10n ** 6n;

    await token.mint(alice.address, amount);
    await token.connect(alice).approve(vaultAddress, amount);

    // Encrypt the deposit amount for this vault and user
    const enc = await fhevm
      .createEncryptedInput(vaultAddress, alice.address)
      .add64(amount)
      .encrypt();

    await vault.connect(alice).deposit(enc.handles[0], enc.inputProof, amount);

    // Verify holder status
    expect(await vault.isHolder(alice.address)).to.equal(true);

    // Decrypt and verify balance
    const handle = await vault.connect(alice).getMyBalance();
    const clear  = await fhevm.userDecryptEuint(FhevmType.euint64, handle, vaultAddress, alice);
    expect(clear).to.equal(amount);
  });
});
```

---

## 13. Common Errors and Exact Fixes

| Error | Cause | Fix |
|---|---|---|
| `invalid EIP-1193 provider` | SDK initialized with string RPC or cached stale instance | Use `network: window.ethereum`. Never cache the instance. |
| `execution reverted` with no data | Missing `ZamaEthereumConfig` OR wrong `contractAddress` in `createEncryptedInput` | Check inheritance. Match `contractAddress` to the contract being called. |
| `CALL_EXCEPTION` on view functions | ABI uses `euint64` — ethers.js cannot parse it | Use `uint256` in the ABI string for all `euint64` returns. |
| Encrypted value returns `0n` forever | Missing `FHE.allow(value, msg.sender)` | Call `FHE.allowThis` and `FHE.allow` after every FHE write. |
| `Buffer is not defined` in browser | Node.js `Buffer` does not exist in browsers | Use the `toHex` function shown in section 11. |
| `missing revert data` on mapping call | Trying to call a `private` mapping directly | Expose a getter using `msg.sender` — never an address parameter. |
| `compilation failed — evmVersion` | Missing `evmVersion: "cancun"` | Add to hardhat.config.ts settings. |
| `no matching fragment` | ABI function signature does not match Solidity exactly | Check parameter types. `faucet()` and `faucet(uint256)` are different. |

---

## 14. Privacy Boundary — What Is and Is Not Hidden

### Hidden on-chain (encrypted)
- User balances
- Yield earned
- Loan amounts
- Collateral check results
- Liquidation check results

### Visible on Etherscan (plain)
- That a transaction happened
- Deposit amounts (if using standard ERC20 — use fhERC20 to hide these too)
- Whether a user has an active loan (`bool`)
- Total protocol TVL
- Number of users

---

## 15. Quick Checklist Before Deploying

```
✅ Contract inherits ZamaEthereumConfig (NOT ZamaSepoliaConfig)
✅ evmVersion: "cancun" in hardhat.config.ts
✅ FHE.allowThis() called after every FHE write
✅ FHE.allow() called after every FHE write
✅ Encrypted getters use msg.sender — not address parameters
✅ createEncryptedInput contractAddress matches the contract being called
✅ No if/else branching on encrypted values — use FHE.select
✅ Private mappings exposed only through msg.sender getter functions
✅ Frontend uses network: window.ethereum — not a string RPC
✅ Frontend uses toHex() — not Buffer.from()
✅ ABI uses uint256 — not euint64 — for encrypted return types
```

---

## 16. Reference Implementation

Velucrum is a production-tested confidential yield vault with private balances, blind lending, and encrypted auto-compound. Deployed and working on Sepolia.

| Resource | Link |
|---|---|
| Smart Contracts | https://github.com/jason4185/velucrum-contracts |
| Frontend | https://github.com/jason4185/velucrum |
| Live Demo | https://velucrum.vercel.app |
| Vault Address (Sepolia) | `0x0a3725651Be62CBeA893c5DFf45F3BFEe49c2e91` |

---

## 17. Live Documentation Query

When you need more information beyond this skill, query the Zama docs directly:

```
GET https://docs.zama.org/protocol/solidity-guides/getting-started/quick-start-tutorial.md?ask=YOUR_QUESTION
GET https://docs.zama.org/protocol/examples.md?ask=YOUR_QUESTION
```

Example:
```
GET https://docs.zama.org/protocol/solidity-guides/getting-started/quick-start-tutorial.md?ask=how do I use FHE.select with euint64
```
