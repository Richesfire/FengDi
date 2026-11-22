"""把河道"按"进谷底：每个河点朝附近最低处挪一点，让河贴合地图上的地形。

不做地理准确性的追求，只保证"河在谷里"，和地形阴影对得上。

用法：python tools/map/snap_rivers_to_valley.py
之后：python tools/map/prepare_rivers.py
"""
import json
import math
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
HYDRO = ROOT / "game" / "data" / "raw" / "hydro.json"
DEM = ROOT / "game" / "data" / "raw" / "dem.bin"      # 4096x2048

W, H = 4096, 2048
DEM_MIN, DEM_MAX = -11000.0, 9000.0
STEP = 0.02          # 每次挪动的经度步长（约 2 km）
ITERS = 4            # 最多挪几次
MAX_SHIFT = 0.09     # 总共不超过这个距离，防止跑远


class DemSampler:
    def __init__(self):
        self.a = np.fromfile(DEM, dtype="<u2").reshape(H, W).astype(np.float32)
        self.h = self.a / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN

    def at(self, lon, lat):
        x = int((lon + 180.0) / 360.0 * W)
        y = int((90.0 - lat) / 180.0 * H)
        if not (0 <= x < W and 0 <= y < H):
            return 0.0
        return float(self.h[y, x])


def snap(hg, lon, lat):
    ox, oy = lon, lat
    best = hg.at(lon, lat)
    for _ in range(ITERS):
        moved = False
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            nx = lon + dx * STEP
            ny = lat + dy * STEP * 0.6
            if math.hypot(nx - ox, ny - oy) > MAX_SHIFT:
                continue
            h = hg.at(nx, ny)
            if h < best - 0.5:
                best = h
                lon, lat = nx, ny
                moved = True
        if not moved:
            break
    return lon, lat


def smooth(pts, passes=2):
    for _ in range(passes):
        if len(pts) < 3:
            break
        out = [pts[0]]
        for i in range(1, len(pts) - 1):
            out.append(((pts[i - 1][0] + pts[i][0] * 2 + pts[i + 1][0]) / 4.0,
                        (pts[i - 1][1] + pts[i][1] * 2 + pts[i + 1][1]) / 4.0))
        out.append(pts[-1])
        pts = out
    return pts


def main():
    data = json.loads(HYDRO.read_text(encoding="utf-8"))
    hg = DemSampler()
    moved_total = 0
    for r in data["rivers"]:
        pts = [(float(q[0]), float(q[1])) for q in r["p"]]
        new = []
        for lon, lat in pts:
            nlon, nlat = snap(hg, lon, lat)
            if nlon != lon or nlat != lat:
                moved_total += 1
            new.append((round(nlon, 4), round(nlat, 4)))
        new = smooth(new)
        r["p"] = [[round(a, 4), round(b, 4)] for a, b in new]
    HYDRO.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    print("按进谷底：移动了 %d 个河点" % moved_total)
    print("下一步：python tools/map/prepare_rivers.py")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
