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
