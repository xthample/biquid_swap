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
