import React from 'react';
import { AreaChart, Area, XAxis, YAxis, Tooltip, ResponsiveContainer } from 'recharts';
import { TrendingUp, Droplets } from 'lucide-react';
import { MOCK_POOLS, fmtUSD, generatePriceHistory } from '../utils/calculations';

const priceData = generatePriceHistory(43000, 24);

export default function PoolsPanel() {
  const CT = ({ active, payload }) => !active || !payload?.length ? null : (
    <div style={{background:'#0D1420',border:'1px solid #1A2440',borderRadius:10,padding:'8px 12px',fontFamily:'IBM Plex Mono',fontSize:11}}>
      <div style={{color:'#4A5568',marginBottom:3}}>{payload[0]?.payload?.time}</div>
      <div style={{color:'#00D4FF'}}>${payload[0]?.value?.toLocaleString()}</div>
    </div>
  );

  return (
    <div style={{maxWidth:900,margin:'0 auto'}}>
      {/* BTC price chart */}
      <div className="panel-glass panel-glow" style={{borderRadius:20,padding:24,marginBottom:20}}>
        <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',marginBottom:16}}>
          <div>
            <div style={{fontFamily:'Syne',fontWeight:800,fontSize:22,color:'#fff'}}>BTC / BIQ</div>
            <div style={{fontFamily:'IBM Plex Mono',fontSize:12,color:'#4A5568',marginTop:2}}>24h Price Chart</div>
          </div>
          <div style={{textAlign:'right'}}>
            <div style={{fontFamily:'Syne',fontWeight:800,fontSize:24,background:'linear-gradient(135deg,#00D4FF,#0066FF)',WebkitBackgroundClip:'text',WebkitTextFillColor:'transparent'}}>
              ${priceData[priceData.length-1]?.price?.toLocaleString()}
            </div>
            <div style={{fontFamily:'IBM Plex Mono',fontSize:11,color:'#00FF94',marginTop:2}}>+2.34% 24h</div>
          </div>
        </div>
        <div style={{height:180}}>
          <ResponsiveContainer width="100%" height="100%">
            <AreaChart data={priceData} margin={{top:4,right:4,left:-20,bottom:0}}>
              <defs>
                <linearGradient id="biqGrad" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%"  stopColor="#00D4FF" stopOpacity={0.25}/>
                  <stop offset="95%" stopColor="#00D4FF" stopOpacity={0}/>
                </linearGradient>
              </defs>
              <XAxis dataKey="time" tick={{fill:'#2A3A5A',fontSize:9,fontFamily:'IBM Plex Mono'}} tickLine={false} axisLine={false}/>
              <YAxis tick={{fill:'#2A3A5A',fontSize:9,fontFamily:'IBM Plex Mono'}} tickLine={false} axisLine={false} tickFormatter={v=>`$${(v/1000).toFixed(0)}k`}/>
              <Tooltip content={<CT/>}/>
              <Area type="monotone" dataKey="price" stroke="#00D4FF" strokeWidth={2} fill="url(#biqGrad)" dot={false}/>
            </AreaChart>
          </ResponsiveContainer>
        </div>
      </div>

      {/* Pools table */}
      <div className="panel-glass" style={{borderRadius:20,overflow:'hidden'}}>
        <div style={{padding:'18px 24px',borderBottom:'1px solid rgba(26,36,64,0.6)',display:'flex',alignItems:'center',gap:8}}>
          <Droplets size={16} color="#00D4FF"/>
          <span style={{fontFamily:'Syne',fontWeight:700,fontSize:14,color:'#fff',letterSpacing:'0.05em'}}>LIQUIDITY POOLS</span>
        </div>
        <div style={{padding:'0 24px'}}>
          {/* Table header */}
          <div style={{display:'grid',gridTemplateColumns:'2fr 1fr 1fr 1fr 1fr',gap:16,padding:'12px 0',borderBottom:'1px solid rgba(26,36,64,0.4)'}}>
            {['Pool','TVL','Volume 24h','Fee','APY'].map(h => (
              <div key={h} style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#2A3A5A',letterSpacing:'0.1em'}}>{h}</div>
            ))}
          </div>
          {MOCK_POOLS.map((p,i) => (
            <div key={i} style={{
              display:'grid',gridTemplateColumns:'2fr 1fr 1fr 1fr 1fr',gap:16,
              padding:'16px 0',
              borderBottom: i<MOCK_POOLS.length-1 ? '1px solid rgba(26,36,64,0.3)' : 'none',
              transition:'background .15s',
            }}>
              <div style={{display:'flex',alignItems:'center',gap:10}}>
                <div style={{width:32,height:32,borderRadius:'50%',background:'linear-gradient(135deg,#F7931A,#00D4FF)',display:'flex',alignItems:'center',justifyContent:'center',fontFamily:'Syne',fontWeight:700,fontSize:10,color:'#000'}}>{p.pair.split('/')[0]}</div>
                <div>
                  <div style={{fontFamily:'Syne',fontWeight:700,fontSize:14,color:'#fff'}}>{p.pair}</div>
                  <div style={{fontFamily:'IBM Plex Mono',fontSize:10,color:'#4A5568'}}>OP_NET AMM</div>
                </div>
              </div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#CBD5E0',alignSelf:'center'}}>{fmtUSD(p.tvl)}</div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#CBD5E0',alignSelf:'center'}}>{fmtUSD(p.volume24h)}</div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#CBD5E0',alignSelf:'center'}}>{p.fee}%</div>
              <div style={{fontFamily:'IBM Plex Mono',fontSize:13,color:'#00FF94',fontWeight:600,alignSelf:'center'}}>{p.apy}%</div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
