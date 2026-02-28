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
