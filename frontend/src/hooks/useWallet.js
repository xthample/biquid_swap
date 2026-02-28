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
