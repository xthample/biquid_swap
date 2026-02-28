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
