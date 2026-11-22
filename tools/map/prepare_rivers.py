"""河流离线预处理：hydro.json → rivers.bin（地图与 3D 共用同一份）。

做的处理（全部离线，运行时只读结果）：
  1. 断口合并：端点相距 < 0.06° 的折线接起来（四种接法都试）
  2. 入海口延伸：末端在陆地时，沿上下游方向 ±30° 扇出找海（不穿 700m 以上高地）
  3. 加密：点距 > 0.12° 的段插值补点，加轻微横向扰动，去掉直尺感
  4. 绕行：点落在 700m 以上高地时就近挪到低处
  5. 湖内点：落在 DEM 水面（h < 0）且距河线两端都远的点剔除（河进湖不再横穿）

输出：game/data/generated/rivers.bin
  格式：'RVBN' + uint32 版本 + uint32 条数 + 每条(uint32 点数 + float32 minlon,minlat + float32 maxlon,maxlat + 点串 lon,lat float32)

用法：python tools/map/prepare_rivers.py [--stats]
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
HYDRO = ROOT / "game" / "data" / "raw" / "hydro.json"
DEM = ROOT / "game" / "data" / "raw" / "dem2k.bin"
OUT = ROOT / "game" / "data" / "generated" / "rivers.bin"

DEM_W, DEM_H = 16384, 8192
DEM_MIN, DEM_MAX = -11000.0, 9000.0

MERGE_GAP = 0.25
DENSE_GAP = 0.12
MOUNTAIN = 700.0
SEA_LEVEL = -5.0
MAX_LEVEL = 9      # 不过滤：与 3D 世界用同一份 hydro.json 全量河道


class Height:
    def __init__(self):
        if DEM.exists():
            self.h = np.memmap(DEM, dtype="<u2", mode="r", shape=(DEM_H, DEM_W))
        else:
            self.h = None

    def at(self, lon, lat):
        if self.h is None:
            return 0.0
        x = int((lon + 180.0) / 360.0 * DEM_W)
        y = int((90.0 - lat) / 180.0 * DEM_H)
        if not (0 <= x < DEM_W and 0 <= y < DEM_H):
            return 0.0
        return float(self.h[y, x]) / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN


def dist(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5



def hairpin(a_tail, b_head, min_angle=90.0):
    """检查接上去会不会回折（发卡弯）：夹角小于阈值就拒绝。"""
    import math
    if len(a_tail) < 2 or len(b_head) < 2:
        return False
    v1 = (a_tail[-1][0] - a_tail[-2][0], a_tail[-1][1] - a_tail[-2][1])
    v2 = (b_head[1][0] - b_head[0][0], b_head[1][1] - b_head[0][1])
    n1 = math.hypot(*v1); n2 = math.hypot(*v2)
    if n1 < 1e-9 or n2 < 1e-9:
        return False
    cos = (v1[0] * v2[0] + v1[1] * v2[1]) / (n1 * n2)
    ang = math.degrees(math.acos(max(-1.0, min(1.0, cos))))
    return ang < min_angle


def merge(rivs):
    """端点合并，四种接法。"""
    rounds = 0
    while rounds < 6:
        rounds += 1
        merged = False
        i = 0
        while i < len(rivs):
            a = rivs[i]
            j = i + 1
            while j < len(rivs):
                b = rivs[j]
                joined = None
                if dist(a[-1], b[0]) < MERGE_GAP and not hairpin(a, b):
                    joined = a + b[1:]
                elif dist(a[-1], b[-1]) < MERGE_GAP and not hairpin(a, b[::-1]):
                    joined = a + b[::-1][1:]
                elif dist(a[0], b[-1]) < MERGE_GAP and not hairpin(b, a):
                    joined = b + a[1:]
                elif dist(a[0], b[0]) < MERGE_GAP and not hairpin(b[::-1], a):
                    joined = b[::-1] + a[1:]
                if joined:
                    rivs[i] = joined
                    rivs.pop(j)
                    merged = True
                    break
                j += 1
            i += 1
        if not merged:
            break
    return rivs


def extend_mouth(pts, hgt):
    """末端在陆地时找最近的入海方向。"""
    best = None
    best_d = 1e9
    for end in (0, 1):
        tip = pts[-1] if end == 0 else pts[0]
        if hgt.at(tip[0], tip[1]) < SEA_LEVEL:
            continue
        ref = pts[-2] if end == 0 else pts[1]
        base = np.array([tip[0] - ref[0], tip[1] - ref[1]])
        n = np.linalg.norm(base)
        if n < 1e-9:
            continue
        base = base / n
        for deg in range(-30, 31, 10):
            a = np.deg2rad(deg)
            d = np.array([base[0] * np.cos(a) - base[1] * np.sin(a),
                          base[0] * np.sin(a) + base[1] * np.cos(a)])
            p = np.array(tip, dtype=float)
            blocked = False
            for _ in range(400):
                p = p + d * 0.004
                h = hgt.at(p[0], p[1])
                if h > MOUNTAIN:
                    blocked = True
                    break
                if h < SEA_LEVEL:
                    dd = dist(tip, (p[0], p[1]))
                    if dd < best_d:
                        best_d = dd
                        best = (end, (round(float(p[0]), 4), round(float(p[1]), 4)))
                    break
            if blocked:
                continue
        if best:
            break
    if not best:
        return pts
    end, pt = best
    return pts + [pt] if end == 0 else [pt] + pts


def densify(pts):
    out = [pts[0]]
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        gap = dist(a, b)
        if gap > DENSE_GAP:
            steps = min(int(gap / 0.05), 30)
            dx, dy = b[0] - a[0], b[1] - a[1]
            ln = max((dx * dx + dy * dy) ** 0.5, 1e-9)
            nx, ny = -dy / ln, dx / ln
            for k in range(1, steps):
                t = k / steps
                wob = np.sin(t * np.pi) * 0.012 * np.sin(i * 2.7 + t * 5.1)
                out.append((round(a[0] + dx * t + nx * wob, 5),
                            round(a[1] + dy * t + ny * wob, 5)))
        out.append(b)
    return out


def reroute(pts, hgt):
    out = []
    for p in pts:
        if hgt.at(p[0], p[1]) <= MOUNTAIN:
            out.append(p)
            continue
        best = p
        bh = hgt.at(p[0], p[1])
        for k in range(8):
            a = np.deg2rad(k * 45)
            for r in (0.03, 0.06, 0.09, 0.12):
                c = (p[0] + np.cos(a) * r, p[1] + np.sin(a) * r)
                h = hgt.at(c[0], c[1])
                if h < bh:
                    bh, best = h, c
            if bh < 400:
                break
        out.append((round(best[0], 5), round(best[1], 5)))
    return out


def trim_lake_cross(pts, hgt):
    """河进湖：只保留湖外的点（湖内不画线）。"""
    keep = [p for p in pts if hgt.at(p[0], p[1]) >= 0.0]
    return keep if len(keep) >= 2 else pts


def main():
    hydro = json.loads(HYDRO.read_text(encoding="utf-8"))
    hgt = Height()
    rivs = []
    for r in hydro.get("rivers", []):
        pts = [(round(float(q[0]), 5), round(float(q[1]), 5)) for q in r["p"]]
        lvl = int(r.get("r", 5))
        if len(pts) >= 2 and lvl <= MAX_LEVEL:
            rivs.append((lvl, pts))

    print("原始河段 %d 条" % len(rivs))
    levels = [lv for lv, _ in rivs]
    pts_only = [p for _, p in rivs]
    merged = merge(pts_only)
    print("合并后 %d 条" % len(merged))

    # 合并后仍要保留等级：用折线上任意一点去找最近的原始河段，取它的等级
    import math as _m
    def level_of(pts):
        q = pts[len(pts) // 2]
        best, bl = 1e9, 5
        for lv, sp in rivs:
            for t in sp[::max(1, len(sp) // 8)]:
                d = (t[0] - q[0]) ** 2 + (t[1] - q[1]) ** 2
                if d < best:
                    best, bl = d, lv
        return bl

    out = []
    levels_out = []
    for pts in merged:
        pts = extend_mouth(pts, hgt)
        pts = densify(pts)
        pts = reroute(pts, hgt)
        # 不剔点：河段断在低洼处也是真实河道，剔了反而成断口
        if len(pts) >= 2:
            out.append(pts)
            levels_out.append(level_of(pts))
    print("最终 %d 条，总点数 %d" % (len(out), sum(len(p) for p in out)))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT, "wb") as f:
        f.write(b"RVBN")
        f.write(struct.pack("<I", 1))
        f.write(struct.pack("<I", len(out)))
        for idx_out, pts in enumerate(out):
            xs = [p[0] for p in pts]
            ys = [p[1] for p in pts]
            f.write(struct.pack("<I", len(pts)))
            f.write(struct.pack("<4f", min(xs), min(ys), max(xs), max(ys)))
            f.write(struct.pack("<f", float(levels_out[idx_out])))
            for p in pts:
                f.write(struct.pack("<2f", p[0], p[1]))
    print("写出 %s（%.1f MB）" % (OUT.name, OUT.stat().st_size / 1048576))
    return 0


if __name__ == "__main__":
    sys.exit(main())
