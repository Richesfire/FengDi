// 《锋镝》枝叶图集。运行 node tools/art/bake_foliage.cjs [输出.png]，仅用 Node 内置模块。
// 左上与右上沿用原树木 GLB 的松针和阔叶 UV。左下四格为老树皮、白桦、柳条和复叶。
// 右下是早期道具的石质表面。游戏直接分发烘好的图集，无需在玩家电脑上安装 Node。
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const png = require('./atlas_png.cjs');
const SIZE = 2048;
const pixels = Buffer.alloc(SIZE * SIZE * 4);
let state = 261208;
function rand() {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 4294967296;
}
const lerp = (a, b, t) => a + t * (b - a);
const between = (a, b) => lerp(a, b, rand());
const sat = x => Math.max(0, Math.min(1, x));
const byte = x => Math.max(0, Math.min(255, Math.round(x)));
const mix = (a, b, t) => [lerp(a[0], b[0], t), lerp(a[1], b[1], t)];
const add = (p, t, r) => [p[0] + Math.cos(t) * r, p[1] + Math.sin(t) * r];
const lut = Float32Array.from({ length: 65536 }, rand);
function noise(x, y) {
    const i = Math.floor(x), j = Math.floor(y);
    const hash = (u, v) => lut[(u & 255) + ((v & 255) << 8)];
    const ease = t => t * t * (3 - 2 * t);
    return lerp(lerp(hash(i, j), hash(i + 1, j), ease(x-i)),
        lerp(hash(i, j+1), hash(i+1, j+1), ease(x-i)), ease(y-j)) - .5;
}
function put(x, y, r, g, b) {
    let i = (y * SIZE + x) * 4;
    pixels[i++] = byte(r);
    pixels[i++] = byte(g);
    pixels[i++] = byte(b);
    pixels[i] = 255;
}

// 在每个枝叶格的局部坐标中以双倍分辨率画出纤细的针叶和枝末。
function foliage(X, Y, edge, form) {
    const N = edge * 2;
    const scale = N / 1024;
    const canvas = new Uint8ClampedArray(N * N * 3);
    function ink(x, y, color, l) {
        if (x < 0 || y < 0 || x >= N || y >= N) return;
        let i = (y * N + x) * 3;
        canvas[i++] = color[0] * l;
        canvas[i++] = color[1] * l;
        canvas[i] = color[2] * l;
    }
    function stroke(a, b, r0, r1, color) {
        const dx = b[0]-a[0], dy = b[1]-a[1];
        const count = Math.ceil(Math.hypot(dx, dy) * scale * 1.4);
        for (let i = 0; i <= count; i++) {
            const t = i / count, r = Math.max(.52, lerp(r0, r1, t) * scale);
            const x = (a[0]+dx*t) * scale, y = (a[1]+dy*t) * scale;
            for (let j = Math.ceil(y-r); j <= y+r; j++) {
                const half = Math.sqrt(Math.max(0, r*r - (j-y)*(j-y)));
                for (let k = Math.ceil(x-half); k <= x+half; k++)
                    ink(k, j, color, 1 + .11*(y-j)/r);
            }
        }
    }
    function stem(a, b, weight, tint) {
        const mid = mix(a,b,.52);
        mid[0] += between(-.065,.065) * (b[1]-a[1]);
        mid[1] += between(-.085,.085) * (b[0]-a[0]);
        const point = t => mix(mix(a,mid,t),mix(mid,b,t),t);
        for (let i=0; i<8; i++)
            stroke(point(i/8),point((i+1)/8), weight*(1-i*.10),weight*(.9-i*.10),tint);
        return point;
    }
    function leaf(p, angle, length, width, tone) {
        const u = Math.cos(angle), v = Math.sin(angle);
        const curve = between(-.48,.48), lean = between(-.23,.23);
        const hue = rand();
        const color = [lerp(70,113,hue)*tone,lerp(94,129,hue)*tone,lerp(44,56,hue)*tone];
        const span = Math.ceil(length*scale*1.5), cols = Math.ceil(width*scale*1.5);
        for (let i=0; i<=span; i++) {
            const t = i/span, x = t*length, bend = curve * t * (1-t) * 4;
            const ridge = .029 * Math.sin(t*9*Math.PI) + .016 * Math.sin(t*37*Math.PI);
            const extent = Math.pow(Math.sin(t*Math.PI),.71) * (1.16-.36*t+ridge);
            for (let j=-cols; j<=cols; j++) {
                const side = j/cols, y = width * (side*extent + bend);
                const a = Math.floor((p[0]+u*x-v*y)*scale);
                const b = Math.floor((p[1]+v*x+u*y)*scale);
                const rib = Math.abs(side)<.045 ? .24*(1-t) : 0;
                const vein = Math.pow(Math.max(0,Math.cos(48*t - 7*Math.abs(side))),13);
                const light = .76+.22*t + (.16+lean)*side + .10*Math.abs(side)
                    + rib + .095*vein + .075*noise(a*.14,b*.14);
                ink(a,b,color,light);
            }
        }
    }
    if (form === 'pine') {
        const axis = stem([35,505],[935,474],9,[97,82,59]);
        for (let i=0; i<26; i++) {
            const t = .08 + i*.033, side = (i%2)*2-1;
            const angle = side*between(.59,1.22)*(1.05-.48*t);
            const origin = axis(t);
            const length = between(250,395)*(1.15-.86*t);
            const branch = stem(origin,add(origin,angle,length),4.5,[95,84,55]);
            for (let k=0; k<11; k++) {
                const start = branch(.08+k*.088);
                const dir = angle + (k%2?1:-1)*between(.29,.92);
                const tip = add(start,dir,between(48,112)*(1.0-.38*t));
                stroke(start,tip,1.9,.75,[95,91,54]);
                const shade = between(.74,1.26);
                for (let n=0; n<36; n++) {
                    const s = n/36, a = mix(start,tip,s);
                    const b = add(a,dir + (n%2?1:-1)*between(.22,1.45)*(1.2-.75*s),between(17,42));
                    const tone = shade*(.67+.37*s)*between(.83,1.16);
                    stroke(a,b,1.5,.32,[78*tone,103*tone,55*tone]);
                }
            }
        }
    } else {
        const thin = form === 'willow', compound = form === 'compound';
        const axis = stem([39,542],[897,500],9,[86,73,44]);
        const points = [[236,241],[166,689],[418,145],[398,862],[650,193],
            [622,781],[805,282],[864,689],[883,425],[603,555],[515,392],[449,692]];
        for (let j=0; j<points.length; j++) {
            const from = axis(sat((points[j][0]-between(130,320))/860));
            const tip = points[j], angle = Math.atan2(tip[1]-from[1], tip[0]-from[0]);
            const branch = stem(from,tip,5.2,[100,85,51]);
            for (let k=0; k<7; k++) {
                const p = branch(.22+.119*k);
                const dir = angle + (k%2?1:-1)*between(.40,1.28);
                const shoot = stem(p,add(p,dir,between(50,129)),2.4,[108,102,55]);
                const count = thin ? 10 : (compound ? 11 : 5);
                const shade = between(.72,1.24);
                for (let n=0; n<count; n++) {
                    const s = n/count;
                    const start = shoot(.18+.82*s);
                    const phi = dir + (n%2?1:-1)*between(.43,1.59)*(1.08-.40*s);
                    const length = between(.68,1.17)*(thin ? 122 : (compound ? 57 : 89));
                    const width = length*(thin ? .072 : (compound ? .234 : between(.15,.30)));
                    leaf(start,phi,length,width,shade*between(.79,1.23)*(.79+.24*s));
                }
            }
        }
    }
    let coverage = 0;
    for (let y=0; y<edge; y++) for (let x=0; x<edge; x++) {
        let r=0, g=0, b=0, count=0;
        const index = (y*N+x)*6;
        for (const i of [index,index+3,index+3*N,index+3*N+3]) {
            if (!canvas[i+1]) continue;
            r+=canvas[i]; g+=canvas[i+1]; b+=canvas[i+2]; count++;
        }
        if (!count) continue;
        const alpha = count*.25 * sat((Math.min(x,y,edge-x,edge-y)/edge-.025)*42);
        if (alpha===0) continue;
        put(X+x,Y+y,r/count,g/count,b/count);
        pixels[((Y+y)*SIZE+X+x)*4+3] = byte(alpha*255);
        coverage += alpha;
    }
    console.log(form, (100*coverage/(edge*edge)).toFixed(1)+'%');
}

