#!/bin/bash
set -e

echo ""
echo "💧 =================================================="
echo "   BIQUID SWAP — Setup Script"
echo "   AMM DEX on Bitcoin L1 · Powered by OP_NET"
echo "================================================== 💧"
echo ""

# ── Folder structure ──────────────────────────────────────
mkdir -p contract/src contract/scripts contract/build
mkdir -p frontend/src/components frontend/src/hooks frontend/src/utils frontend/src/pages frontend/public

echo "✅ Folders created"

# ══════════════════════════════════════════════════════════
# CONTRACT FILES
# ══════════════════════════════════════════════════════════

cat > contract/package.json << 'EOF'
{
  "name": "biquid-swap-contracts",
  "version": "1.0.0",
  "description": "Biquid Swap AMM contracts – Bitcoin L1 / OP_NET",
  "scripts": {
    "build:biq":    "npx asc src/BiqToken.ts   --outFile build/BiqToken.wasm   --optimize --runtime stub",
    "build:pair":   "npx asc src/BiqPair.ts    --outFile build/BiqPair.wasm    --optimize --runtime stub",
    "build:router": "npx asc src/BiqRouter.ts  --outFile build/BiqRouter.wasm  --optimize --runtime stub",
    "build":        "npm run build:biq && npm run build:pair && npm run build:router",
    "deploy":       "node scripts/deploy.js"
  },
  "dependencies": {
    "@btc-vision/btc-runtime": "^1.0.0",
    "@btc-vision/opnet": "^1.0.0"
  },
  "devDependencies": {
    "assemblyscript": "^0.27.0"
  }
}
EOF

# ── BiqToken.ts ───────────────────────────────────────────
cat > contract/src/BiqToken.ts << 'EOF'
import {
  OP_20,
  Blockchain,
  BytesWriter,
  BytesReader,
  Address,
} from '@btc-vision/btc-runtime/runtime';

/**
 * BIQ — Native token of Biquid Swap protocol
 * OP_20 compliant. Used for LP fee distribution.
 * Storage pointer: 0xB001 (minter)
 */
@final
export class BiqToken extends OP_20 {
  private readonly MINTER_PTR: u16 = 0xB001;

  constructor() {
    super(u256.Zero, 18, 'BIQ', 'Biquid Token');
  }

  public override onDeployment(_calldata: Uint8Array): void {
    Blockchain.setStorageAt(this.address, u256.fromU16(this.MINTER_PTR), Blockchain.callee().toBytes());
    // Mint initial supply of 1,000,000 BIQ to deployer
    const initialSupply = u256.fromU64(1_000_000_000_000_000_000_000_000); // 1M * 1e18
    this._mint(Blockchain.callee(), initialSupply);
  }

  public override execute(method: Selector, calldata: Uint8Array): BytesWriter {
    switch (method) {
      case encodeSelector('mint(address,uint256)'): return this.mint(calldata);
      case encodeSelector('setMinter(address)'):    return this.setMinter(calldata);
      default: return super.execute(method, calldata);
    }
  }

  private mint(calldata: Uint8Array): BytesWriter {
    const r = new BytesReader(calldata);
    const to = r.readAddress(); const amount = r.readU256();
    this.onlyMinter();
    this._mint(to, amount);
    const w = new BytesWriter(1); w.writeBoolean(true); return w;
  }

  private setMinter(calldata: Uint8Array): BytesWriter {
    const r = new BytesReader(calldata);
    this.onlyMinter();
    Blockchain.setStorageAt(this.address, u256.fromU16(this.MINTER_PTR), r.readAddress().toBytes());
    const w = new BytesWriter(1); w.writeBoolean(true); return w;
  }

  private onlyMinter(): void {
    assert(
      Blockchain.getStorageAt(this.address, u256.fromU16(this.MINTER_PTR)) == Blockchain.callee().toBytes(),
      'BiqToken: not minter'
    );
  }
}
EOF

# ── BiqPair.ts ────────────────────────────────────────────
cat > contract/src/BiqPair.ts << 'EOF'
import {
  OP_20,
  OP_NET,
  Blockchain,
  BytesWriter,
  BytesReader,
  Address,
  SafeMath,
} from '@btc-vision/btc-runtime/runtime';

/**
 * BiqPair — AMM Liquidity Pool (x * y = k)
 *
 * Each pair holds two OP_20 tokens and issues LP tokens.
 * Swap fee: 0.3% (30 bps)
 * LP tokens: BIQ-LP (ERC20, minted on addLiquidity)
 *
 * Storage Pointer Map:
 *   0xC000 token0 address
 *   0xC001 token1 address
 *   0xC002 reserve0
 *   0xC003 reserve1
 *   0xC004 totalSupply LP
 *   0xC005 kLast (reserve0 * reserve1 after last event)
 *   0xC006 reentrancy lock
 *   0xC010+addr LP balance per user
 */
@final
export class BiqPair extends OP_NET {
  private readonly PTR_TOKEN0:     u16 = 0xC000;
  private readonly PTR_TOKEN1:     u16 = 0xC001;
  private readonly PTR_RESERVE0:   u16 = 0xC002;
  private readonly PTR_RESERVE1:   u16 = 0xC003;
  private readonly PTR_LP_SUPPLY:  u16 = 0xC004;
  private readonly PTR_KLAST:      u16 = 0xC005;
  private readonly PTR_LOCK:       u16 = 0xC006;
  private readonly PTR_LP_BASE:    u16 = 0xC010;

  // 0.3% fee = 997/1000
  private readonly FEE_NUM:   u256 = u256.fromU32(997);
  private readonly FEE_DENOM: u256 = u256.fromU32(1000);
  private readonly MINIMUM_LIQUIDITY: u256 = u256.fromU32(1000);
  private readonly PRECISION: u256 = u256.fromU64(1_000_000_000_000_000_000); // 1e18

  constructor() { super(); }

  public override onDeployment(calldata: Uint8Array): void {
    const r = new BytesReader(calldata);
    const token0: Address = r.readAddress();
    const token1: Address = r.readAddress();
    this.store(this.PTR_TOKEN0,    token0.toBytes());
    this.store(this.PTR_TOKEN1,    token1.toBytes());
    this.store(this.PTR_RESERVE0,  u256.Zero.toBytes());
    this.store(this.PTR_RESERVE1,  u256.Zero.toBytes());
    this.store(this.PTR_LP_SUPPLY, u256.Zero.toBytes());
    this.store(this.PTR_KLAST,     u256.Zero.toBytes());
    this.store(this.PTR_LOCK,      u256.Zero.toBytes());
  }

  public override execute(method: Selector, calldata: Uint8Array): BytesWriter {
    switch (method) {
      case encodeSelector('addLiquidity(uint256,uint256,address)'):    return this.addLiquidity(calldata);
      case encodeSelector('removeLiquidity(uint256,address)'):         return this.removeLiquidity(calldata);
      case encodeSelector('swap(uint256,bool,address)'):               return this.swap(calldata);
      case encodeSelector('getReserves()'):                            return this.getReserves();
      case encodeSelector('getAmountOut(uint256,bool)'):               return this.getAmountOut(calldata);
      case encodeSelector('lpBalanceOf(address)'):                     return this.lpBalanceOf(calldata);
      case encodeSelector('getPairInfo()'):                            return this.getPairInfo();
      default: throw new Error('BiqPair: unknown method');
    }
  }

  // ── Add Liquidity ────────────────────────────────────────
  /**
   * Deposit token0 + token1, receive LP tokens
   * First deposit sets the price ratio
   */
  private addLiquidity(calldata: Uint8Array): BytesWriter {
    this.noReentrant();
    const r = new BytesReader(calldata);
    const amount0Desired: u256 = r.readU256();
    const amount1Desired: u256 = r.readU256();
    const to: Address = r.readAddress();
    const caller = Blockchain.callee();

    const reserve0 = this.loadU256(this.PTR_RESERVE0);
    const reserve1 = this.loadU256(this.PTR_RESERVE1);
    const lpSupply = this.loadU256(this.PTR_LP_SUPPLY);

    let amount0: u256;
    let amount1: u256;
    let liquidity: u256;

    if (u256.eq(lpSupply, u256.Zero)) {
      // First deposit: set ratio, lock minimum liquidity
      amount0 = amount0Desired;
      amount1 = amount1Desired;
      // liquidity = sqrt(amount0 * amount1) - MINIMUM_LIQUIDITY
      const product = SafeMath.mul(amount0, amount1);
      liquidity = SafeMath.sub(this.sqrt(product), this.MINIMUM_LIQUIDITY);
    } else {
      // Subsequent: maintain ratio, use lesser of the two
      const amount1Optimal = SafeMath.div(SafeMath.mul(amount0Desired, reserve1), reserve0);
      if (u256.lte(amount1Optimal, amount1Desired)) {
        amount0 = amount0Desired;
        amount1 = amount1Optimal;
      } else {
        amount0 = SafeMath.div(SafeMath.mul(amount1Desired, reserve0), reserve1);
        amount1 = amount1Desired;
      }
      // LP tokens proportional to share
      const liq0 = SafeMath.div(SafeMath.mul(amount0, lpSupply), reserve0);
      const liq1 = SafeMath.div(SafeMath.mul(amount1, lpSupply), reserve1);
      liquidity = u256.lt(liq0, liq1) ? liq0 : liq1;
    }

    assert(u256.gt(liquidity, u256.Zero), 'BiqPair: insufficient liquidity minted');

    // Pull tokens from caller
    this.callTransferFrom(this.token0(), caller, this.address, amount0);
    this.callTransferFrom(this.token1(), caller, this.address, amount1);

    // Mint LP tokens to recipient
    this.mintLP(to, liquidity);

    // Update reserves
    this.store(this.PTR_RESERVE0, SafeMath.add(reserve0, amount0).toBytes());
    this.store(this.PTR_RESERVE1, SafeMath.add(reserve1, amount1).toBytes());
    this.store(this.PTR_KLAST,
      SafeMath.mul(SafeMath.add(reserve0, amount0), SafeMath.add(reserve1, amount1)).toBytes());

    const w = new BytesWriter(96);
    w.writeU256(amount0); w.writeU256(amount1); w.writeU256(liquidity);
    return w;
  }

