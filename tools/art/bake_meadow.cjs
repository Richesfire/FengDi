// 离线烘焙草本细枝。运行 node tools/art/bake_meadow.cjs 后由 Godot 重新导入。
// 图集四格依次为返青短草、带籽的野禾、枯叶和细长河莎。单位为局部格内像素。
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const png = require('./atlas_png.cjs');
const SIDE = 512, SIZE = SIDE*2;
const pixels = Buffer.alloc(SIZE*SIZE*4);
let seed = 20261226;
function rand(lo=0, hi=1) {
    seed = (Math.imul(seed,1664525) + 1013904223) >>> 0;
    return lo + (hi-lo) * seed / 4294967296;
}
const clamp = a => Math.min(1,Math.max(0,a));

function tuft(tile, bunches, blades, base, height, thickness, bend, plumes) {
    const color = new Uint8ClampedArray(SIDE*SIDE*16);
    // 叶带以曲线弧长近似采样，边缘和叶肋分别受光，根部按前后层次压暗。
    function blade(x0,y0,h,drift,curl,width,luminance,hue,fuzz) {
        const count = Math.ceil(2.8 * (Math.abs(h) + Math.abs(drift)*.35+Math.abs(curl)*.55));
        const face = rand(-.26,.26);
        const tone = rand(.91,1.09);
        for (let i=0;i<=count;i++) {
            const t=i/count;
            const x=x0+drift*t+curl*t*t;
            const y=y0-h*t+Math.abs(curl)*t*t*t*.53;
            const dx=drift+2*curl*t,dy=-h+1.59*Math.abs(curl)*t*t;
            const len=Math.hypot(dx,dy)+.01;
            let half = width*(.80+.36*Math.sin(Math.PI*t))*(1-.92*Math.pow(t,2.2));
            if (fuzz) half *= .25+rand(.1,1.48)*Math.sin(Math.PI*t);
            const cols=Math.ceil(half*2.2);
            for(let j=-cols;j<=cols;j++) {
                const s = j/cols;
                const xx=Math.floor((x+dy*half*s/len)*2);
                const yy=Math.floor((y-dx*half*s/len)*2);
                if(xx<0 || yy<0 || xx>=SIZE || yy>=SIZE) continue;
                let idx = (yy*SIZE+xx)*4;
                const key = luminance*(.66+.39*t+face*s+.065*Math.abs(s)+.11*(j===0))*tone;
                color[idx] = base[0]*key*hue;
                color[idx+1] = base[1]*key;
                color[idx+2] = base[2]*key*(1.9-hue);
                color[idx+3] = 255;
            }
        }
    }
    for(let i=0; i<bunches; i++) {
        const u = (i+rand(.1,.9))/bunches;
        const x = 78+365*u;
        const h = height*rand(.73,1.16)*(1-.28*Math.abs(2*u-1));
        const y = rand(490,509);
        const reach = rand(-24,32);
        const sub = rand(.83,1.16);
        for(let j=0;j<blades;j++) {
            const side = rand(-1,1);
            const w = rand(.56,1.45)*thickness;
            const drift = side*rand(22,94);
            let curl = side*bend*rand(-.43,1.29);
            const target = x+drift+curl;
            if(target<16 || target>490) curl += target<16 ? 22-target : 487-target;
            blade(x+rand(-17,17),y,h*rand(.42,1.03),drift+reach,curl,w,sub*rand(.70,1.22),rand(.89,1.15),false);
        }
        if(rand()<plumes) {
            const stalk = Math.min(412,h*rand(1.06,1.23));
            const carry = rand(-44,66);
            blade(x,y,stalk,carry,.0,1.5,1.12,1.14,false);
            blade(x+carry,y-stalk+3,rand(27,66),carry*.24,rand(-12,16),4.1,1.59,1.19,true);
        }
    }
    let coverage=0;
    for(let y=0;y<SIDE;y++) for(let x=0;x<SIDE;x++) {
        const first = (y*SIZE+x)*8;
        let used=0,r=0,g=0,b=0;
        for(const i of [first,first+4,first+4*SIZE,first+4*SIZE+4]) {
            if(!color[i+3]) continue;
            used++; r+=color[i]; g+=color[i+1]; b+=color[i+2];
        }
        if(!used) continue;
        const edge = clamp((Math.min(x,SIDE-x,y)-5)/20);
        const a = .25*used*edge;
        let idx = ((y+Math.floor(tile/2)*SIDE)*SIZE+x+(tile%2)*SIDE)*4;
        pixels[idx] = r/used;
        pixels[idx+1] = g/used;
        pixels[idx+2] = b/used;
        pixels[idx+3] = Math.round(255*a);
        coverage+=a;
    }
    console.log('tuft',tile,(100*coverage/(SIDE*SIDE)).toFixed(1)+'%');
}
tuft(0,11,16,[108,132,62],398,2.04,86,.19);
tuft(1,11,15,[144,148,78],388,1.82,57,.76);
tuft(2,11,16,[169,143,83],357,1.93,92,.23);
tuft(3,9,13,[99,129,65],399,2.64,62,.37);
fs.writeFileSync(process.argv[2] || path.join(__dirname,'../../game/assets/trees/meadow_sprays.png'),png(SIZE,pixels));

