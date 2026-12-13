"""渭河局部改道（override）：lon 108.2–109.1 段整体南移，两端 20 km 平滑过渡。

读 water_network.bin（ver 任意）→ 按经度带平移 lat → 写回（ver 自增由参数给）。
水位不动（随后用 bake_water_levels.gd 重烘）。
"""
import os
import struct
import sys

import numpy as np

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(REPO, 'game', 'data', 'generated', 'water_network.bin')

SHIFT_DEG = 0.0090          # 南移约 995 m
BAND = (108.20, 109.10)     # 整段平移的经度范围
TRANS = 0.18                # 两端各 ~20 km 过渡
NEW_VER = 5


def smoothstep(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def weight(lon):
    lo, hi = BAND
    if lo <= lon <= hi:
        return 1.0
    if lon < lo:
        return smoothstep((lon - (lo - TRANS)) / TRANS)
    return smoothstep(((hi + TRANS) - lon) / TRANS)


def main():
    with open(BIN, 'rb') as f:
        magic = f.read(4)
        ver, nseg, npts, nriv = struct.unpack('<IIII', f.read(16))
        arr = np.frombuffer(f.read(), dtype='<f4').reshape(-1, 7).copy()
    print('读入 %s ver=%d 段=%d' % (os.path.basename(BIN), ver, nseg))

    moved = 0
    for i in range(len(arr)):
        for c in (0, 2):          # ax, bx → 对应 lat 在 +1
            lon = float(arr[i, c])
            w = weight(lon)
            if w > 1e-6:
                arr[i, c + 1] -= SHIFT_DEG * w
                moved += 1
    print('平移点数 %d / %d（Δ=%.1f m @ 满幅）'
          % (moved, len(arr) * 2, SHIFT_DEG * 110540.0))

    with open(BIN, 'wb') as g:
        g.write(b'WRN1')
        g.write(struct.pack('<IIII', NEW_VER, nseg, npts, nriv))
        g.write(arr.astype('<f4').tobytes())
    print('写回 ver=%d' % NEW_VER)


if __name__ == '__main__':
    main()