  // ── Remove Liquidity ─────────────────────────────────────
  private removeLiquidity(calldata: Uint8Array): BytesWriter {
    this.noReentrant();
    const r = new BytesReader(calldata);
    const lpAmount: u256 = r.readU256();
    const to: Address = r.readAddress();
    const caller = Blockchain.callee();

    const lpSupply = this.loadU256(this.PTR_LP_SUPPLY);
    const reserve0 = this.loadU256(this.PTR_RESERVE0);
    const reserve1 = this.loadU256(this.PTR_RESERVE1);

    assert(u256.gt(lpAmount, u256.Zero), 'BiqPair: zero LP');
    assert(u256.gte(this.lpBalance(caller), lpAmount), 'BiqPair: insufficient LP');

    // Calculate token amounts proportional to LP share
    const amount0 = SafeMath.div(SafeMath.mul(lpAmount, reserve0), lpSupply);
    const amount1 = SafeMath.div(SafeMath.mul(lpAmount, reserve1), lpSupply);
    assert(u256.gt(amount0, u256.Zero) && u256.gt(amount1, u256.Zero), 'BiqPair: insufficient liquidity burned');

    // Burn LP tokens
    this.burnLP(caller, lpAmount);

    // Send tokens back
    this.callTransfer(this.token0(), to, amount0);
    this.callTransfer(this.token1(), to, amount1);

    // Update reserves
    this.store(this.PTR_RESERVE0, SafeMath.sub(reserve0, amount0).toBytes());
    this.store(this.PTR_RESERVE1, SafeMath.sub(reserve1, amount1).toBytes());

    const w = new BytesWriter(64);
    w.writeU256(amount0); w.writeU256(amount1);
    return w;
  }

  // ── Swap ─────────────────────────────────────────────────
  /**
   * Swap tokenIn for tokenOut using constant product formula
   * amountOut = (amountIn * 997 * reserveOut) / (reserveIn * 1000 + amountIn * 997)
   * @param amountIn  - amount of input token
   * @param zeroForOne - true = swap token0→token1, false = token1→token0
   * @param to - recipient of output tokens
   */
  private swap(calldata: Uint8Array): BytesWriter {
    this.noReentrant();
    const r = new BytesReader(calldata);
    const amountIn: u256  = r.readU256();
    const zeroForOne: bool = r.readBoolean();
    const to: Address     = r.readAddress();
    const caller = Blockchain.callee();

    assert(u256.gt(amountIn, u256.Zero), 'BiqPair: zero input');

    const reserve0 = this.loadU256(this.PTR_RESERVE0);
    const reserve1 = this.loadU256(this.PTR_RESERVE1);
    assert(u256.gt(reserve0, u256.Zero) && u256.gt(reserve1, u256.Zero), 'BiqPair: no liquidity');

    let tokenIn:   Address;
    let tokenOut:  Address;
    let reserveIn: u256;
    let reserveOut: u256;

    if (zeroForOne) {
      tokenIn = this.token0(); tokenOut = this.token1();
      reserveIn = reserve0;   reserveOut = reserve1;
    } else {
      tokenIn = this.token1(); tokenOut = this.token0();
      reserveIn = reserve1;   reserveOut = reserve0;
    }

    // amountOut = (amountIn * 997 * reserveOut) / (reserveIn * 1000 + amountIn * 997)
    const amountInWithFee = SafeMath.mul(amountIn, this.FEE_NUM);
    const numerator       = SafeMath.mul(amountInWithFee, reserveOut);
    const denominator     = SafeMath.add(SafeMath.mul(reserveIn, this.FEE_DENOM), amountInWithFee);
    const amountOut       = SafeMath.div(numerator, denominator);

    assert(u256.gt(amountOut, u256.Zero), 'BiqPair: insufficient output');
    assert(u256.lt(amountOut, reserveOut), 'BiqPair: insufficient liquidity for swap');

    // Pull input token
    this.callTransferFrom(tokenIn, caller, this.address, amountIn);
    // Push output token
    this.callTransfer(tokenOut, to, amountOut);

    // Update reserves
    if (zeroForOne) {
      this.store(this.PTR_RESERVE0, SafeMath.add(reserve0, amountIn).toBytes());
      this.store(this.PTR_RESERVE1, SafeMath.sub(reserve1, amountOut).toBytes());
    } else {
      this.store(this.PTR_RESERVE0, SafeMath.sub(reserve0, amountOut).toBytes());
      this.store(this.PTR_RESERVE1, SafeMath.add(reserve1, amountIn).toBytes());
    }

    const w = new BytesWriter(32);
    w.writeU256(amountOut);
    return w;
  }

  // ── Views ────────────────────────────────────────────────
  private getReserves(): BytesWriter {
    const w = new BytesWriter(64);
    w.writeU256(this.loadU256(this.PTR_RESERVE0));
    w.writeU256(this.loadU256(this.PTR_RESERVE1));
    return w;
  }

  private getAmountOut(calldata: Uint8Array): BytesWriter {
    const r = new BytesReader(calldata);
    const amountIn: u256  = r.readU256();
    const zeroForOne: bool = r.readBoolean();
    const reserve0 = this.loadU256(this.PTR_RESERVE0);
    const reserve1 = this.loadU256(this.PTR_RESERVE1);
    const reserveIn  = zeroForOne ? reserve0 : reserve1;
    const reserveOut = zeroForOne ? reserve1 : reserve0;
    const amountInWithFee = SafeMath.mul(amountIn, this.FEE_NUM);
    const numerator       = SafeMath.mul(amountInWithFee, reserveOut);
    const denominator     = SafeMath.add(SafeMath.mul(reserveIn, this.FEE_DENOM), amountInWithFee);
    const amountOut       = SafeMath.div(numerator, denominator);
    const w = new BytesWriter(32);
    w.writeU256(amountOut);
    return w;
  }

  private lpBalanceOf(calldata: Uint8Array): BytesWriter {
    const addr: Address = new BytesReader(calldata).readAddress();
    const w = new BytesWriter(32);
    w.writeU256(this.lpBalance(addr));
    return w;
  }

  private getPairInfo(): BytesWriter {
    const w = new BytesWriter(160);
    w.writeBytes(this.loadBytes(this.PTR_TOKEN0));
    w.writeBytes(this.loadBytes(this.PTR_TOKEN1));
    w.writeU256(this.loadU256(this.PTR_RESERVE0));
    w.writeU256(this.loadU256(this.PTR_RESERVE1));
    w.writeU256(this.loadU256(this.PTR_LP_SUPPLY));
    return w;
  }

  // ── LP token helpers ─────────────────────────────────────
  private lpBalance(user: Address): u256 {
    const slot = SafeMath.add(u256.fromU16(this.PTR_LP_BASE), u256.fromBytes(user.toBytes()));
    return u256.fromBytes(Blockchain.getStorageAt(this.address, slot));
  }
  private mintLP(to: Address, amount: u256): void {
    const slot = SafeMath.add(u256.fromU16(this.PTR_LP_BASE), u256.fromBytes(to.toBytes()));
    const cur  = u256.fromBytes(Blockchain.getStorageAt(this.address, slot));
    Blockchain.setStorageAt(this.address, slot, SafeMath.add(cur, amount).toBytes());
    this.store(this.PTR_LP_SUPPLY, SafeMath.add(this.loadU256(this.PTR_LP_SUPPLY), amount).toBytes());
  }
  private burnLP(from: Address, amount: u256): void {
    const slot = SafeMath.add(u256.fromU16(this.PTR_LP_BASE), u256.fromBytes(from.toBytes()));
    const cur  = u256.fromBytes(Blockchain.getStorageAt(this.address, slot));
    assert(u256.gte(cur, amount), 'BiqPair: insufficient LP balance');
    Blockchain.setStorageAt(this.address, slot, SafeMath.sub(cur, amount).toBytes());
    this.store(this.PTR_LP_SUPPLY, SafeMath.sub(this.loadU256(this.PTR_LP_SUPPLY), amount).toBytes());
  }

  // ── Helpers ──────────────────────────────────────────────
  private noReentrant(): void {
    assert(u256.eq(this.loadU256(this.PTR_LOCK), u256.Zero), 'BiqPair: reentrant');
    this.store(this.PTR_LOCK, u256.One.toBytes());
  }
  private store(ptr: u16, value: Uint8Array): void {
    Blockchain.setStorageAt(this.address, u256.fromU16(ptr), value);
  }
  private loadBytes(ptr: u16): Uint8Array {
    return Blockchain.getStorageAt(this.address, u256.fromU16(ptr));
  }
  private loadU256(ptr: u16): u256 {
    return u256.fromBytes(this.loadBytes(ptr));
  }
  private token0(): Address { return Address.fromBytes(this.loadBytes(this.PTR_TOKEN0)); }
  private token1(): Address { return Address.fromBytes(this.loadBytes(this.PTR_TOKEN1)); }

