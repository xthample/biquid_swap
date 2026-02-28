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
