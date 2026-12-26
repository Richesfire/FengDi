'use strict';
const zlib = require('node:zlib');
// RGBA8 PNG。以 Sub 预测器保存纹理的局部变化，不依赖外部图像库。
module.exports = function png(SIZE,pixels) {
    function uint32(n) { const b=Buffer.alloc(4); b.writeUInt32BE(n>>>0); return b; }
    function chunk(name,payload) {
        const body = Buffer.concat([Buffer.from(name),payload]);
        let crc = 0xffffffff;
        for (const c of body) {
            crc ^= c;
            for (let i=0; i<8; i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
        }
        return Buffer.concat([uint32(payload.length),body,uint32(~crc)]);
    }
    const scan=Buffer.alloc(pixels.length+SIZE);
    for (let y=0; y<SIZE; y++) {
        const row=y*SIZE*4;
        scan[row+y]=1;
        for (let i=0; i<SIZE*4; i++)
            scan[row+y+1+i]=pixels[row+i]-(i<4?0:pixels[row+i-4]);
    }
    const header=Buffer.concat([uint32(SIZE),uint32(SIZE),Buffer.from([8,6,0,0,0])]);
    return Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',header),
        chunk('IDAT',zlib.deflateSync(scan,{level:9})),chunk('IEND',Buffer.alloc(0))]);
};
