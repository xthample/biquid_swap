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
