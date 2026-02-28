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
