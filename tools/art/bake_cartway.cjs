// 6.4 米见方的无缝路面，160 像素/米。RG 为斜率，B 为明度，A 分出枯秆与石子。
// 从仓库根目录运行 node tools/art/bake_cartway.cjs。所有轮廓和高差使用米制。
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const png = require('./atlas_png.cjs');
const N = 1024, pitch = 160, size = N/pitch;
const height = new Float32Array(N*N);
const tone = new Float32Array(N*N);
const kind = new Float32Array(N*N);
let seed = 132728;
function random(lo=0,hi=1) {
    seed = (Math.imul(seed,1664525)+1013904223)>>>0;
    return lo+(hi-lo)*seed/4294967296;
}
function sat(x) { return Math.min(1,Math.max(0,x)); }
function at(x,y) { return (x & (N-1)) + N*(y & (N-1)); }
function draw(cx,cy,theta,rx,ry,paint) {
    const c=Math.cos(theta), s=Math.sin(theta);
    const w=pitch*1.4*(rx*Math.abs(c)+ry*Math.abs(s));
    const h=pitch*1.4*(ry*Math.abs(c)+rx*Math.abs(s));
    const ox=cx*pitch, oy=cy*pitch;
    for (let y=Math.floor(oy-h); y<=oy+h; ++y) {
        for (let x=Math.floor(ox-w); x<=ox+w; ++x) {
            const dx=x+.5-ox,dy=y+.5-oy;
            paint(at(x,y),(dx*c+dy*s)/(pitch*rx),(dy*c-dx*s)/(pitch*ry));
        }
    }
}
// 松土上的旧蹄痕，前沿入土较深，后掌破碎。位置成对，方向和步幅有少量变化。
for (let k=0;k<6;++k) {
    let cx=random(0,size),cy=random(0,size);
    const a=random(-.42,.42)+Math.PI/2*(k%4),stride=random(.60,.87);
    for (let j=0;j<8;++j) {
        const w=(j%2 ? 1:-1)*random(.085,.14);
        const dx=cx+Math.cos(a)*w,dy=cy+Math.sin(a)*w;
        const depth=random(.003,.011), phase=random(-3,3);
        draw(dx,dy,a+random(-.24,.24),.065,.077,(i,x,y)=>{
            const r=Math.hypot(x*(1.-.13*y),y)+.047*Math.sin(6*x+phase);
            const wall=sat(1.-Math.abs(r-.81)/.30)*sat((.78-y)*4);
            const sink=sat((1.-r)*2.3)*sat((.65-y)*1.9);
            const rim=sat(1.-Math.abs(r-1.04)/.17);
            const pressure=(.41*sink+.74*wall-.27*rim)*random(.71,1.);
            height[i]-=depth*pressure;
            tone[i]-=41*depth*pressure;
        });
        cx-=Math.sin(a)*stride+random(-.08,.08);
        cy+=Math.cos(a)*stride+random(-.08,.08);
    }
}
// 碎砾沉在泥里，露出干燥的顶面，接地有暗边。
for (let group=0;group<235;++group) {
    const cx=random(0,size),cy=random(0,size),span=random(.035,.41);
    const count=Math.floor(random(6,45));
    for(let j=0;j<count;++j) {
        const x=cx+random(-span,span),y=cy+random(-span,span);
        const r=.0055+.029*random()**4, rise=random(.11,.54)*r;
        const phase=random(0,6.28), light=random(-.34,.52);
        draw(x,y,random(0,6.28),r,r*random(.52,.96),(i,u,v)=>{
            const d=Math.hypot(u,v)+.12*Math.sin(u*4+v+phase)*Math.cos(5*v);
            if(d>1.24)return;
            const dome=sat((1.-d)*1.64);
            const rim=sat(1.-Math.abs(d-1.)/.28);
            const z=rise*(dome*(.89+.14*u-.18*v)-.16*rim);
            if(z>height[i] || !kind[i]){
                kind[i]=-.86*sat(1.-Math.max(0,d-.73)*3.24);
                height[i]=z;
                tone[i]=light*dome-.34*rim;
            }
        });
    }
}
// 断草秆随风成束靠在路沿。弯曲的截面同时产生背光边和亮边。
for(let k=0;k<93;++k) {
    const x=random(0,size),y=random(0,size),dir=random(0,Math.PI);
    const count=Math.ceil(random(2,16));
    for(let j=0;j<count;++j) {
        const curl=random(-.36,.36),gold=random(.39,.92);
        draw(x+random(-.23,.23),y+random(-.23,.23),dir+random(-.79,.79),
             random(.021,.103),random(.0039,.0094),(i,u,v)=>{
            const d=Math.abs(v+curl*(1.-u*u));
            const t=sat((1.-u*u)*6.)*sat((1.18-d)*1.23);
            if(t<=0)return;
            height[i]+=t*.0039;
            tone[i]+=t*(gold*.5-tone[i]);
            kind[i]+=t*(gold-kind[i]);
        });
    }
}
const output=Buffer.alloc(4*N*N);
for(let y=0;y<N;++y)for(let x=0;x<N;++x){
    const i=at(x,y),j=i*4;
    output[j]=Math.round(128+127*(2*sat(.5+.25*pitch*(height[at(x-1,y)]-height[at(x+1,y)]))-1));
    output[j+1]=Math.round(128+127*(2*sat(.5+.25*pitch*(height[at(x,y-1)]-height[at(x,y+1)]))-1));
    output[j+2]=Math.round(128+126*Math.max(-1,Math.min(1,tone[i])));
    output[j+3]=Math.round(128+126*kind[i]);
}
const dst=path.resolve(__dirname,'../../game/assets/city/cartway.png');
fs.writeFileSync(dst,png(N,output));
console.log('cartway',N,fs.statSync(dst).size);
