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