// 草丛之间的伏草层。每格 3.2 米，按像素做环绕，短叶和断茎可以横跨接缝。
// RG 为地表切向起伏，B 给出干草和鲜叶的覆盖率，A 表示叶间明暗。
function meadowFloor() {
    const n=SIZE*SIZE;
    const heights=new Float32Array(n);
    const shades=new Float32Array(n);
    const fibers=new Float32Array(n);
    const at=(x,y)=>((y&(SIZE-1))*SIZE+(x&(SIZE-1)));
    const angle=()=>rand(-Math.PI,Math.PI);
    // 腐殖层的细颗粒。叶片本身按由湿到干的顺序落在其上。
    for(let i=0;i<n;i++) {
        heights[i]=rand(-.09,.09);
        shades[i]=rand(.28,.64);
        fibers[i]=.5;
    }
    for(let cluster=0;cluster<3480;cluster++) {
        const x=rand(0,SIZE),y=rand(0,SIZE),phi=angle();
        const dry=rand()<.34;
        const count=dry ? rand(1,5) : rand(4,10);
        const value=rand(.11,.74);
        for(let f=0;f<count;f++) {
            const dir=phi+rand(-1.73,1.73);
            const u=Math.cos(dir),v=Math.sin(dir);
            const length=rand(9,47)*(dry ? 1.37 : 1.);
            const arc=rand(-.36,.36);
            const width=rand(.67,1.79);
            const z=rand(.14,.88);
            const originX=x+rand(-6,6),originY=y+rand(-6,6);
            const tone=clamp(value+rand(-.13,.15));
            for(let d=0;d<length;d+=.65) {
                const t=d/length;
                const rib=width*(dry ? 1.-t*.35 : 1.-t*t*.92);
                const lift=.38+.62*Math.sin(Math.PI*t);
                const curve=arc*d*t;
                for(let j=-3;j<=3;j++) {
                    const offset=curve+j*.81;
                    const i=at(Math.floor(originX+d*u-offset*v),Math.floor(originY+d*v+offset*u));
                    const strength=clamp(rib+.45-Math.abs(j)*.81);
                    if(strength<=0) continue;
                    const h=z*lift*strength;
                    if(h<=heights[i])continue;
                    heights[i]=h;
                    shades[i]=clamp(.5+(tone-.5)*strength+(.34*t-.12)*strength);
                    fibers[i]=.5+(dry ? .49 : -.4)*strength;
                }
            }
        }
    }
    const out=Buffer.alloc(n*4);
    for(let y=0;y<SIZE;y++) for(let x=0;x<SIZE;x++) {
        const i=at(x,y);
        const dx=heights[at(x-1,y)]-heights[at(x+1,y)];
        const dy=heights[at(x,y-1)]-heights[at(x,y+1)];
        const ao=heights[at(x-3,y)]+heights[at(x+3,y)]+heights[at(x,y+3)]+heights[at(x,y-3)];
        out[i*4]=Math.round(255*clamp(.5+dx*.68));
        out[i*4+1]=Math.round(255*clamp(.5+dy*.68));
        out[i*4+2]=Math.round(255*fibers[i]);
        out[i*4+3]=Math.round(255*clamp(shades[i]+.31*heights[i]-.102*ao));
    }
    return png(SIZE,out);
}
if (!process.argv[2] || process.argv[3]) {
    fs.writeFileSync(process.argv[3] || path.join(__dirname,'../../game/assets/trees/meadow_floor.png'),meadowFloor());
}
