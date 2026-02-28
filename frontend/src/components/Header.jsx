import React, { useState } from 'react';
import { Wallet, Droplets, ChevronDown } from 'lucide-react';
import { shortAddr } from '../utils/calculations';

const NAV = ['Swap', 'Liquidity', 'Pools', 'Analytics'];

export default function Header({ wallet, activePage, setActivePage }) {
  return (
    <header style={{
      position:'fixed', top:0, left:0, right:0, zIndex:50,
      background:'rgba(7,11,20,0.85)', backdropFilter:'blur(20px)',
      borderBottom:'1px solid rgba(26,36,64,0.8)',
    }}>
      <div style={{maxWidth:1200,margin:'0 auto',padding:'0 24px',height:64,display:'flex',alignItems:'center',justifyContent:'space-between'}}>
        {/* Logo */}
        <div style={{display:'flex',alignItems:'center',gap:10}}>
          <div style={{
            width:36,height:36,borderRadius:10,
            background:'linear-gradient(135deg,#00D4FF,#0066FF)',
            display:'flex',alignItems:'center',justifyContent:'center',
            boxShadow:'0 0 20px rgba(0,212,255,0.4)',
          }}>
            <Droplets size={18} color="#fff"/>
          </div>
          <div>
            <div style={{fontFamily:'Syne',fontWeight:800,fontSize:18,letterSpacing:'-0.01em',color:'#fff',lineHeight:1}}>
              biquid<span style={{color:'#00D4FF'}}>swap</span>
            </div>
            <div style={{fontFamily:'IBM Plex Mono',fontSize:9,color:'#4A5568',letterSpacing:'0.15em'}}>BITCOIN L1 DEX</div>
          </div>
        </div>

        {/* Nav */}
        <nav style={{display:'flex',gap:4}}>
          {NAV.map(n => (
            <button key={n} onClick={() => setActivePage(n)}
              style={{
                padding:'7px 16px', borderRadius:8, border:'none', cursor:'pointer',
                fontFamily:'Syne', fontWeight:600, fontSize:13,
                background: activePage===n ? 'rgba(0,212,255,0.1)' : 'transparent',
                color: activePage===n ? '#00D4FF' : '#4A5568',
                transition:'all .15s',
              }}
              onMouseEnter={e => { if(activePage!==n) e.target.style.color='#CBD5E0'; }}
              onMouseLeave={e => { if(activePage!==n) e.target.style.color='#4A5568'; }}
            >{n}</button>
          ))}
        </nav>

        {/* Wallet */}
        {wallet.connected ? (
          <div style={{display:'flex',alignItems:'center',gap:10}}>
            <div style={{
              display:'flex',alignItems:'center',gap:8,
              padding:'8px 14px',borderRadius:10,
              background:'rgba(26,36,64,0.8)',border:'1px solid rgba(0,212,255,0.15)',
            }}>
              <span style={{width:7,height:7,borderRadius:'50%',background:'#00FF94',display:'inline-block',animation:'shimmer 2s ease-in-out infinite'}}/>
              <span style={{fontFamily:'IBM Plex Mono',fontSize:12,color:'#CBD5E0'}}>{shortAddr(wallet.address)}</span>
            </div>
            <button onClick={wallet.disconnect} style={{
              padding:'8px 14px',borderRadius:10,border:'1px solid rgba(26,36,64,0.8)',
              background:'transparent',color:'#4A5568',fontFamily:'Syne',fontSize:12,cursor:'pointer',
            }}>Disconnect</button>
          </div>
        ) : (
          <button onClick={wallet.connect} disabled={wallet.loading}
            className="liquid-btn"
            style={{
              padding:'10px 20px',borderRadius:10,border:'none',cursor:'pointer',
              fontFamily:'Syne',fontWeight:700,fontSize:13,color:'#000',
              display:'flex',alignItems:'center',gap:8,
              opacity: wallet.loading ? 0.7 : 1,
            }}>
            {wallet.loading
              ? <><span className="spin-slow" style={{width:14,height:14,borderRadius:'50%',border:'2px solid rgba(0,0,0,0.3)',borderTop:'2px solid #000',display:'inline-block'}}/>Connecting...</>
              : <><Wallet size={14}/>Connect Wallet</>}
          </button>
        )}
      </div>
    </header>
  );
}
