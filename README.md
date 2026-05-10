# fhevm-skill

**An AI agent skill for building confidential smart contracts with Zama FHEVM.**

Drop `SKILL.md` into Claude Code (or any coding agent) and get production-correct FHEVM contracts on the first try — with the right config inheritance, ACL grants, encrypted type usage, and frontend decryption flow built in.

---

## What Is an AI Agent Skill

An agent skill is a structured knowledge document you load into your AI coding environment before starting a task. It gives the agent the domain expertise it would otherwise have to guess at — framework-specific gotchas, tested patterns, and known anti-patterns — so it produces working code instead of plausible-looking code that fails in production.

This skill was built from real failures on Ethereum Sepolia and captures every non-obvious FHEVM requirement that a model trained on general Solidity knowledge would miss.

---

## What Is Included

| File | Description |
|------|-------------|
| `SKILL.md` | The full skill — patterns, anti-patterns, live contract addresses, deploy config, frontend integration, and a pre-deploy checklist |
| `examples/ConfidentialCounter.sol` | A working per-user encrypted counter, built and deployed using this skill |
| `templates/ConfidentialVault.sol` | A production-grade confidential vault with encrypted deposits, blind lending, and FHE collateral checks |

---

## How to Use

### With Claude Code

1. Open a project and run:
   ```
   /skill https://raw.githubusercontent.com/jason4185/fhevm-skill/main/SKILL.md
   ```
   Or paste the contents of `SKILL.md` directly into your context.

2. Prompt the agent:
   - *"Build a confidential ERC-20 token with private balances"*
   - *"Write a confidential voting contract where vote tallies are hidden until revealed"*
   - *"Add a blind lending feature to this vault"*
   - *"Show me how to implement the userDecrypt flow in React"*

3. The agent will follow the tested patterns from the skill and produce correct FHEVM code.

### With Other Agents

Any agent that supports file context (Cursor, Windsurf, GitHub Copilot Workspace) can use this skill. Load `SKILL.md` as context before describing your contract.

---

## What the Skill Covers

- **Solidity patterns** — correct config inheritance (`ZamaEthereumConfig`), ACL grants after every FHE write, encrypted conditionals with `FHE.select`, encrypted input handling
- **Encrypted types** — when to use `euint8`, `euint32`, `euint64`, `ebool`, and `externalEuint64`
- **Hardhat setup** — compiler version, `evmVersion: "cancun"` (required for transient storage), network config
- **Deploy scripts** — working TypeScript deploy pattern
- **Frontend integration** — Zama Relayer SDK initialization, encrypting inputs, the full `userDecrypt` flow for revealing values in the browser
- **Common errors** — exact error messages and their fixes, from `invalid EIP-1193 provider` to `Buffer is not defined`
- **Live Sepolia addresses** — FHE coprocessor, ACL, KMS verifier, input verifier

---

## Tested With

- [Claude Code](https://claude.ai/code) — primary development environment
- Ethereum Sepolia — all patterns verified on-chain

---

## Live Reference Implementation

[Velucrum](https://velucrum.vercel.app) is a confidential yield vault with private balances, blind lending, and encrypted auto-compound — built and deployed on Sepolia using this exact skill.

- Smart contracts: [github.com/jason4185/velucrum-contracts](https://github.com/jason4185/velucrum-contracts)
- Frontend: [github.com/jason4185/velucrum](https://github.com/jason4185/velucrum)
- Live app: [velucrum.vercel.app](https://velucrum.vercel.app)

---

## About FHEVM

[Zama FHEVM](https://docs.zama.ai) brings Fully Homomorphic Encryption to Ethereum. Contracts can store and compute on encrypted values on-chain — user balances, loan amounts, and voting weights that are unreadable by anyone except the wallet that holds the decryption permission. This is real encrypted arithmetic, not zero-knowledge proofs.
