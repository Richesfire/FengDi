"""生成河槽下陷栅格 river_carve.bin（供 3D 地形使用，地图不受影响）。

沿 rivers.bin 的河道，按"到中心线的距离"给出下陷深度：
  河心最深（默认 6 m），到岸边线性减到 0，形成 V 形河槽。
只对真正会画水面的河（rivers.bin 里的全部河）下陷。

输出：game/data/generated/river_carve.bin
  4096x2048，uint8，单位 0.05 m（0..12.75 m）

用法：python tools/map/build_river_carve.py [--depth 6] [--half 6]
  --depth 河心深度（米）
  --half  河槽半宽（格，4096 网格下一格约 9.8 km —— 这里按格数给，默认 1）
"""
import struct
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
RIVERS = ROOT / "game" / "data" / "generated" / "rivers.bin"
OUT = ROOT / "game" / "data" / "generated" / "river_carve.bin"

W, H = 16384, 8192      # 2.4 km 一格，才能画出 1~2 km 的河槽壁
UNIT = 0.05       # 每级 0.05 m（深度），uint8 最大 12.75 m


def read_rivers():
    raw = RIVERS.read_bytes()
    if raw[:4] != b"RVBN":
        raise SystemExit("rivers.bin 格式不对")
    _ver, count = struct.unpack_from("<II", raw, 4)
    i = 12
    lines = []
    for _ in range(count):
        n = struct.unpack_from("<I", raw, i)[0]
        i += 4 + 16
        lv = struct.unpack_from("<f", raw, i)[0]
        i += 4
        pts = [struct.unpack_from("<2f", raw, i + 8 * k) for k in range(n)]
        i += 8 * n
        lines.append((lv, pts))
    return lines


def main():
    depth = 8.0
    half_km = 3.0
    if "--depth" in sys.argv:
        depth = float(sys.argv[sys.argv.index("--depth") + 1])
    if "--half-km" in sys.argv:
        half_km = float(sys.argv[sys.argv.index("--half-km") + 1])

    lines = read_rivers()
    grid = np.zeros((H, W), dtype=np.uint8)   # 每格 = 到最近河线的距离 / 0.25 km
    step = 1.0 / W * 360.0 / 4.0     # 沿河采样步长（约 0.02°）
    cell_km = 40075.0 / W          # 一格多少公里（16384 网格约 2.4 km）

    for lv, pts in lines:
        river_w = min(max(110.0 * (1.7 ** (6.0 - lv)), 60.0), 1200.0)
        half_km = river_w / 2000.0 + 0.001       # 半宽 = 河宽/2 + 1 m
        dep = min(max(river_w / 400.0, 1.5), 8.0)  # 越宽越深
        for k in range(len(pts) - 1):
            x0, y0 = pts[k]
            x1, y1 = pts[k + 1]
            seg = max(abs(x1 - x0), abs(y1 - y0))
            n = max(int(seg / step), 1)
            for t in range(n + 1):
                lon = x0 + (x1 - x0) * t / n
                lat = y0 + (y1 - y0) * t / n
                cx = int((lon + 180.0) / 360.0 * W)
                cy = int((90.0 - lat) / 180.0 * H)
                # 真正按格子中心到河段的距离算，而不是按格数粗算
                half_cells = max(1, int(round(half_km / cell_km)))
                for dy in range(-half_cells - 1, half_cells + 2):
                    for dx in range(-half_cells - 1, half_cells + 2):
                        px, py = cx + dx, cy + dy
                        if not (0 <= px < W and 0 <= py < H):
                            continue
                        d_km = ((dx * dx + dy * dy) ** 0.5) * cell_km
                        if d_km > half_km + 2.0:
                            continue
                        v = dep * max(0.0, 1.0 - d_km / (half_km + 2.0))
                        q = int(round(v / UNIT))
                        if q > grid[py, px]:
                            grid[py, px] = q

    OUT.parent.mkdir(parents=True, exist_ok=True)
    grid.tofile(OUT)
    nz = int((grid > 0).sum())
    print("河槽栅格：%d 格有下陷（%.1f%%），最大 %.1f m -> %s"
          % (nz, 100.0 * nz / grid.size, grid.max() * UNIT, OUT.name))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