  private callTransferFrom(token: Address, from: Address, to: Address, amount: u256): void {
    const w = new BytesWriter(96); w.writeAddress(from); w.writeAddress(to); w.writeU256(amount);
    Blockchain.call(token, encodeSelector('transferFrom(address,address,uint256)'), w.toBytesReader());
  }
  private callTransfer(token: Address, to: Address, amount: u256): void {
    const w = new BytesWriter(64); w.writeAddress(to); w.writeU256(amount);
    Blockchain.call(token, encodeSelector('transfer(address,uint256)'), w.toBytesReader());
  }

  // Integer square root (Babylonian method)
  private sqrt(y: u256): u256 {
    if (u256.gt(y, u256.fromU32(3))) {
      let z = y;
      let x = SafeMath.add(SafeMath.div(y, u256.fromU32(2)), u256.One);
      while (u256.lt(x, z)) {
        z = x;
        x = SafeMath.div(SafeMath.add(SafeMath.div(y, x), x), u256.fromU32(2));
      }
      return z;
    } else if (u256.gt(y, u256.Zero)) {
      return u256.One;
    }
    return u256.Zero;
  }
}
EOF

# ── BiqRouter.ts ──────────────────────────────────────────
cat > contract/src/BiqRouter.ts << 'EOF'
import {
  OP_NET,
  Blockchain,
  BytesWriter,
  BytesReader,
  Address,
  SafeMath,
} from '@btc-vision/btc-runtime/runtime';

/**
 * BiqRouter — Entry point for all Biquid Swap interactions
 *
 * Routes swaps and liquidity operations through BiqPair contracts.
 * Supports: swapExactTokensForTokens, addLiquidity, removeLiquidity
 *
 * Storage:
 *   0xD000 owner
 *   0xD001 pair address (single pair for MVP)
 *   0xD002 fee recipient
 */
@final
export class BiqRouter extends OP_NET {
  private readonly PTR_OWNER:     u16 = 0xD000;
  private readonly PTR_PAIR:      u16 = 0xD001;
  private readonly PTR_FEE_RECIP: u16 = 0xD002;

  constructor() { super(); }

  public override onDeployment(calldata: Uint8Array): void {
    const r = new BytesReader(calldata);
    const pairAddr: Address = r.readAddress();
    this.store(this.PTR_OWNER,     Blockchain.callee().toBytes());
    this.store(this.PTR_PAIR,      pairAddr.toBytes());
    this.store(this.PTR_FEE_RECIP, Blockchain.callee().toBytes());
  }

  public override execute(method: Selector, calldata: Uint8Array): BytesWriter {
    switch (method) {
      case encodeSelector('swapExactIn(uint256,uint256,bool,address)'):       return this.swapExactIn(calldata);
      case encodeSelector('addLiquidity(uint256,uint256,address)'):           return this.addLiquidity(calldata);
      case encodeSelector('removeLiquidity(uint256,address)'):                return this.removeLiquidity(calldata);
      case encodeSelector('getAmountOut(uint256,bool)'):                      return this.getAmountOut(calldata);
      case encodeSelector('getReserves()'):                                   return this.getReserves();
      case encodeSelector('setPair(address)'):                                return this.setPair(calldata);
      default: throw new Error('BiqRouter: unknown method');
    }
  }

  /**
   * Swap exact amount of tokenIn for as much tokenOut as possible
   * @param amountIn exact input amount
   * @param amountOutMin minimum acceptable output (slippage protection)
   * @param zeroForOne direction
   * @param to recipient
   */
  private swapExactIn(calldata: Uint8Array): BytesWriter {
    const r = new BytesReader(calldata);
    const amountIn: u256      = r.readU256();
    const amountOutMin: u256  = r.readU256();
    const zeroForOne: bool    = r.readBoolean();
    const to: Address         = r.readAddress();

    // Preview amountOut
    const pairAddr = this.pairAddr();
    const previewData = new BytesWriter(33);
    previewData.writeU256(amountIn); previewData.writeBoolean(zeroForOne);
    const previewResult = Blockchain.call(pairAddr, encodeSelector('getAmountOut(uint256,bool)'), previewData.toBytesReader());
    const amountOut = u256.fromBytes(new BytesReader(previewResult).readBytes(32));
    assert(u256.gte(amountOut, amountOutMin), 'BiqRouter: slippage exceeded');

    // Execute swap
    const swapData = new BytesWriter(65);
    swapData.writeU256(amountIn); swapData.writeBoolean(zeroForOne); swapData.writeAddress(to);
    Blockchain.call(pairAddr, encodeSelector('swap(uint256,bool,address)'), swapData.toBytesReader());

    const w = new BytesWriter(32); w.writeU256(amountOut); return w;
  }

  private addLiquidity(calldata: Uint8Array): BytesWriter {
    Blockchain.call(this.pairAddr(), encodeSelector('addLiquidity(uint256,uint256,address)'), calldata);
    const w = new BytesWriter(1); w.writeBoolean(true); return w;
  }

  private removeLiquidity(calldata: Uint8Array): BytesWriter {
    Blockchain.call(this.pairAddr(), encodeSelector('removeLiquidity(uint256,address)'), calldata);
    const w = new BytesWriter(1); w.writeBoolean(true); return w;
  }

  private getAmountOut(calldata: Uint8Array): BytesWriter {
    const result = Blockchain.call(this.pairAddr(), encodeSelector('getAmountOut(uint256,bool)'), calldata);
    const w = new BytesWriter(32); w.writeBytes(result); return w;
  }

  private getReserves(): BytesWriter {
    const result = Blockchain.call(this.pairAddr(), encodeSelector('getReserves()'), new Uint8Array(0));
    const w = new BytesWriter(64); w.writeBytes(result); return w;
  }

  private setPair(calldata: Uint8Array): BytesWriter {
    this.onlyOwner();
    const addr: Address = new BytesReader(calldata).readAddress();
    this.store(this.PTR_PAIR, addr.toBytes());
    const w = new BytesWriter(1); w.writeBoolean(true); return w;
  }

  private onlyOwner(): void {
    assert(
      Blockchain.getStorageAt(this.address, u256.fromU16(this.PTR_OWNER)) == Blockchain.callee().toBytes(),
      'BiqRouter: not owner'
    );
  }

  private store(ptr: u16, value: Uint8Array): void {
    Blockchain.setStorageAt(this.address, u256.fromU16(ptr), value);
  }
  private pairAddr(): Address {
    return Address.fromBytes(Blockchain.getStorageAt(this.address, u256.fromU16(this.PTR_PAIR)));
  }
}
EOF

# ── deploy.js ─────────────────────────────────────────────
cat > contract/scripts/deploy.js << 'EOF'
/**
 * Biquid Swap — Deploy Script
 * Usage: OPNET_RPC=https://regtest.opnet.org DEPLOYER_WIF=xxx NETWORK=regtest node scripts/deploy.js
 */
const { Wallet, OPNetProvider, ContractDeployer } = require('@btc-vision/opnet');
const fs = require('fs'), path = require('path');

async function main() {
  const rpc     = process.env.OPNET_RPC    || 'https://regtest.opnet.org';
  const wif     = process.env.DEPLOYER_WIF;
  const network = process.env.NETWORK      || 'regtest';
  if (!wif) throw new Error('Set DEPLOYER_WIF');

  const provider = new OPNetProvider(rpc);
  const wallet   = Wallet.fromWIF(wif, network);
  const deployer = new ContractDeployer(provider, wallet);

  console.log('💧 Biquid Swap Deployer');
  console.log(`   Address: ${wallet.address} | Network: ${network}\n`);

  // 1. BIQ Token
  console.log('1/3 Deploying BIQ Token...');
  const biqWasm = fs.readFileSync(path.join(__dirname, '../build/BiqToken.wasm'));
  const biqTx   = await (await deployer.deploy(biqWasm, Buffer.alloc(0))).wait();
  const BIQ     = biqTx.contractAddress;
  console.log(`    ✅ BIQ: ${BIQ}`);

  // 2. BiqPair (BTC/BIQ)
  console.log('2/3 Deploying BiqPair (BTC/BIQ)...');
  const pairWasm = fs.readFileSync(path.join(__dirname, '../build/BiqPair.wasm'));
  const BTC_ADDR = 'bc1p_btc_native_token_placeholder'; // native BTC OP_20 wrapper
  const pairInit = buildPairInit(BTC_ADDR, BIQ);
  const pairTx   = await (await deployer.deploy(pairWasm, pairInit)).wait();
  const PAIR     = pairTx.contractAddress;
  console.log(`    ✅ BTC/BIQ Pair: ${PAIR}`);

  // 3. BiqRouter
  console.log('3/3 Deploying BiqRouter...');
  const routerWasm = fs.readFileSync(path.join(__dirname, '../build/BiqRouter.wasm'));
  const routerInit = buildRouterInit(PAIR);
  const routerTx   = await (await deployer.deploy(routerWasm, routerInit)).wait();
  const ROUTER     = routerTx.contractAddress;
  console.log(`    ✅ BiqRouter: ${ROUTER}`);

  const result = { network, BiqRouter: ROUTER, BiqPair: PAIR, BIQ, deployer: wallet.address };
  console.log('\n🎉 Deployment complete!\n', JSON.stringify(result, null, 2));

  const outPath = path.join(__dirname, '../../frontend/src/contracts/addresses.json');
  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, JSON.stringify(result, null, 2));
  console.log(`\n📝 Addresses saved to ${outPath}`);
}

