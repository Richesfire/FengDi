"""生成稀疏"河面高度"表 river_water.bin（供地形钳制和河面带共用）。

原理：
  每段河取其所在格子的 DEM 高度作为水位（同一横断面用同一个值），
  在河宽范围内把水位写进按 1° 分块的稀疏表。
  地形侧用 min(地形, 水位 - 1.5m) 把河床压到水面以下；
  水面侧直接读这个水位，两边同源，不会再对不齐。

输出格式（小端）：
  'RWTR' + uint32 版本 + uint32 块数
  每块：int16 lon0, int16 lat0, uint16 w, uint16 h, 然后 w*h 个 uint16（水位×10，0=无河）

用法：python tools/map/build_river_water.py
"""
import struct
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
RIVERS = ROOT / "game" / "data" / "generated" / "rivers.bin"
DEM = ROOT / "game" / "data" / "raw" / "dem.bin"          # 4096x2048
OUT = ROOT / "game" / "data" / "generated" / "river_water.bin"

DEM_W, DEM_H = 4096, 2048
DEM_MIN, DEM_MAX = -11000.0, 9000.0
BLOCK = 1.0            # 1° 一块
STEP = 0.02            # 块内分辨率（约 2 km；水位变化很慢，够用）
CARRY = 1.5            # 河床比水面低多少米


def read_rivers():
    raw = RIVERS.read_bytes()
    if raw[:4] != b"RVBN":
        raise SystemExit("rivers.bin 格式不对")
    _v, count = struct.unpack_from("<II", raw, 4)
    i = 12
    out = []
    for _ in range(count):
        n = struct.unpack_from("<I", raw, i)[0]
        i += 4 + 16
        lv = struct.unpack_from("<f", raw, i)[0]
        i += 4
        pts = [struct.unpack_from("<2f", raw, i + 8 * k) for k in range(n)]
        i += 8 * n
        out.append((lv, pts))
    return out


def main():
    dem = np.fromfile(DEM, dtype="<u2").reshape(DEM_H, DEM_W).astype(np.float32)
    dem = dem / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN

    def dem_at(lon, lat):
        x = int((lon + 180.0) / 360.0 * DEM_W)
        y = int((90.0 - lat) / 180.0 * DEM_H)
        x = min(max(x, 0), DEM_W - 1)
        y = min(max(y, 0), DEM_H - 1)
        return float(dem[y, x])

    blocks = {}      # (bx, by) -> np.ndarray
    npts = 0
    for lv, pts in read_rivers():
        width_km = min(max(110.0 * (1.7 ** (6.0 - lv)), 60.0), 1200.0) / 1000.0
        half = width_km / 2.0
        for k in range(len(pts) - 1):
            x0, y0 = pts[k]
            x1, y1 = pts[k + 1]
            seg = max(abs(x1 - x0), abs(y1 - y0))
            n = max(int(seg / (STEP / 2.0)), 1)
            for t in range(n + 1):
                lon = x0 + (x1 - x0) * t / n
                lat = y0 + (y1 - y0) * t / n
                level = dem_at(lon, lat)          # 该点水位
                if level < -5.0:
                    continue
                bx, by = int(np.floor(lon / BLOCK)), int(np.floor(lat / BLOCK))
                key = (bx, by)
                if key not in blocks:
                    blocks[key] = np.zeros((int(BLOCK / STEP), int(BLOCK / STEP)), dtype=np.uint16)
                g = blocks[key]
                gh, gw = g.shape
                # 把该点周围河宽内的格子写水位
                r = max(int(half / (STEP * 111.0)) , 1)
                cx = int((lon - bx * BLOCK) / STEP)
                cy = int((lat - by * BLOCK) / STEP)
                for dy in range(-r, r + 1):
                    for dx in range(-r, r + 1):
                        px, py = cx + dx, cy + dy
                        if 0 <= px < gw and 0 <= py < gh:
                            v = int(round(level * 10.0)) + 10000
                            if v > 0:
                                g[py, px] = v
                npts += 1

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT, "wb") as f:
        f.write(b"RWTR")
        f.write(struct.pack("<I", 1))
        f.write(struct.pack("<I", len(blocks)))
        for (bx, by), g in blocks.items():
            gh, gw = g.shape
            f.write(struct.pack("<hhHH", bx, by, gw, gh))
            f.write(g.tobytes())
    nz = sum(int((g > 0).sum()) for g in blocks.values())
    print("水位块 %d 个，有效格 %d，输出 %.1f MB"
          % (len(blocks), nz, OUT.stat().st_size / 1048576))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
