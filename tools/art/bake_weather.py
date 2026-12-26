"""离线生成天空、云体和地表风化的周期标量场。依赖 NumPy，运行游戏不需要 Python。

从工程根目录执行 python tools/art/bake_weather.py --godot <Godot 4.8 路径>。
生成的是线性标量数据，保持 R8 / RGBA8，不进行 sRGB 转换或有损压缩。
"""
import argparse
from pathlib import Path
import os
import subprocess
import tempfile

import numpy as np


ROOT = Path(__file__).resolve().parents[2]
RAND = np.random.default_rng(209)


def blur_noise(size, freq, dimensions=2, aspect=1):
    """在单位环面上做带通滤波，频率指完整纹理内的周期数。"""
    shape = (size,) * dimensions
    k = np.fft.fftfreq(size, 1 / size).astype('f')
    k2 = sum(np.square(f * (aspect if i == 0 else 1.0))
             for i, f in enumerate(np.ix_(*([k] * dimensions))))
    r2 = k2 / freq**2
    spectrum = np.fft.fftn(RAND.standard_normal(shape, dtype=np.float32))
    noise = np.fft.ifftn(spectrum * (np.exp(-r2) - np.exp(-r2 * 4.0))).real
    return noise.astype('f') / noise.std()


def cells(size, count):
    """周期 Worley 细胞。离细胞核的距离控制云体内的亮丘。"""
    step = np.arange(size, dtype='f') * count / size
    base = step.astype('i')
    d = step - base
    z, y, x = np.ix_(base, base, base)
    fz, fy, fx = np.ix_(d, d, d)
    field = RAND.random((count, count, count, 3), dtype=np.float32) * 0.87 + 0.065
    minimum = np.full((size,) * 3, 4, 'f')
    for i, j, k in np.ndindex(3, 3, 3):
        offset = field[(z+i-1) % count, (y+j-1) % count, (x+k-1) % count]
        d2 = (fx+1-k-offset[..., 0])**2 + (fy+1-j-offset[..., 1])**2 + (fz+1-i-offset[..., 2])**2
        np.minimum(minimum, d2, out=minimum)
    return 1 - np.minimum(1, np.sqrt(minimum))


def bilinear(a, u, v):
    n = len(a)
    x = np.floor(u).astype('i')
    y = np.floor(v).astype('i')
    dx, dy = u - x, v - y
    return ((1-dy) * ((1-dx)*a[y % n, x % n]+dx*a[y % n, (x+1) % n])
            + dy * ((1-dx)*a[(y+1) % n, x % n]+dx*a[(y+1) % n, (x+1) % n]))


def density(a, spread=0.19):
    return np.clip(0.5 + (a - np.mean(a)) / a.std()*spread, 0, 1)


def fractures(u, v, count):
    """周期节理网络，最近和次近岩块的距离差决定裂隙的宽度。"""
    x, y = u * (count / len(u)), v * (count / len(u))
    ix, iy = np.floor(x).astype('i'), np.floor(y).astype('i')
    fx, fy = x - ix, y - iy
    sites = RAND.random((count, count, 3), dtype=np.float32) * .82 + .09
    nearest = np.full_like(x, 8.)
    second = nearest.copy()
    strata = np.zeros_like(x)
    for i, j in np.ndindex(3, 3):
        tx, ty = (ix+i-1) % count, (iy+j-1) % count
        dx = sites[ty, tx, 0]+(i-1)-fx
        dy = sites[ty, tx, 1]+(j-1)-fy
        d = dx*dx + dy*dy
        strata = np.where(d < nearest, sites[ty, tx, 2], strata)
        second = np.minimum(second, np.maximum(nearest, d))
        nearest = np.minimum(nearest, d)
    return np.sqrt(second)-np.sqrt(nearest), strata


def erosion_field(n):
    """R 岩面裂隙，G 节理高低，B 风成沙脊，A 风蚀碎屑。单独生成 MIP 供远景采样。"""
    v, u = np.mgrid[:n, :n].astype('f')
    def rough(freq, octaves, fade=.58, aspect=1.):
        return sum(blur_noise(n, freq * 2**i, aspect=aspect) * fade**i for i in range(octaves))
    bend = rough(4, 6, .50)
    fold = rough(5, 6, .52)
    a, blocks = fractures(u + 11*bend + 3*fold, v + 8*fold, 14)
    b, splinters = fractures(u + 3.4*fold, v + 4.3*bend, 49)
    bed = bilinear(rough(23, 5, .61, .32), u+24*bend, v+7*fold)
    gaps = np.exp(-a*22) + .6*np.exp(-b*14) + .16*np.abs(bed)
    face = .45*blocks + .21*splinters - .39*gaps + .127*bed + .15*fold
    grain = rough(16, 5, .78)
    # 主风向上的迎风缓坡与短背风坡。小风纹在着色器中按实际距离再次投影。
    stream = rough(6, 4, .53, .37)
    phase = (u*3.+v*17.) * (2.*np.pi/n) + .97*bend + .39*fold + stream*.12
    dune = np.sin(phase+.51*np.cos(phase+.39)) + .28*stream + .31*fold
    rubble = np.abs(grain+.46*rough(85, 3)) - .58*gaps
    return np.stack([density(-gaps,.175), density(face,.179),
                     density(dune,.203), density(rubble,.186)],axis=-1)


def generate(directory):
    n = 1024
    v, u = np.mgrid[:n, :n].astype('f')
    def fbm(freq, count, gain=0.56, aspect=1.0):
        return sum(blur_noise(n, freq*2**i, 2, aspect)*gain**i for i in range(count))
    # 云量和冷暖地貌的斑块取自不同频带。风卷形状也用于地面云影。
    dx = fbm(5, 6) * 12
    dy = fbm(5, 6) * 12
    cloud = density(bilinear(fbm(6.5, 7, .64), u+dx, v+dy))
    folds = fbm(8.5, 6, .64)
    husk = density(bilinear(folds, u-dy*.52, v+dx*.73))
    plume = density(bilinear(fbm(8.4, 6, .69, .23), u+dx*.85, v+dx*.40+dy*.77))
    ridge = density(sum(.72**i*(1.0-abs(bilinear(blur_noise(n, 11.0*2**i), u+dx*.72, v+dy*.54)))
                        for i in range(6)))
    field = np.stack([cloud,husk,plume,ridge],axis=-1)
    (field*255+.5).astype('uint8').tofile(directory/'field.bin')
    side = 96
    vapor = cells(side, 5)*.56 + cells(side, 9)*.28 + cells(side, 18)*.16
    lobe = blur_noise(side, 4, 3)*.13 + blur_noise(side, 9, 3)*.057 + blur_noise(side, 23, 3)*.024
    volume = density(vapor*.94 + lobe, .1875)
    (volume*255+.5).astype('uint8').tofile(directory/'cloud.bin')
    (erosion_field(n)*255+.5).astype('uint8').tofile(directory/'erosion.bin')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot',default=os.getenv('GODOT_EXE','godot'))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as d:
        generate(Path(d))
        subprocess.run([args.godot, '--headless', '--path', str(ROOT/'game'), '--script',
                        'res://tools/bake_weather.gd', '--', d], check=True)

if __name__ == '__main__':
    main()