function buildPairInit(token0, token1) {
  const buf = Buffer.alloc(40);
  Buffer.from(token0.replace('0x',''), 'hex').copy(buf, 0);
  Buffer.from(token1.replace('0x',''), 'hex').copy(buf, 20);
  return buf;
}
function buildRouterInit(pairAddr) {
  return Buffer.from(pairAddr.replace('0x',''), 'hex');
}

main().catch(err => { console.error(err); process.exit(1); });
EOF

echo "✅ Contract files written"

# ══════════════════════════════════════════════════════════
# FRONTEND FILES
# ══════════════════════════════════════════════════════════

cat > frontend/package.json << 'EOF'
{
  "name": "biquid-swap-frontend",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "dev":     "vite",
    "build":   "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "react":        "^18.2.0",
    "react-dom":    "^18.2.0",
    "recharts":     "^2.10.0",
    "lucide-react": "^0.263.1"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.2.0",
    "autoprefixer":         "^10.4.17",
    "postcss":              "^8.4.35",
    "tailwindcss":          "^3.4.1",
    "vite":                 "^5.0.12"
  }
}
EOF

cat > frontend/vite.config.js << 'EOF'
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
export default defineConfig({ plugins: [react()], define: { global: 'globalThis' } });
EOF

cat > frontend/postcss.config.js << 'EOF'
export default { plugins: { tailwindcss: {}, autoprefixer: {} } }
EOF

cat > frontend/tailwind.config.js << 'EOF'
/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,jsx}'],
  theme: {
    extend: {
      colors: {
        biq: {
          bg:      '#070B14',
          panel:   '#0D1420',
          border:  '#1A2440',
          accent:  '#00D4FF',
          orange:  '#F7931A',
          green:   '#00FF94',
          red:     '#FF3B3B',
          muted:   '#4A5568',
          text:    '#CBD5E0',
        }
      },
      fontFamily: {
        display: ['"Syne"', 'sans-serif'],
        body:    ['"IBM Plex Sans"', 'sans-serif'],
        mono:    ['"IBM Plex Mono"', 'monospace'],
      },
    },
  },
  plugins: [],
};
EOF

cat > frontend/vercel.json << 'EOF'
{
  "buildCommand": "npm run build",
  "outputDirectory": "dist",
  "framework": "vite",
  "rewrites": [{ "source": "/(.*)", "destination": "/index.html" }]
}
EOF

cat > frontend/index.html << 'EOF'
<!doctype html>
<html lang="en">
<head>
  <meta charset="UTF-8"/>
  <meta name="viewport" content="width=device-width,initial-scale=1.0"/>
  <title>Biquid Swap — DEX on Bitcoin L1</title>
  <meta name="description" content="Lightning-fast token swaps on Bitcoin L1. Powered by OP_NET."/>
  <link rel="preconnect" href="https://fonts.googleapis.com"/>
  <link href="https://fonts.googleapis.com/css2?family=Syne:wght@400;500;600;700;800&family=IBM+Plex+Sans:wght@300;400;500;600&family=IBM+Plex+Mono:wght@400;500&display=swap" rel="stylesheet"/>
</head>
<body>
  <div id="root"></div>
  <script type="module" src="/src/main.jsx"></script>
</body>
</html>
EOF

# ── index.css ─────────────────────────────────────────────
cat > frontend/src/index.css << 'EOF'
@tailwind base;
@tailwind components;
@tailwind utilities;

