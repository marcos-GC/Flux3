const fs=require('fs'),path=require('path');
const svgpath=require('svgpath');
const here=__dirname;
const dir=path.join(here,'node_modules/lucide-static/icons/');
const map=JSON.parse(fs.readFileSync(path.join(here,'map.json')));
const extra=['compass','image-plus','library','wand-sparkles','sparkles','search','command','user-round','chevrons-up-down','arrow-up-right','images','gem','clock','ratio','square-play','image-up','settings','history','sun','moon'];
const names=[...new Set([...Object.values(map).map(v=>v.split(':')[0]),...extra])].sort();
const attr=(s,a)=>{const m=s.match(new RegExp('\\s'+a+'="([^"]*)"'));return m?parseFloat(m[1]):0};
const fmt=n=>{let s=(+n.toFixed(3)).toString();return s};
function elemToD(tag,s){
  if(tag==='path') return s.match(/\sd="([^"]*)"/)[1];
  if(tag==='circle'){const cx=attr(s,'cx'),cy=attr(s,'cy'),r=attr(s,'r');return `M${cx-r} ${cy}a${r} ${r} 0 1 0 ${2*r} 0a${r} ${r} 0 1 0 ${-2*r} 0z`;}
  if(tag==='ellipse'){const cx=attr(s,'cx'),cy=attr(s,'cy'),rx=attr(s,'rx'),ry=attr(s,'ry');return `M${cx-rx} ${cy}a${rx} ${ry} 0 1 0 ${2*rx} 0a${rx} ${ry} 0 1 0 ${-2*rx} 0z`;}
  if(tag==='line') return `M${attr(s,'x1')} ${attr(s,'y1')}L${attr(s,'x2')} ${attr(s,'y2')}`;
  if(tag==='polyline'||tag==='polygon'){const p=s.match(/points="([^"]*)"/)[1].trim().split(/[\s,]+/);let d='M'+p[0]+' '+p[1];for(let i=2;i<p.length;i+=2)d+='L'+p[i]+' '+p[i+1];return d+(tag==='polygon'?'z':'');}
  if(tag==='rect'){const x=attr(s,'x'),y=attr(s,'y'),w=attr(s,'width'),h=attr(s,'height');let rx=attr(s,'rx')||attr(s,'ry');let ry=attr(s,'ry')||rx;rx=Math.min(rx,w/2);ry=Math.min(ry,h/2);
    if(!rx) return `M${x} ${y}h${w}v${h}h${-w}z`;
    return `M${x+rx} ${y}h${w-2*rx}a${rx} ${ry} 0 0 1 ${rx} ${ry}v${h-2*ry}a${rx} ${ry} 0 0 1 ${-rx} ${ry}h${-(w-2*rx)}a${rx} ${ry} 0 0 1 ${-rx} ${-ry}v${-(h-2*ry)}a${rx} ${ry} 0 0 1 ${rx} ${-ry}z`;}
  throw new Error('tag '+tag);
}
let out=[];
for(const n of names){
  const svg=fs.readFileSync(dir+n+'.svg','utf8');
  const ds=[];
  for(const m of svg.matchAll(/<(path|circle|ellipse|line|polyline|polygon|rect)\b([^>]*)\/?>/g)){
    let d=svgpath(elemToD(m[1],m[2])).abs().unarc().unshort();
    // emit compact: commands M L C Q Z only
    let s='';
    d.iterate((seg,i,x,y)=>{});
    d=d.toString();
    // normalize H/V to L
    const p=svgpath(d).abs();
    let parts=[];let cx=0,cy=0,sx=0,sy=0;
    p.segments.forEach(seg=>{const c=seg[0];
      if(c==='M'){cx=seg[1];cy=seg[2];sx=cx;sy=cy;parts.push('M'+fmt(cx)+' '+fmt(cy));}
      else if(c==='L'){cx=seg[1];cy=seg[2];parts.push('L'+fmt(cx)+' '+fmt(cy));}
      else if(c==='H'){cx=seg[1];parts.push('L'+fmt(cx)+' '+fmt(cy));}
      else if(c==='V'){cy=seg[1];parts.push('L'+fmt(cx)+' '+fmt(cy));}
      else if(c==='C'){parts.push('C'+seg.slice(1).map(fmt).join(' '));cx=seg[5];cy=seg[6];}
      else if(c==='Q'){parts.push('Q'+seg.slice(1).map(fmt).join(' '));cx=seg[3];cy=seg[4];}
      else if(c==='Z'||c==='z'){parts.push('Z');cx=sx;cy=sy;}
      else throw new Error('cmd '+c+' in '+n);
    });
    ds.push(parts.join(''));
  }
  out.push(`        "${n}": [\n${ds.map(d=>`            "${d}",`).join('\n')}\n        ],`);
}
const mapLines=Object.entries(map).sort().map(([k,v])=>{const [n,f]=v.split(':');return `        "${k}": LucideSymbol(name: "${n}", filled: ${f==='fill'}),`});
const swift=`// Generado a partir de lucide-static (ISC, https://lucide.dev): no editar a mano.
// Para añadir un icono: scripts/lucide/gen.js, que vuelve a crear este archivo.

/// Un icono de Lucide equivalente a un SF Symbol de los que usa la app.
public struct LucideSymbol: Equatable, Sendable {
    public let name: String
    /// Se rellena además de trazarse (las variantes «.fill» de SF Symbols).
    public let filled: Bool
}

public enum LucideData {
    /// SF Symbol → icono de Lucide.
    public static let symbols: [String: LucideSymbol] = [
${mapLines.join('\n')}
    ]

    /// Trazados de cada icono en una rejilla de 24 × 24 (solo M, L, C, Q y Z, en absoluto).
    public static let paths: [String: [String]] = [
${out.join('\n')}
    ]
}
`;
fs.writeFileSync(process.argv[2]||path.join(here,'../../Sources/FluxCore/LucideData.swift'),swift);
console.log(names.length,'icons',swift.length,'bytes');