function barkAndStone() {
    for (let y=0; y<512; y++) for (let x=0; x<512; x++) {
        const warp = 37*noise(x*.009,y*.006)+9*noise(x*.031,y*.027)+3*noise(x*.27,y*.095);
        const s = x+warp;
        const crack = Math.abs(noise(s*.054,y*.009));
        const grain = Math.abs(noise(s*.18,y*.027));
        const groove = sat(1-crack*9);
        const weather = noise(x*.019,y*.015);
        const worn = sat(3*noise(s*.087,y*.035)+weather);
        const val = 95+66*weather + 34*noise(s*.19,y*.014)+50*noise(x*.50,y*.33)
            +20*worn-43*groove-23*sat(1-grain*8);
        put(x,1024+y,val*1.04+6,val*.97+2,val*.86);
        const scar = sat(6*noise(x*.03,y*.32+warp*.061)-1.52);
        let silver = 165+55*weather+24*noise(x*.06,y*.29)+18*noise(x,y)-102*scar;
        put(512+x,1024+y,silver+3,silver,silver*.91);
    }
    for (let y=0; y<1024; y++) for (let x=0; x<1024; x++) {
        const warp = 25*noise(x/51,y/62);
        const stratum = noise(x/40,(y+warp+.23*x)/9);
        const s = 127+50*noise(x/130,y/124)+26*stratum+24*noise(x/9,y/10)
            +24*noise(x/2.3,y/2.1)+19*noise(x,y);
        put(1024+x,1024+y,s*1.03,s,s*.93);
    }
}

foliage(0,0,1024,'pine');
foliage(1024,0,1024,'oak');
foliage(0,1536,512,'willow');
foliage(512,1536,512,'compound');
barkAndStone();
const out = process.argv[2] || path.join(__dirname,'../../game/data/textures/bark_leaf_atlas.png');
fs.writeFileSync(out,png(SIZE,pixels));