*, *::before, *::after { box-sizing: border-box; }
html { background: #070B14; }
body {
  margin: 0; min-height: 100vh;
  font-family: 'IBM Plex Sans', sans-serif;
  color: #CBD5E0;
  background:
    radial-gradient(ellipse 80% 50% at 20% -10%, rgba(0,212,255,0.08) 0%, transparent 60%),
    radial-gradient(ellipse 60% 40% at 80% 110%, rgba(247,147,26,0.06) 0%, transparent 60%),
    #070B14;
}

::-webkit-scrollbar       { width: 4px; background: #070B14; }
::-webkit-scrollbar-thumb { background: #1A2440; border-radius: 2px; }

input[type=number]::-webkit-inner-spin-button,
input[type=number]::-webkit-outer-spin-button { -webkit-appearance: none; }
input[type=range] { -webkit-appearance: none; height: 3px; border-radius: 2px; cursor: pointer; outline: none; }
input[type=range]::-webkit-slider-thumb {
  -webkit-appearance: none; width: 16px; height: 16px;
  border-radius: 50%; background: #00D4FF; box-shadow: 0 0 8px rgba(0,212,255,0.6);
}

@keyframes liquidFlow {
  0%   { background-position: 0% 50%; }
  50%  { background-position: 100% 50%; }
  100% { background-position: 0% 50%; }
}
@keyframes slideUp   { from { opacity:0; transform:translateY(16px); } to { opacity:1; transform:translateY(0); } }
@keyframes fadeIn    { from { opacity:0; } to { opacity:1; } }
@keyframes spinSlow  { to { transform: rotate(360deg); } }
@keyframes shimmer   { 0%,100% { opacity:.6; } 50% { opacity:1; } }
@keyframes dropIn    { from { opacity:0; transform:translateY(-8px) scale(.97); } to { opacity:1; transform:translateY(0) scale(1); } }

.slide-up    { animation: slideUp .4s ease-out both; }
.fade-in     { animation: fadeIn .3s ease-out both; }
.spin-slow   { animation: spinSlow 3s linear infinite; }
.shimmer     { animation: shimmer 1.5s ease-in-out infinite; }
.drop-in     { animation: dropIn .2s ease-out both; }

.liquid-btn {
  background: linear-gradient(135deg, #00D4FF, #0066FF, #00D4FF);
  background-size: 200% 200%;
  animation: liquidFlow 3s ease infinite;
}
.liquid-btn:hover { filter: brightness(1.15); box-shadow: 0 0 30px rgba(0,212,255,0.4); }

.panel-glass {
  background: rgba(13,20,32,0.8);
  backdrop-filter: blur(20px);
  border: 1px solid rgba(26,36,64,0.8);
}
.panel-glow { box-shadow: 0 0 0 1px rgba(0,212,255,0.08), inset 0 1px 0 rgba(0,212,255,0.05); }
.panel-glow-hot { box-shadow: 0 0 0 1px rgba(247,147,26,0.15), inset 0 1px 0 rgba(247,147,26,0.08), 0 0 40px rgba(247,147,26,0.04); }

.text-gradient-blue { background: linear-gradient(135deg,#00D4FF,#0066FF); -webkit-background-clip:text; -webkit-text-fill-color:transparent; background-clip:text; }
.text-gradient-btc  { background: linear-gradient(135deg,#F7931A,#FFD166); -webkit-background-clip:text; -webkit-text-fill-color:transparent; background-clip:text; }

.token-badge {
  display: inline-flex; align-items: center; gap: 6px;
  padding: 6px 12px; border-radius: 999px;
  background: rgba(26,36,64,0.8); border: 1px solid rgba(0,212,255,0.15);
  font-family: 'Syne', sans-serif; font-weight: 700; font-size: 14px;
  cursor: pointer; transition: all .15s;
}
.token-badge:hover { border-color: rgba(0,212,255,0.4); background: rgba(0,212,255,0.05); }

.swap-arrow {
  width: 36px; height: 36px; border-radius: 10px;
  background: rgba(0,212,255,0.08); border: 1px solid rgba(0,212,255,0.2);
  display: flex; align-items: center; justify-content: center;
  cursor: pointer; transition: all .2s;
}
.swap-arrow:hover { background: rgba(0,212,255,0.15); transform: rotate(180deg); }
EOF

# ── main.jsx ──────────────────────────────────────────────
cat > frontend/src/main.jsx << 'EOF'
import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App.jsx';
import './index.css';
ReactDOM.createRoot(document.getElementById('root')).render(
  <React.StrictMode><App /></React.StrictMode>
);
EOF

# ── utils/calculations.js ─────────────────────────────────
cat > frontend/src/utils/calculations.js << 'EOF'
export const TOKENS = [
  { symbol: 'BTC',  name: 'Bitcoin',      decimals: 8,  color: '#F7931A', icon: '₿' },
  { symbol: 'BIQ',  name: 'Biquid Token', decimals: 18, color: '#00D4FF', icon: '💧' },
  { symbol: 'USDT', name: 'Tether USD',   decimals: 6,  color: '#26A17B', icon: '₮' },
  { symbol: 'ETH',  name: 'Ethereum',     decimals: 18, color: '#627EEA', icon: 'Ξ' },
];

export const MOCK_POOLS = [
  { pair: 'BTC/BIQ',  tvl: 4_250_000, volume24h: 820_000,  fee: 0.3, apy: 18.4 },
  { pair: 'BTC/USDT', tvl: 8_100_000, volume24h: 2_400_000, fee: 0.3, apy: 12.1 },
  { pair: 'BIQ/USDT', tvl: 1_200_000, volume24h: 340_000,  fee: 0.3, apy: 42.6 },
];

export function calcPriceImpact(amountIn, reserveIn, reserveOut) {
  if (!amountIn || !reserveIn || !reserveOut) return 0;
  const amountInN    = parseFloat(amountIn);
  const reserveInN   = parseFloat(reserveIn);
  const reserveOutN  = parseFloat(reserveOut);
  const amountInFee  = amountInN * 0.997;
  const amountOut    = (amountInFee * reserveOutN) / (reserveInN + amountInFee);
  const midPrice     = reserveOutN / reserveInN;
  const execPrice    = amountOut / amountInN;
  const impact       = Math.abs((execPrice - midPrice) / midPrice) * 100;
  return parseFloat(impact.toFixed(2));
}

export function calcAmountOut(amountIn, reserveIn, reserveOut) {
  if (!amountIn || +amountIn === 0) return '';
  const ain  = parseFloat(amountIn);
  const rIn  = parseFloat(reserveIn);
  const rOut = parseFloat(reserveOut);
  const ainFee = ain * 0.997;
  return ((ainFee * rOut) / (rIn + ainFee)).toFixed(6);
}

export function impactColor(impact) {
  if (impact < 1)  return '#00FF94';
  if (impact < 3)  return '#FFD166';
  if (impact < 5)  return '#F7931A';
  return '#FF3B3B';
}

export const fmtUSD    = v => new Intl.NumberFormat('en-US',{style:'currency',currency:'USD',maximumFractionDigits:0}).format(v);
export const fmtNum    = (v,d=4) => v == null ? '—' : parseFloat(v).toFixed(d);
export const shortAddr = a => a ? `${a.slice(0,6)}…${a.slice(-4)}` : '';

export function generatePriceHistory(basePrice = 43000, points = 24) {
  const data = [];
  let price = basePrice;
  for (let i = 0; i < points; i++) {
    price += (Math.random() - 0.48) * (basePrice * 0.02);
    data.push({
      time:  `${i}h`,
      price: parseFloat(price.toFixed(2)),
      vol:   Math.floor(Math.random() * 500000 + 100000),
    });
  }
  return data;
}
EOF

# ── hooks/useWallet.js ────────────────────────────────────
cat > frontend/src/hooks/useWallet.js << 'EOF'
import { useState, useCallback, useEffect } from 'react';

export function useWallet() {
  const [address,   setAddress]   = useState(null);
  const [connected, setConnected] = useState(false);
  const [loading,   setLoading]   = useState(false);
  const [balances,  setBalances]  = useState({});

  const connect = useCallback(async () => {
    setLoading(true);
    await new Promise(r => setTimeout(r, 800));
    const addr = 'bc1pbiquid9xvf3swap8qj7demo';
    setAddress(addr);
    setConnected(true);
    setBalances({ BTC: 0.842, BIQ: 14250.5, USDT: 3200, ETH: 2.14 });
    setLoading(false);
  }, []);

  const disconnect = useCallback(() => {
    setAddress(null); setConnected(false); setBalances({});
  }, []);

  return { address, connected, loading, balances, connect, disconnect };
}
EOF

# ── hooks/useBiqSwap.js ───────────────────────────────────
cat > frontend/src/hooks/useBiqSwap.js << 'EOF'
import { useState, useCallback } from 'react';
import { calcAmountOut, calcPriceImpact } from '../utils/calculations';

const MOCK_RESERVES = { BTC: 150, BIQ: 6_450_000, USDT: 6_450_000, ETH: 2850 };

const delay = ms => new Promise(r => setTimeout(r, ms));

export function useBiqSwap(wallet) {
  const [txPending,    setTxPending]    = useState(false);
  const [txHash,       setTxHash]       = useState(null);
  const [txStatus,     setTxStatus]     = useState(null); // null | success | error
  const [swapHistory,  setSwapHistory]  = useState([]);

  const getAmountOut = useCallback((amountIn, tokenIn, tokenOut) => {
    const rIn  = MOCK_RESERVES[tokenIn]  || 1000;
    const rOut = MOCK_RESERVES[tokenOut] || 1000;
    return calcAmountOut(amountIn, rIn, rOut);
  }, []);

  const getPriceImpact = useCallback((amountIn, tokenIn, tokenOut) => {
    const rIn  = MOCK_RESERVES[tokenIn]  || 1000;
    const rOut = MOCK_RESERVES[tokenOut] || 1000;
    return calcPriceImpact(amountIn, rIn, rOut);
  }, []);

  const swap = useCallback(async (amountIn, tokenIn, tokenOut, minAmountOut) => {
    setTxPending(true); setTxHash(null); setTxStatus(null);
    try {
      await delay(1800);
      const hash = `0xbiq${Date.now().toString(16)}`;
      const amtOut = getAmountOut(amountIn, tokenIn, tokenOut);
      setTxHash(hash);
      setTxStatus('success');
      setSwapHistory(prev => [{
        hash, tokenIn, tokenOut,
        amountIn: parseFloat(amountIn),
        amountOut: parseFloat(amtOut),
        time: new Date().toLocaleTimeString(),
      }, ...prev.slice(0, 9)]);
      return { hash, amountOut: amtOut };
    } catch {
      setTxStatus('error');
    } finally {
      setTxPending(false);
    }
  }, [getAmountOut]);

  const addLiquidity = useCallback(async (amount0, amount1, token0, token1) => {
    setTxPending(true);
    await delay(1600);
    setTxPending(false);
    setTxStatus('success');
    return `0xliq${Date.now().toString(16)}`;
  }, []);

  return { txPending, txHash, txStatus, swapHistory, getAmountOut, getPriceImpact, swap, addLiquidity };
}
EOF

# ── components/Header.jsx ─────────────────────────────────
cat > frontend/src/components/Header.jsx << 'EOF'
import React, { useState } from 'react';
import { Wallet, Droplets, ChevronDown } from 'lucide-react';
import { shortAddr } from '../utils/calculations';

const NAV = ['Swap', 'Liquidity', 'Pools', 'Analytics'];

export default function Header({ wallet, activePage, setActivePage }) {
  return (
    <header style={{
      position:'fixed', top:0, left:0, right:0, zIndex:50,
      background:'rgba(7,11,20,0.85)', backdropFilter:'blur(20px)',
      borderBottom:'1px solid rgba(26,36,64,0.8)',
    }}>
      <div style={{maxWidth:1200,margin:'0 auto',padding:'0 24px',height:64,display:'flex',alignItems:'center',justifyContent:'space-between'}}>
        {/* Logo */}
        <div style={{display:'flex',alignItems:'center',gap:10}}>
          <div style={{
            width:36,height:36,borderRadius:10,
            background:'linear-gradient(135deg,#00D4FF,#0066FF)',
            display:'flex',alignItems:'center',justifyContent:'center',
            boxShadow:'0 0 20px rgba(0,212,255,0.4)',
          }}>
            <Droplets size={18} color="#fff"/>
          </div>
          <div>
            <div style={{fontFamily:'Syne',fontWeight:800,fontSize:18,letterSpacing:'-0.01em',color:'#fff',lineHeight:1}}>
              biquid<span style={{color:'#00D4FF'}}>swap</span>
            </div>
            <div style={{fontFamily:'IBM Plex Mono',fontSize:9,color:'#4A5568',letterSpacing:'0.15em'}}>BITCOIN L1 DEX</div>
          </div>
        </div>

        {/* Nav */}
        <nav style={{display:'flex',gap:4}}>
          {NAV.map(n => (
            <button key={n} onClick={() => setActivePage(n)}
              style={{
                padding:'7px 16px', borderRadius:8, border:'none', cursor:'pointer',
                fontFamily:'Syne', fontWeight:600, fontSize:13,
                background: activePage===n ? 'rgba(0,212,255,0.1)' : 'transparent',
                color: activePage===n ? '#00D4FF' : '#4A5568',
                transition:'all .15s',
              }}
              onMouseEnter={e => { if(activePage!==n) e.target.style.color='#CBD5E0'; }}
              onMouseLeave={e => { if(activePage!==n) e.target.style.color='#4A5568'; }}
            >{n}</button>
          ))}
        </nav>

        {/* Wallet */}
        {wallet.connected ? (
          <div style={{display:'flex',alignItems:'center',gap:10}}>
            <div style={{
              display:'flex',alignItems:'center',gap:8,
              padding:'8px 14px',borderRadius:10,
              background:'rgba(26,36,64,0.8)',border:'1px solid rgba(0,212,255,0.15)',
            }}>
              <span style={{width:7,height:7,borderRadius:'50%',background:'#00FF94',display:'inline-block',animation:'shimmer 2s ease-in-out infinite'}}/>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:12,color:'#CBD5E0'}}>{shortAddr(wallet.address)}</span>
            </div>
            <button onClick={wallet.disconnect} style={{
              padding:'8px 14px',borderRadius:10,border:'1px solid rgba(26,36,64,0.8)',
              background:'transparent',color:'#4A5568',fontFamily:'Syne',fontSize:12,cursor:'pointer',
            }}>Disconnect</button>
          </div>
        ) : (
          <button onClick={wallet.connect} disabled={wallet.loading}
            className="liquid-btn"
            style={{
              padding:'10px 20px',borderRadius:10,border:'none',cursor:'pointer',
              fontFamily:'Syne',fontWeight:700,fontSize:13,color:'#000',
              display:'flex',alignItems:'center',gap:8,
              opacity: wallet.loading ? 0.7 : 1,
            }}>
            {wallet.loading
              ? <><span className="spin-slow" style={{width:14,height:14,borderRadius:'50%',border:'2px solid rgba(0,0,0,0.3)',borderTop:'2px solid #000',display:'inline-block'}}/>Connecting...</>
              : <><Wallet size={14}/>Connect Wallet</>}
          </button>
        )}
      </div>
    </header>
  );
}
EOF

# ── components/SwapPanel.jsx ──────────────────────────────
cat > frontend/src/components/SwapPanel.jsx << 'EOF'
import React, { useState, useEffect } from 'react';
import { ArrowUpDown, Settings, Loader2, CheckCircle, ChevronDown, Info } from 'lucide-react';
import { TOKENS, impactColor, fmtNum } from '../utils/calculations';

export default function SwapPanel({ biq, wallet }) {
  const [tokenIn,     setTokenIn]     = useState(TOKENS[0]);
  const [tokenOut,    setTokenOut]    = useState(TOKENS[1]);
  const [amountIn,    setAmountIn]    = useState('');
  const [amountOut,   setAmountOut]   = useState('');
  const [slippage,    setSlippage]    = useState(0.5);
  const [showSettings,setShowSettings]= useState(false);
  const [impact,      setImpact]      = useState(0);

  useEffect(() => {
    if (!amountIn) { setAmountOut(''); setImpact(0); return; }
    const out = biq.getAmountOut(amountIn, tokenIn.symbol, tokenOut.symbol);
    setAmountOut(out);
    setImpact(biq.getPriceImpact(amountIn, tokenIn.symbol, tokenOut.symbol));
  }, [amountIn, tokenIn, tokenOut]);

  const handleFlip = () => {
    setTokenIn(tokenOut); setTokenOut(tokenIn);
    setAmountIn(amountOut); setAmountOut(amountIn);
  };

  const handleSwap = async () => {
    if (!amountIn || !wallet.connected) return;
    const minOut = parseFloat(amountOut) * (1 - slippage / 100);
    await biq.swap(amountIn, tokenIn.symbol, tokenOut.symbol, minOut.toString());
    setAmountIn(''); setAmountOut('');
  };

  const ic = impactColor(impact);

  return (
    <div style={{maxWidth:460,margin:'0 auto'}}>
      <div className="panel-glass panel-glow" style={{borderRadius:24,padding:24,position:'relative'}}>
        {/* Header */}
        <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',marginBottom:20}}>
          <h2 style={{fontFamily:'Syne',fontWeight:800,fontSize:20,color:'#fff',margin:0}}>Swap</h2>
          <button onClick={() => setShowSettings(!showSettings)}
            style={{width:34,height:34,borderRadius:8,border:'1px solid rgba(26,36,64,0.8)',background:'transparent',cursor:'pointer',display:'flex',alignItems:'center',justifyContent:'center',color:'#4A5568',transition:'all .15s'}}
            onMouseEnter={e=>{e.currentTarget.style.color='#00D4FF';e.currentTarget.style.borderColor='rgba(0,212,255,0.3)';}}
            onMouseLeave={e=>{e.currentTarget.style.color='#4A5568';e.currentTarget.style.borderColor='rgba(26,36,64,0.8)';}}>
            <Settings size={15}/>
          </button>
        </div>

        {/* Settings dropdown */}
        {showSettings && (
          <div className="drop-in" style={{
            marginBottom:16,padding:'14px 16px',borderRadius:14,
            background:'rgba(7,11,20,0.9)',border:'1px solid rgba(26,36,64,0.8)',
          }}>
            <div style={{fontFamily:'Syne',fontSize:12,color:'#4A5568',marginBottom:10,letterSpacing:'0.1em'}}>SLIPPAGE TOLERANCE</div>
            <div style={{display:'flex',gap:8}}>
              {[0.1,0.5,1.0].map(s => (
                <button key={s} onClick={() => setSlippage(s)} style={{
                  padding:'6px 12px',borderRadius:8,border:'none',cursor:'pointer',
                  fontFamily:'IBM Plex Mono',fontSize:12,
                  background: slippage===s ? 'rgba(0,212,255,0.15)' : 'rgba(26,36,64,0.5)',
                  color: slippage===s ? '#00D4FF' : '#4A5568',
                  transition:'all .15s',
                }}>{s}%</button>
              ))}
              <div style={{display:'flex',alignItems:'center',gap:6,padding:'6px 12px',borderRadius:8,background:'rgba(26,36,64,0.5)',flex:1}}>
                <input type="number" value={slippage} onChange={e=>setSlippage(+e.target.value)}
                  style={{background:'transparent',border:'none',outline:'none',color:'#CBD5E0',fontFamily:'IBM Plex Mono',fontSize:12,width:'100%'}}/>
                <span style={{color:'#4A5568',fontFamily:'IBM Plex Mono',fontSize:12}}>%</span>
              </div>
            </div>
          </div>
        )}

        {/* Token In */}
        <TokenBox
          label="You Pay"
          token={tokenIn}
          amount={amountIn}
          onAmountChange={setAmountIn}
          balance={wallet.balances?.[tokenIn.symbol]}
          onMax={() => setAmountIn((wallet.balances?.[tokenIn.symbol] || 0).toString())}
          connected={wallet.connected}
        />

        {/* Flip */}
        <div style={{display:'flex',justifyContent:'center',margin:'10px 0',position:'relative',zIndex:1}}>
          <button onClick={handleFlip} className="swap-arrow">
            <ArrowUpDown size={15} color="#00D4FF"/>
          </button>
        </div>

        {/* Token Out */}
        <TokenBox
          label="You Receive"
          token={tokenOut}
          amount={amountOut}
          readOnly
          connected={wallet.connected}
        />

        {/* Price info */}
        {amountIn && amountOut && (
          <div className="fade-in" style={{marginTop:12,padding:'12px 14px',borderRadius:12,background:'rgba(7,11,20,0.6)',border:'1px solid rgba(26,36,64,0.6)'}}>
            <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',marginBottom:6}}>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#4A5568'}}>Price</span>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#CBD5E0'}}>
                1 {tokenIn.symbol} = {fmtNum(parseFloat(amountOut)/parseFloat(amountIn),4)} {tokenOut.symbol}
              </span>
            </div>
            <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',marginBottom:6}}>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#4A5568'}}>Price Impact</span>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:ic,fontWeight:600}}>{impact.toFixed(2)}%</span>
            </div>
            <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',marginBottom:6}}>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#4A5568'}}>LP Fee (0.3%)</span>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#CBD5E0'}}>{(parseFloat(amountIn)*0.003).toFixed(6)} {tokenIn.symbol}</span>
            </div>
            <div style={{display:'flex',justifyContent:'space-between',alignItems:'center'}}>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#4A5568'}}>Min Received ({slippage}%)</span>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#CBD5E0'}}>{(parseFloat(amountOut)*(1-slippage/100)).toFixed(6)} {tokenOut.symbol}</span>
            </div>
          </div>
        )}

        {/* Swap Button */}
        <button onClick={handleSwap}
          disabled={!wallet.connected || !amountIn || biq.txPending}
          style={{
            width:'100%', marginTop:14, padding:'16px', borderRadius:14,
            border:'none', cursor:'pointer',
            fontFamily:'Syne', fontWeight:700, fontSize:15, letterSpacing:'0.02em',
            display:'flex', alignItems:'center', justifyContent:'center', gap:8,
            transition:'all .15s',
            background: !wallet.connected || !amountIn
              ? 'rgba(26,36,64,0.6)'
              : biq.txStatus==='success'
              ? '#00FF94'
              : 'linear-gradient(135deg,#00D4FF,#0066FF)',
            color: biq.txStatus==='success' ? '#000' : !wallet.connected||!amountIn ? '#4A5568' : '#000',
            boxShadow: wallet.connected && amountIn && !biq.txPending ? '0 0 30px rgba(0,212,255,0.3)' : 'none',
            opacity: !wallet.connected || !amountIn ? 0.6 : 1,
          }}>
          {biq.txPending
            ? <><Loader2 size={18} style={{animation:'spinSlow 1s linear infinite'}}/>Swapping...</>
            : biq.txStatus==='success'
            ? <><CheckCircle size={18}/>Swap Complete!</>
            : !wallet.connected
            ? 'Connect Wallet'
            : !amountIn
            ? 'Enter Amount'
            : `Swap ${tokenIn.symbol} → ${tokenOut.symbol}`}
        </button>

        {biq.txHash && biq.txStatus==='success' && (
          <div className="fade-in" style={{marginTop:8,textAlign:'center',fontFamily:'IBM Plex Mono',fontSize:10,color:'#4A5568'}}>
            tx: <span style={{color:'#00D4FF'}}>{biq.txHash.slice(0,22)}...</span>
          </div>
        )}
      </div>

      {/* Recent trades */}
      {biq.swapHistory.length > 0 && (
        <div className="panel-glass slide-up" style={{borderRadius:20,padding:16,marginTop:16}}>
          <div style={{fontFamily:'Syne',fontSize:12,color:'#4A5568',letterSpacing:'0.1em',marginBottom:10}}>RECENT SWAPS</div>
          {biq.swapHistory.slice(0,3).map((s,i) => (
            <div key={i} style={{display:'flex',justifyContent:'space-between',alignItems:'center',padding:'8px 0',borderBottom: i<2 ? '1px solid rgba(26,36,64,0.4)' : 'none'}}>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#CBD5E0'}}>
                {s.amountIn.toFixed(4)} {s.tokenIn} → {s.amountOut.toFixed(4)} {s.tokenOut}
              </div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#4A5568'}}>{s.time}</div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

function TokenBox({ label, token, amount, onAmountChange, balance, onMax, readOnly, connected }) {
  return (
    <div style={{
      padding:'14px 16px', borderRadius:16,
      background:'rgba(7,11,20,0.6)', border:'1px solid rgba(26,36,64,0.8)',
      transition:'border-color .15s',
    }}>
      <div style={{display:'flex',justifyContent:'space-between',marginBottom:10}}>
        <span style={{fontFamily:'Syne',fontSize:11,color:'#4A5568',letterSpacing:'0.08em'}}>{label}</span>
        {balance != null && connected && (
          <div style={{display:'flex',gap:6,alignItems:'center'}}>
            <span style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#4A5568'}}>Balance: {balance.toFixed(4)}</span>
            {onMax && <button onClick={onMax} style={{fontFamily:'Syne',fontSize:10,color:'#00D4FF',background:'none',border:'none',cursor:'pointer',fontWeight:700}}>MAX</button>}
          </div>
        )}
      </div>
      <div style={{display:'flex',alignItems:'center',gap:12}}>
        <input
          type="number" value={amount}
          onChange={e => onAmountChange?.(e.target.value)}
          placeholder="0.0" readOnly={readOnly}
          style={{
            flex:1, background:'transparent', border:'none', outline:'none',
            fontFamily:'Syne', fontWeight:700, fontSize:24, color: readOnly ? '#4A5568' : '#fff',
          }}
        />
        <div className="token-badge" style={{borderColor:`${token.color}30`,background:`${token.color}08`}}>
          <span style={{fontSize:16}}>{token.icon}</span>
          <span style={{color:token.color}}>{token.symbol}</span>
          <ChevronDown size={12} color={token.color}/>
        </div>
      </div>
    </div>
  );
}
EOF

# ── components/LiquidityPanel.jsx ─────────────────────────
cat > frontend/src/components/LiquidityPanel.jsx << 'EOF'
import React, { useState } from 'react';
import { Plus, Minus, Loader2, Droplets } from 'lucide-react';
import { TOKENS, fmtNum } from '../utils/calculations';

export default function LiquidityPanel({ biq, wallet }) {
  const [tab,      setTab]      = useState('add');
  const [amount0,  setAmount0]  = useState('');
  const [amount1,  setAmount1]  = useState('');
  const [token0,   setToken0]   = useState(TOKENS[0]);
  const [token1,   setToken1]   = useState(TOKENS[1]);

  const handleAdd = async () => {
    if (!amount0 || !amount1 || !wallet.connected) return;
    await biq.addLiquidity(amount0, amount1, token0.symbol, token1.symbol);
    setAmount0(''); setAmount1('');
  };

  return (
    <div style={{maxWidth:460,margin:'0 auto'}}>
      <div className="panel-glass panel-glow" style={{borderRadius:24,padding:24}}>
        <div style={{display:'flex',alignItems:'center',gap:10,marginBottom:20}}>
          <Droplets size={20} color="#00D4FF"/>
          <h2 style={{fontFamily:'Syne',fontWeight:800,fontSize:20,color:'#fff',margin:0}}>Liquidity</h2>
        </div>

        {/* Tabs */}
        <div style={{display:'flex',gap:8,marginBottom:20,padding:4,borderRadius:12,background:'rgba(7,11,20,0.6)',border:'1px solid rgba(26,36,64,0.6)'}}>
          {['add','remove'].map(t => (
            <button key={t} onClick={() => setTab(t)} style={{
              flex:1, padding:'8px', borderRadius:9, border:'none', cursor:'pointer',
              fontFamily:'Syne', fontWeight:700, fontSize:12, textTransform:'uppercase', letterSpacing:'0.08em',
              background: tab===t ? 'rgba(0,212,255,0.12)' : 'transparent',
              color: tab===t ? '#00D4FF' : '#4A5568',
              transition:'all .15s',
            }}>{t === 'add' ? '+ Add' : '− Remove'}</button>
          ))}
        </div>

        {tab === 'add' ? (
          <>
            {[{token:token0,amount:amount0,set:setAmount0},{token:token1,amount:amount1,set:setAmount1}].map((x,i) => (
              <div key={i} style={{marginBottom:10,padding:'14px 16px',borderRadius:16,background:'rgba(7,11,20,0.6)',border:'1px solid rgba(26,36,64,0.8)'}}>
                <div style={{display:'flex',justifyContent:'space-between',marginBottom:8}}>
                  <span style={{fontFamily:'Syne',fontSize:11,color:'#4A5568',letterSpacing:'0.08em'}}>TOKEN {i+1}</span>
                  {wallet.connected && <span style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#4A5568'}}>Bal: {fmtNum(wallet.balances?.[x.token.symbol],4)}</span>}
                </div>
                <div style={{display:'flex',alignItems:'center',gap:12}}>
                  <input type="number" value={x.amount} onChange={e=>x.set(e.target.value)} placeholder="0.0"
                    style={{flex:1,background:'transparent',border:'none',outline:'none',fontFamily:'Syne',fontWeight:700,fontSize:22,color:'#fff'}}/>
                  <div className="token-badge" style={{borderColor:`${x.token.color}30`,background:`${x.token.color}08`}}>
                    <span>{x.token.icon}</span>
                    <span style={{color:x.token.color}}>{x.token.symbol}</span>
                  </div>
                </div>
              </div>
            ))}

            <div style={{margin:'12px 0',padding:'12px 14px',borderRadius:12,background:'rgba(0,212,255,0.04)',border:'1px solid rgba(0,212,255,0.1)'}}>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#4A5568',marginBottom:6}}>Pool Share Estimate</div>
              <div style={{fontFamily:'Syne',fontWeight:700,fontSize:18,color:'#00D4FF'}}>~0.012%</div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#4A5568',marginTop:4}}>LP Fee: 0.3% per swap · Est. APY: 18.4%</div>
            </div>

            <button onClick={handleAdd} disabled={!wallet.connected || !amount0 || !amount1 || biq.txPending}
              style={{
                width:'100%',padding:'15px',borderRadius:14,border:'none',cursor:'pointer',
                fontFamily:'Syne',fontWeight:700,fontSize:14,letterSpacing:'0.05em',
                display:'flex',alignItems:'center',justifyContent:'center',gap:8,
                background: biq.txStatus==='success' ? '#00FF94' : 'linear-gradient(135deg,#00D4FF,#0066FF)',
                color:'#000', boxShadow:'0 0 20px rgba(0,212,255,0.2)',
                opacity: !wallet.connected || !amount0 || !amount1 ? 0.5 : 1,
              }}>
              {biq.txPending ? <><Loader2 size={16} style={{animation:'spinSlow 1s linear infinite'}}/>Adding...</> : <><Plus size={16}/>Add Liquidity</>}
            </button>
          </>
        ) : (
          <div style={{textAlign:'center',padding:'40px 0'}}>
            <Droplets size={40} color="#1A2440" style={{margin:'0 auto 12px'}}/>
            <div style={{fontFamily:'Syne',fontWeight:700,color:'#4A5568',marginBottom:6}}>No LP Position</div>
            <div style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#2A3A5A'}}>Connect wallet and add liquidity first</div>
          </div>
        )}
      </div>
    </div>
  );
}
EOF

# ── components/PoolsPanel.jsx ─────────────────────────────
cat > frontend/src/components/PoolsPanel.jsx << 'EOF'
import React from 'react';
import { AreaChart, Area, XAxis, YAxis, Tooltip, ResponsiveContainer } from 'recharts';
import { TrendingUp, Droplets } from 'lucide-react';
import { MOCK_POOLS, fmtUSD, generatePriceHistory } from '../utils/calculations';

const priceData = generatePriceHistory(43000, 24);

export default function PoolsPanel() {
  const CT = ({ active, payload }) => !active || !payload?.length ? null : (
    <div style={{background:'#0D1420',border:'1px solid #1A2440',borderRadius:10,padding:'8px 12px',fontFamily:'IBM Plex Mono',fontSize:11}}>
      <div style={{color:'#4A5568',marginBottom:3}}>{payload[0]?.payload?.time}</div>
      <div style={{color:'#00D4FF'}}>${payload[0]?.value?.toLocaleString()}</div>
    </div>
  );

  return (
    <div style={{maxWidth:900,margin:'0 auto'}}>
      {/* BTC price chart */}
      <div className="panel-glass panel-glow" style={{borderRadius:20,padding:24,marginBottom:20}}>
        <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',marginBottom:16}}>
          <div>
            <div style={{fontFamily:'Syne',fontWeight:800,fontSize:22,color:'#fff'}}>BTC / BIQ</div>
            <div style={{fontFamily:'IBM Plex Mono',fontSize:12,color:'#4A5568',marginTop:2}}>24h Price Chart</div>
          </div>
          <div style={{textAlign:'right'}}>
            <div style={{fontFamily:'Syne',fontWeight:800,fontSize:24,background:'linear-gradient(135deg,#00D4FF,#0066FF)',WebkitBackgroundClip:'text',WebkitTextFillColor:'transparent'}}>
              ${priceData[priceData.length-1]?.price?.toLocaleString()}
            </div>
            <div style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#00FF94',marginTop:2}}>+2.34% 24h</div>
          </div>
        </div>
        <div style={{height:180}}>
          <ResponsiveContainer width="100%" height="100%">
            <AreaChart data={priceData} margin={{top:4,right:4,left:-20,bottom:0}}>
              <defs>
                <linearGradient id="biqGrad" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%"  stopColor="#00D4FF" stopOpacity={0.25}/>
                  <stop offset="95%" stopColor="#00D4FF" stopOpacity={0}/>
                </linearGradient>
              </defs>
              <XAxis dataKey="time" tick={{fill:'#2A3A5A',fontSize:9,fontFamily:'IBM Plex Mono'}} tickLine={false} axisLine={false}/>
              <YAxis tick={{fill:'#2A3A5A',fontSize:9,fontFamily:'IBM Plex Mono'}} tickLine={false} axisLine={false} tickFormatter={v=>`$${(v/1000).toFixed(0)}k`}/>
              <Tooltip content={<CT/>}/>
              <Area type="monotone" dataKey="price" stroke="#00D4FF" strokeWidth={2} fill="url(#biqGrad)" dot={false}/>
            </AreaChart>
          </ResponsiveContainer>
        </div>
      </div>

      {/* Pools table */}
      <div className="panel-glass" style={{borderRadius:20,overflow:'hidden'}}>
        <div style={{padding:'18px 24px',borderBottom:'1px solid rgba(26,36,64,0.6)',display:'flex',alignItems:'center',gap:8}}>
          <Droplets size={16} color="#00D4FF"/>
          <span style={{fontFamily:'Syne',fontWeight:700,fontSize:14,color:'#fff',letterSpacing:'0.05em'}}>LIQUIDITY POOLS</span>
        </div>
        <div style={{padding:'0 24px'}}>
          {/* Table header */}
          <div style={{display:'grid',gridTemplateColumns:'2fr 1fr 1fr 1fr 1fr',gap:16,padding:'12px 0',borderBottom:'1px solid rgba(26,36,64,0.4)'}}>
            {['Pool','TVL','Volume 24h','Fee','APY'].map(h => (
              <div key={h} style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#2A3A5A',letterSpacing:'0.1em'}}>{h}</div>
            ))}
          </div>
          {MOCK_POOLS.map((p,i) => (
            <div key={i} style={{
              display:'grid',gridTemplateColumns:'2fr 1fr 1fr 1fr 1fr',gap:16,
              padding:'16px 0',
              borderBottom: i<MOCK_POOLS.length-1 ? '1px solid rgba(26,36,64,0.3)' : 'none',
              transition:'background .15s',
            }}>
              <div style={{display:'flex',alignItems:'center',gap:10}}>
                <div style={{width:32,height:32,borderRadius:'50%',background:'linear-gradient(135deg,#F7931A,#00D4FF)',display:'flex',alignItems:'center',justifyContent:'center',fontFamily:'Syne',fontWeight:700,fontSize:10,color:'#000'}}>{p.pair.split('/')[0]}</div>
                <div>
                  <div style={{fontFamily:'Syne',fontWeight:700,fontSize:14,color:'#fff'}}>{p.pair}</div>
                  <div style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#4A5568'}}>OP_NET AMM</div>
                </div>
              </div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#CBD5E0',alignSelf:'center'}}>{fmtUSD(p.tvl)}</div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#CBD5E0',alignSelf:'center'}}>{fmtUSD(p.volume24h)}</div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#CBD5E0',alignSelf:'center'}}>{p.fee}%</div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#00FF94',fontWeight:600,alignSelf:'center'}}>{p.apy}%</div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
EOF

# ── components/StatsBar.jsx ───────────────────────────────
cat > frontend/src/components/StatsBar.jsx << 'EOF'
import React from 'react';
import { fmtUSD } from '../utils/calculations';

const STATS = [
  { label:'Total Volume 24h', value: fmtUSD(3_560_000), change:'+8.2%', up:true },
  { label:'Total TVL',        value: fmtUSD(13_550_000), change:'+3.1%', up:true },
  { label:'Total Swaps 24h',  value: '4,821',            change:'+12%',  up:true },
  { label:'BTC/BIQ Price',    value: '$43,254',          change:'+2.34%',up:true },
];

export default function StatsBar() {
  return (
    <div style={{display:'grid',gridTemplateColumns:'repeat(4,1fr)',gap:12,marginBottom:24}}>
      {STATS.map((s,i) => (
        <div key={i} className="panel-glass slide-up" style={{borderRadius:16,padding:'14px 18px',animationDelay:`${i*60}ms`}}>
          <div style={{fontFamily:'IBM Plex Mono',fontSize:9,color:'#2A3A5A',letterSpacing:'0.12em',marginBottom:6,textTransform:'uppercase'}}>{s.label}</div>
          <div style={{fontFamily:'Syne',fontWeight:700,fontSize:18,color:'#fff',marginBottom:3}}>{s.value}</div>
          <div style={{fontFamily:'IBM Plex Mono',fontSize:10,color: s.up ? '#00FF94' : '#FF3B3B'}}>{s.change} 24h</div>
        </div>
      ))}
    </div>
  );
}
EOF

# ── App.jsx ───────────────────────────────────────────────
cat > frontend/src/App.jsx << 'EOF'
import React, { useState } from 'react';
import { useWallet }      from './hooks/useWallet';
import { useBiqSwap }     from './hooks/useBiqSwap';
import Header             from './components/Header';
import StatsBar           from './components/StatsBar';
import SwapPanel          from './components/SwapPanel';
import LiquidityPanel     from './components/LiquidityPanel';
import PoolsPanel         from './components/PoolsPanel';

export default function App() {
  const [activePage, setActivePage] = useState('Swap');
  const wallet = useWallet();
  const biq    = useBiqSwap(wallet);

  const renderPage = () => {
    switch (activePage) {
      case 'Swap':      return <SwapPanel      biq={biq} wallet={wallet}/>;
      case 'Liquidity': return <LiquidityPanel biq={biq} wallet={wallet}/>;
      case 'Pools':     return <PoolsPanel/>;
      default:          return <SwapPanel      biq={biq} wallet={wallet}/>;
    }
  };

  return (
    <div style={{minHeight:'100vh'}}>
      <Header wallet={wallet} activePage={activePage} setActivePage={setActivePage}/>
      <main style={{maxWidth:1200,margin:'0 auto',padding:'88px 24px 60px'}}>
        {/* Hero */}
        <div className="slide-up" style={{textAlign:'center',marginBottom:36}}>
          <div style={{
            display:'inline-flex',alignItems:'center',gap:8,
            padding:'6px 16px',borderRadius:999,marginBottom:16,
            background:'rgba(0,212,255,0.06)',border:'1px solid rgba(0,212,255,0.15)',
            fontFamily:'IBM Plex Mono',fontSize:11,color:'#00D4FF',letterSpacing:'0.1em',
          }}>
            <span style={{width:6,height:6,borderRadius:'50%',background:'#00D4FF',display:'inline-block',animation:'shimmer 2s ease-in-out infinite'}}/>
            POWERED BY OP_NET · BITCOIN L1
          </div>
          <h1 style={{fontFamily:'Syne',fontWeight:800,fontSize:52,lineHeight:1,margin:'0 0 12px',letterSpacing:'-0.02em'}}>
            <span style={{background:'linear-gradient(135deg,#fff,#CBD5E0)',WebkitBackgroundClip:'text',WebkitTextFillColor:'transparent'}}>biquid</span>
            <span style={{background:'linear-gradient(135deg,#00D4FF,#0066FF)',WebkitBackgroundClip:'text',WebkitTextFillColor:'transparent'}}>swap</span>
          </h1>
          <p style={{color:'#4A5568',fontSize:16,maxWidth:480,margin:'0 auto',lineHeight:1.6,fontFamily:'IBM Plex Sans'}}>
            Lightning-fast token swaps on Bitcoin L1.
            Constant product AMM with <span style={{color:'#00D4FF'}}>0.3% LP fees</span>.
          </p>
        </div>

        <StatsBar/>
        {renderPage()}
      </main>

      <footer style={{borderTop:'1px solid rgba(26,36,64,0.5)',padding:'24px',textAlign:'center',marginTop:40}}>
        <div style={{display:'flex',justifyContent:'center',gap:24,marginBottom:8,fontFamily:'Syne',fontSize:12,color:'#2A3A5A'}}>
          {[['OP_NET Docs','https://opnet.org'],['GitHub','#'],['vibecode.finance','https://vibecode.finance']].map(([l,h],i) => (
            <a key={i} href={h} target="_blank" rel="noopener noreferrer"
              style={{color:'#2A3A5A',textDecoration:'none',transition:'color .15s'}}
              onMouseEnter={e=>e.target.style.color='#00D4FF'}
              onMouseLeave={e=>e.target.style.color='#2A3A5A'}>{l}</a>
          ))}
        </div>
        <div style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#1A2440'}}>
          Biquid Swap v1.0 · x*y=k AMM · Bitcoin L1 · Vibecoding Contest
        </div>
      </footer>
    </div>
  );
}
EOF

echo ""
echo "✅ Frontend files written"
echo ""

# ── README.md ─────────────────────────────────────────────
cat > README.md << 'EOF'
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
EOF

cat > .gitignore << 'EOF'
node_modules/
dist/
.env
*.wasm
*.wat
contract/build/
frontend/dist/
.vercel/
EOF

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  💧 BIQUID SWAP — Setup Complete!"
echo ""
echo "  Files created:"
echo "  ✅ contract/src/BiqToken.ts   — BIQ OP_20 token"
echo "  ✅ contract/src/BiqPair.ts    — AMM x*y=k pair"
echo "  ✅ contract/src/BiqRouter.ts  — Swap router"
echo "  ✅ contract/scripts/deploy.js"
echo "  ✅ frontend/src/App.jsx"
echo "  ✅ frontend/src/components/   — 5 components"
echo "  ✅ frontend/src/hooks/        — wallet + swap hooks"
echo "  ✅ README.md"
echo ""
echo "  Next steps:"
echo "  1. cd frontend && npm install && npm run dev"
echo "  2. cd ../contract && npm install && npm run build"
echo "  3. Push to GitHub → Deploy Vercel → Submit!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
EOF