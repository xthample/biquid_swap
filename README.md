# 💧 Biquid Swap — AMM DEX on Bitcoin L1

<div align="center">

![Bitcoin](https://img.shields.io/badge/Bitcoin-L1-F7931A?style=for-the-badge&logo=bitcoin&logoColor=white)
![OP_NET](https://img.shields.io/badge/Powered_by-OP__NET-00D4FF?style=for-the-badge)
![React](https://img.shields.io/badge/React-18-61DAFB?style=for-the-badge&logo=react&logoColor=black)
![AMM](https://img.shields.io/badge/AMM-x*y=k-00FF94?style=for-the-badge)

**Lightning-fast token swaps on Bitcoin L1 · Vibecoding Contest Entry**

[🚀 Live Demo](https://biquidswap.vercel.app) · [📖 Docs](#architecture) · [🔐 Security](#security-audit)

</div>

---

## What is Biquid Swap?

Biquid Swap is a **constant product AMM DEX** on Bitcoin L1 via OP_NET — think Uniswap V2 but native on Bitcoin.

- 🔄 **Swap** any OP_20 tokens instantly
- 💧 **Add/Remove Liquidity** to earn 0.3% LP fees
- 📊 **Pool Analytics** — TVL, volume, APY
- ⚡ **Slippage protection** built-in
- 🌊 **Liquid dark UI** with blue accent aesthetic

---

## Architecture

```
x * y = k  (constant product formula)
amountOut = (amountIn × 997 × reserveOut) / (reserveIn × 1000 + amountIn × 997)
```

### Contracts

| Contract | Description | Storage Range |
|----------|-------------|---------------|
| `BiqToken.ts` | BIQ native token (OP_20) | `0xB001` |
| `BiqPair.ts` | AMM liquidity pair | `0xC000–0xC010+` |
| `BiqRouter.ts` | Swap router + slippage guard | `0xD000–0xD002` |

---

## Quick Start

```bash
cd frontend && npm install && npm run dev
```

```bash
cd contract && npm install && npm run build
DEPLOYER_WIF=xxx NETWORK=regtest node scripts/deploy.js
```

---

## Security Audit

✅ Reentrancy guards on all state-changing functions
✅ SafeMath on all arithmetic
✅ CEI pattern (Check-Effects-Interactions)
✅ Slippage protection via `amountOutMin`
✅ Unique storage pointers verified

---

MIT © Biquid Swap · Vibecoding Contest "The DeFi Signal"
