"""校验 water_network.bin：渭河查询 + 随机 100 段 level<=terrain-1"""
import math
import os
import struct
import random

import numpy as np

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BIN = os.path.join(REPO, 'game', 'data', 'generated', 'water_network.bin')
DEM = os.path.join(REPO, 'game', 'data', 'raw', 'dem2k.bin')
GW, GH = 16384, 8192
DEM_MIN, DEM_MAX = -11000.0, 9000.0

dem = np.memmap(DEM, dtype='<u2', mode='r', shape=(GH, GW))


def dem_at(lon, lat):
    fx = (lon + 180.0) / 360.0 * GW - 0.5
    fy = (90.0 - lat) / 180.0 * GH - 0.5
    x0 = int(math.floor(fx)); y0 = int(math.floor(fy))
    tx = fx - x0; ty = fy - y0
    x0 = min(max(x0, 0), GW - 2); y0 = min(max(y0, 0), GH - 2)
    v = (float(dem[y0, x0]) * (1 - tx) * (1 - ty) + float(dem[y0, x0 + 1]) * tx * (1 - ty)
         + float(dem[y0 + 1, x0]) * (1 - tx) * ty + float(dem[y0 + 1, x0 + 1]) * tx * ty)
    return v / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN


def main():
    with open(BIN, 'rb') as f:
        magic = f.read(4)
        ver, nseg, npts, nriv = struct.unpack('<IIII', f.read(16))
        arr = np.frombuffer(f.read(), dtype='<f4').reshape(-1, 7)
    print('magic=%s ver=%d 段=%d 点=%d 河=%d  数组=%d' % (magic, ver, nseg, npts, nriv, len(arr)))

    # 1) 随机 100 段：level <= terrain-1
    random.seed(7)
    bad = 0
    worst = -1e9
    for _ in range(100):
        i = random.randrange(len(arr))
        ax, ay, bx, by, half, la, lb = arr[i]
        ta = dem_at(ax, ay)
        tb = dem_at(bx, by)
        da = ta - la
        db = tb - lb
        worst = max(worst, -(min(da, db)))
        if la > ta - 1.0 or lb > tb - 1.0:
            bad += 1
    print('随机 100 段：level>terrain-1 的 %d 段（最差余量 %.2f m）' % (bad, worst))

    # 2) 渭河查询：108.7,34.3 附近最近的段
    best = 1e18
    bi = -1
    for i, s in enumerate(arr):
        for (px, py) in ((s[0], s[1]), (s[2], s[3])):
            d = math.hypot((px - 108.7) * 111320 * math.cos(math.radians(34.3)),
                           (py - 34.3) * 110540)
            if d < best:
                best = d
                bi = i
    s = arr[bi]
    print('渭河最近段 #%d：距 %.0f m  half=%.1f m  水位 %.1f / %.1f  端点 (%.4f,%.4f)-(%.4f,%.4f)'
          % (bi, best, s[4], s[5], s[6], s[0], s[1], s[2], s[3]))
    ta = dem_at(s[0], s[1])
    print('  该点地形 %.1f m，水位−地形 = %.2f m' % (ta, s[5] - ta))


if __name__ == '__main__':
    main()
