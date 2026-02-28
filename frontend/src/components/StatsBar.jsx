import React from 'react';
import { fmtUSD } from '../utils/calculations';

const STATS = [
  { label:'Total Volume 24h', value: fmtUSD(3_560_000), change:'+8.2%', up:true },
  { label:'Total TVL',        value: fmtUSD(13_550_000), change:'+3.1%', up:true },
  { label:'Total Swaps 24h',  value: '4,821',            change:'+12%',  up:true },
  { label:'BTC/BIQ Price',    value: '$43,254',          change:'+2.34%',up:true },
];

export default function StatsBar() {
  return (
    <div style={{display:'grid',gridTemplateColumns:'repeat(4,1fr)',gap:12,marginBottom:24}}>
      {STATS.map((s,i) => (
        <div key={i} className="panel-glass slide-up" style={{borderRadius:16,padding:'14px 18px',animationDelay:`${i*60}ms`}}>
          <div style={{fontFamily:'IBM Plex Mono',fontSize:9,color:'#2A3A5A',letterSpacing:'0.12em',marginBottom:6,textTransform:'uppercase'}}>{s.label}</div>
          <div style={{fontFamily:'Syne',fontWeight:700,fontSize:18,color:'#fff',marginBottom:3}}>{s.value}</div>
          <div style={{fontFamily:'IBM Plex Mono',fontSize:10,color: s.up ? '#00FF94' : '#FF3B3B'}}>{s.change} 24h</div>
        </div>
      ))}
    </div>
  );
}
