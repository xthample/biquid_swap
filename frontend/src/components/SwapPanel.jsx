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
