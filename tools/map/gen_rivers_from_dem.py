"""从 DEM 直接生成河网（不沿用 hydro.json）。

原理：D8 流向 + 汇流累积（指针倍增加速）→ 按累积量分级提河网 → 输出折线。
因为水是"顺着地形流"的，生成的河天然贴合地图上的山谷，不会出现穿山、悬空。

用法：
  python tools/map/gen_rivers_from_dem.py            # 默认 4096x2048
  python tools/map/gen_rivers_from_dem.py --min 400  # 调阈值（越大河越少）

输出：game/data/generated/rivers.bin（RVBN 格式，与地图/3D 共用的那一份）
"""
import struct
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
DEM = ROOT / "game" / "data" / "raw" / "dem.bin"      # 4096x2048
OUT = ROOT / "game" / "data" / "generated" / "rivers.bin"

W, H = 4096, 2048
DEM_MIN, DEM_MAX = -11000.0, 9000.0
SEA = 0.0          # 低于这个高程算海，不生成河


def lonlat(x, y):
    return x / W * 360.0 - 180.0, 90.0 - y / H * 180.0


def main():
    min_acc = 400
    if "--min" in sys.argv:
        min_acc = int(sys.argv[sys.argv.index("--min") + 1])

    print("读 DEM ...")
    raw = np.fromfile(DEM, dtype="<u2").reshape(H, W).astype(np.float32)
    h = raw / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN

    # 轻微平滑，避免单格噪声导致流向乱跳
    from scipy import ndimage as ndi
    hs = ndi.gaussian_filter(h, 1.0)
    land = hs > SEA
    print("陆地格 %d / %d" % (land.sum(), hs.size))

    # ---- D8 流向：指向八邻域里最低的一格 ----
    print("算流向 ...")
    big = 1e9
    best = np.full((H, W), big, dtype=np.float32)
    nxt = np.full((H, W), -1, dtype=np.int32)
    idx = np.arange(H * W, dtype=np.int32).reshape(H, W)
    for dy, dx in [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]:
        ys = slice(max(0, -dy), H - max(0, dy))
        xs = slice(max(0, -dx), W - max(0, dx))
        ys2 = slice(max(0, dy), H - max(0, -dy))
        xs2 = slice(max(0, dx), W - max(0, -dx))
        nb = hs[ys2, xs2]
        better = nb < best[ys, xs]
        best[ys, xs] = np.where(better, nb, best[ys, xs])
        nxt[ys, xs] = np.where(better, idx[ys2, xs2], nxt[ys, xs])
    # 只保留"确实更低"的流向
    nxt = np.where(best < hs, nxt, -1).astype(np.int32)
    nxt = np.where(land.ravel().reshape(H, W), nxt, -1)

    # ---- 汇流累积：指针倍增 ----
    print("算汇流累积 ...")
    acc = np.ones(H * W, dtype=np.float32)
    ptr = nxt.ravel().copy()
    tgt = ptr.copy()
    for _ in range(14):          # 2^14 足够覆盖最长流路
        valid = tgt >= 0
        if not valid.any():
            break
        acc += np.where(valid, acc[np.maximum(tgt, 0)], 0.0)
        tgt = np.where(valid, ptr[np.maximum(tgt, 0)], -1)
    acc = acc.reshape(H, W)

    # ---- 提河网：累积量超过阈值的格子，沿流向连成折线 ----
    print("提取河网 ...")
    river = (acc >= min_acc) & land
    print("河道格 %d" % river.sum())

    # 每个河格的上游河格数：=1 或 0 的作为起点
    upstream = np.zeros((H, W), dtype=np.int32)
    ys, xs = np.nonzero(river)
    for dy, dx in [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]:
        yy = ys + dy
        xx = xs + dx
        ok = (yy >= 0) & (yy < H) & (xx >= 0) & (xx < W)
        # 邻格若流向本格则计入上游
        t = np.zeros(len(ys), dtype=bool)
        t[ok] = nxt[yy[ok], xx[ok]] == (ys[ok] * W + xs[ok])
        upstream[ys[t], xs[t]] += 1

    starts = np.argwhere(river & (upstream == 0))
    print("河源 %d 个" % len(starts))

    lines = []
    visited = np.zeros((H, W), dtype=bool)
    for sy, sx in starts:
        pts = []
        y, x = int(sy), int(sx)
        for _ in range(20000):
            if not (0 <= y < H and 0 <= x < W) or not river[y, x] or visited[y, x]:
                break
            visited[y, x] = True
            pts.append((y, x))
            n = nxt[y, x]
            if n < 0:
                break
            y, x = divmod(int(n), W)
        if len(pts) >= 6:
            lines.append(pts)
    print("折线 %d 条" % len(lines))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT, "wb") as f:
        f.write(b"RVBN")
        f.write(struct.pack("<I", 1))
        f.write(struct.pack("<I", len(lines)))
        total = 0
        for pts in lines:
            ll = [lonlat(x, y) for y, x in pts]
            xs_ = [p[0] for p in ll]
            ys_ = [p[1] for p in ll]
            f.write(struct.pack("<I", len(ll)))
            f.write(struct.pack("<4f", min(xs_), min(ys_), max(xs_), max(ys_)))
            for lon, lat in ll:
                f.write(struct.pack("<2f", lon, lat))
            total += len(ll)
    print("写出 %s：%d 条 / %d 点 / %.1f MB"
          % (OUT.name, len(lines), total, OUT.stat().st_size / 1048576))
    return 0


if __name__ == "__main__":
    sys.exit(main())
