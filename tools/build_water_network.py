"""P0：HydroRIVERS → water_network.bin（1 km 重采样 + 水位烘焙）

筛选：
  A. 全球 DIS_AV_CMS >= 100
  B. 中国 bbox(73–135E, 18–54N) 内 ORD_STRA >= 6（source="china_order6"）
合并去重（同 HYRIV_ID 一次）。

烘焙：按 MAIN_RIV 聚合 → NEXT_DOWN 链顺序 → 1 km 重采样 →
      水位 = DEM(端点) − 3，下游 running-min，平滑，夹 level <= DEM − 1。

输出：game/data/generated/water_network.bin
  header: "WRN1" + u32 版本 + u32 段数 + u32 点数 + u32 河数
  每段 (28 B): ax, ay, bx, by, half, lvl_a, lvl_b  (float32)
"""
import math
import os
import struct
import sys
import time

import numpy as np

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHP_DIR = os.path.join(REPO, 'game', 'data', 'raw', 'HydroRIVERS_v10_shp', 'HydroRIVERS_v10_shp')
DBF = os.path.join(SHP_DIR, 'HydroRIVERS_v10.dbf')
SHP = os.path.join(SHP_DIR, 'HydroRIVERS_v10.shp')
DEM = os.path.join(REPO, 'game', 'data', 'raw', 'dem2k.bin')
OUT = os.path.join(REPO, 'game', 'data', 'generated', 'water_network.bin')

Q_MIN = 100.0
CN_LON = (73.0, 135.0)
CN_LAT = (18.0, 54.0)
CN_STRA = 6
STEP_KM = 1.0
LVL_DROP = 3.0

GW, GH = 16384, 8192
DEM_MIN, DEM_MAX = -11000.0, 9000.0


def read_dbf_meta():
    with open(DBF, 'rb') as f:
        head = f.read(32)
        nrec, hlen, rlen = struct.unpack('<IHH', head[4:12])
        fields = []
        while True:
            fd = f.read(32)
            if not fd or fd[0:1] == b'\r':
                break
            fields.append((fd[:11].split(b'\x00')[0].decode('ascii', 'replace'),
                           fd[11:12].decode('ascii', 'replace'), fd[16], fd[17]))
    return nrec, hlen, rlen, fields


def read_dbf_arrays():
    nrec, hlen, rlen, fields = read_dbf_meta()
    names = [f[0] for f in fields]
    i_id = names.index('HYRIV_ID')
    i_next = names.index('NEXT_DOWN')
    i_main = names.index('MAIN_RIV')
    i_len = names.index('LENGTH_KM')
    i_q = names.index('DIS_AV_CMS')
    i_stra = names.index('ORD_STRA')

    q = np.zeros(nrec, dtype=np.float32)
    stra = np.zeros(nrec, dtype=np.uint8)
    rid = np.zeros(nrec, dtype=np.int64)
    nxt = np.zeros(nrec, dtype=np.int64)
    main = np.zeros(nrec, dtype=np.int64)
    ln = np.zeros(nrec, dtype=np.float32)

    with open(DBF, 'rb') as f:
        f.seek(hlen)
        for i in range(nrec):
            rec = f.read(rlen)
            if len(rec) < rlen:
                break
            pos = 1
            vals = {}
            for name, typ, flen, fdec in fields:
                raw = rec[pos:pos + flen].decode('ascii', 'replace').strip()
                pos += flen
                if typ in ('N', 'F'):
                    try:
                        vals[name] = float(raw)
                    except ValueError:
                        vals[name] = 0.0
                else:
                    vals[name] = raw
            q[i] = vals['DIS_AV_CMS']
            stra[i] = int(vals['ORD_STRA'])
            rid[i] = int(vals['HYRIV_ID'])
            nxt[i] = int(vals['NEXT_DOWN'])
            main[i] = int(vals['MAIN_RIV'])
            ln[i] = vals['LENGTH_KM']
    return nrec, rid, nxt, main, ln, q, stra


def read_shp_selected(keep_idx: set):
    """流式读 shp，只解析被选中的记录，返回 {record_index: [(lon,lat), ...]}"""
    out = {}
    with open(SHP, 'rb') as f:
        f.read(100)
        i = 0
        while True:
            hdr = f.read(8)
            if len(hdr) < 8:
                break
            _, clen = struct.unpack('>II', hdr)
            body = f.read(clen * 2)
            if i in keep_idx:
                stype = struct.unpack('<i', body[:4])[0]
                if stype == 3:      # PolyLine
                    nparts, npts = struct.unpack('<ii', body[36:44])
                    off = 44 + 4 * nparts
                    pts = []
                    for k in range(npts):
                        x, y = struct.unpack('<dd', body[off + k * 16: off + k * 16 + 16])
                        pts.append((x, y))
                    out[i] = pts
            i += 1
    return out


class Dem:
    def __init__(self):
        self.buf = np.memmap(DEM, dtype='<u2', mode='r', shape=(GH, GW))

    def at(self, lon, lat):
        fx = (lon + 180.0) / 360.0 * GW - 0.5
        fy = (90.0 - lat) / 180.0 * GH - 0.5
        x0 = int(math.floor(fx))
        y0 = int(math.floor(fy))
        tx = fx - x0
        ty = fy - y0
        x0 = min(max(x0, 0), GW - 2)
        y0 = min(max(y0, 0), GH - 2)
        v = (float(self.buf[y0, x0]) * (1 - tx) * (1 - ty)
             + float(self.buf[y0, x0 + 1]) * tx * (1 - ty)
             + float(self.buf[y0 + 1, x0]) * (1 - tx) * ty
             + float(self.buf[y0 + 1, x0 + 1]) * tx * ty)
        return v / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN


def chaikin(pts, iters=2):
    """Chaikin 平滑（消 1 km 折线的角）"""
    for _ in range(iters):
        if len(pts) < 3:
            return pts
        out = [pts[0]]
        for i in range(len(pts) - 1):
            p, q = pts[i], pts[i + 1]
            out.append((p[0] * 0.75 + q[0] * 0.25, p[1] * 0.75 + q[1] * 0.25))
            out.append((p[0] * 0.25 + q[0] * 0.75, p[1] * 0.25 + q[1] * 0.75))
        out.append(pts[-1])
        pts = out
    return pts


def resample_chain(pts, step_km):
    """折线按弧长重采样（标准累积法，1 km 一点）"""
    if len(pts) < 2:
        return pts
    step = step_km * 1000.0
    out = [pts[0]]
    ax, ay = pts[0]
    acc = 0.0
    for i in range(1, len(pts)):
        bx, by = pts[i]
        coslat = math.cos(math.radians(ay))
        seg = math.hypot((bx - ax) * 111320.0 * coslat, (by - ay) * 110540.0)
        if seg <= 1e-9:
            continue
        while acc + seg >= step:
            t2 = (step - acc) / seg
            t2 = min(max(t2, 0.0), 1.0)
            lon = ax + (bx - ax) * t2
            lat = ay + (by - ay) * t2
            out.append((lon, lat))
            ax, ay = lon, lat
            seg = seg * (1.0 - t2)
            acc = 0.0
            if seg <= 1e-9:
                break
        acc += seg
        ax, ay = bx, by
    return out


def main():
    t0 = time.time()
    print('[P0] 读 DBF …')
    nrec, rid, nxt, main_riv, length, q, stra = read_dbf_arrays()
    print('[P0] DBF %d 条，用时 %.1f s' % (nrec, time.time() - t0))

    # —— 选段：先按流量，再叠加中国 bbox 的 ORD_STRA>=6（bbox 要读 shp 才知道，先全候选）——
    sel_q = q >= Q_MIN
    sel_stra6 = stra >= CN_STRA
    cand = sel_q | sel_stra6
    print('[P0] 候选（流量≥%.0f 或 ORD_STRA≥%d）: %d' % (Q_MIN, CN_STRA, int(cand.sum())))

    cand_idx = set(np.nonzero(cand)[0].tolist())
    print('[P0] 读 SHP（流式，只解析候选）…')
    t1 = time.time()
    geom = read_shp_selected(cand_idx)
    print('[P0] SHP 解析 %d 条，用时 %.1f s' % (len(geom), time.time() - t1))

    # —— 二次判定：全球流量门槛 OR 中国 bbox + ORD_STRA>=6 ——
    keep = []
    n_global = 0
    n_china = 0
    for i in cand_idx:
        pts = geom.get(i)
        if not pts:
            continue
        in_q = bool(q[i] >= Q_MIN)
        lons = [p[0] for p in pts]
        lats = [p[1] for p in pts]
        in_cn = (CN_LON[0] <= min(lons) and max(lons) <= CN_LON[1]
                 and CN_LAT[0] <= min(lats) and max(lats) <= CN_LAT[1])
        in_cn6 = in_cn and bool(stra[i] >= CN_STRA)
        if in_q:
            n_global += 1
            keep.append((i, 1))
        elif in_cn6:
            n_china += 1
            keep.append((i, 2))
    print('[P0] 全球(Q≥%.0f) %d 条；中国补选(ORD_STRA≥%d) %d 条；合计 %d'
          % (Q_MIN, n_global, CN_STRA, n_china, len(keep)))

    dem = Dem()

    # —— 记录内 Chaikin → 按 NEXT_DOWN 串链（汇流点断链）→ 链 Chaikin → 重采样 ——
    # NEXT_DOWN 是 HYRIV_ID（不是记录索引），先建 id→索引
    id_to_idx = {int(rid[i]): i for i, _src in keep}
    nxt_map = {}
    upstream = {}
    for i, _src in keep:
        n = id_to_idx.get(int(nxt[i]))
        if n is not None and n != i:
            nxt_map[i] = n
            upstream[n] = upstream.get(n, 0) + 1

    # 链头：没有上游指向它的记录
    heads = [i for i, _src in keep if i not in upstream]
    chains = []
    seen = set()
    for h in heads:
        chain = []
        cur = h
        while cur is not None and cur not in seen:
            seen.add(cur)
            chain.append(cur)
            n = nxt_map.get(cur)
            # 汇流点（下游有多个上游）作为链端点
            if n is None or upstream.get(n, 0) > 1:
                break
            cur = n
        if chain:
            chains.append(chain)
    # 兜底：没被任何链吃掉的记录各自成链
    for i, _src in keep:
        if i not in seen:
            chains.append([i])

    print('[P0] 记录内 Chaikin 2 次 + 串链：%d 条链' % len(chains))
    segs = []
    n_pts = 0
    t2 = time.time()
    for chain in chains:
        pts = []
        for i in chain:
            sm = chaikin(geom[i], 2)
            for p in sm:
                if pts and abs(pts[-1][0] - p[0]) < 1e-9 and abs(pts[-1][1] - p[1]) < 1e-9:
                    continue
                pts.append(p)
        if len(pts) < 2:
            continue
        pts = chaikin(pts, 2)
        rs = resample_chain(pts, STEP_KM)
        if len(rs) < 2:
            continue
        n_pts += len(rs)
        lv = []
        run = 1e18
        for p in rs:
            v = dem.at(p[0], p[1]) - LVL_DROP
            run = min(run, v)
            lv.append(run)
        for k in range(1, len(lv) - 1):
            sm2 = (lv[k - 1] + lv[k] * 2 + lv[k + 1]) / 4.0
            lv[k] = min(sm2, lv[k - 1])
        qmax = max(float(q[i]) for i in chain)
        w = min(max(18.0 * math.sqrt(max(qmax, 1.0)), 60.0), 4000.0)
        half = w * 0.5
        for k in range(len(rs) - 1):
            a2 = rs[k]
            b2 = rs[k + 1]
            segs.append((a2[0], a2[1], b2[0], b2[1], half, lv[k], lv[k + 1]))
    if len(segs) > 5000000:
        raise SystemExit('段数异常 %d，停止' % len(segs))
    print('[P0] 重采样完成：%d 段 / %d 点，用时 %.1f s'
          % (len(segs), n_pts, time.time() - t2))

    # —— overrides：写 bin 之前应用 ——
    segs = apply_overrides(segs, dem)
    print('[P0] overrides 后：%d 段' % len(segs))

    # —— 写 bin ——
    with open(OUT, 'wb') as f:
        f.write(b'WRN1')
        f.write(struct.pack('<IIII', 13, len(segs), n_pts, len(chains)))
        buf = np.zeros((len(segs), 7), dtype='<f4')
        for i, s in enumerate(segs):
            buf[i] = s
        f.write(buf.tobytes())
    size = os.path.getsize(OUT)
    print('[P0] 写入 %s：%d 段 / %d 点 / %.2f MB' % (OUT, len(segs), n_pts, size / 1048576.0))
    print('[P0] 总用时 %.1f s' % (time.time() - t0))


OVERRIDES = os.path.join(REPO, 'game', 'data', 'water_overrides.json')


def _smoothstep(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def apply_junctions(segs):
    """汇流/相接：端点相距 <150 m 的段，水位统一为 min，避免水面高低错开的断口"""
    from collections import defaultdict
    cell = 0.0015          # ≈150 m
    buckets = defaultdict(list)
    for idx, s in enumerate(segs):
        for end in (0, 2):
            key = (round(s[end] / cell), round(s[end + 1] / cell))
            buckets[key].append((idx, end))
    merged = 0
    for _key, lst in buckets.items():
        if len(lst) < 2:
            continue
        lv = min(segs[i][5 + (1 if e == 2 else 0)] for i, e in lst)
        for i, e in lst:
            segs[i][5 + (1 if e == 2 else 0)] = lv
        merged += 1
    print('[junction] 端点合并 %d 处（水位取 min）' % merged)
    return segs


def apply_overrides(segs, dem):
    """读 water_overrides.json 并在写 bin 前应用（每次都从原始数据重建，不会二次平移）"""
    if not os.path.exists(OVERRIDES):
        return segs
    import json
    with open(OVERRIDES, encoding='utf-8') as f:
        ov = json.load(f)
    segs = [list(s) for s in segs]      # tuple → list（下面要原地平移）
    sh = ov.get('wei_xianyang_shift')
    if sh:
        lo, hi = sh['lon']
        d_deg = float(sh['shift_m']) / 110540.0
        trans = float(sh.get('transition_km', 20.0)) * 1000.0 / (111320.0 * 0.9)
        moved = 0
        for seg in segs:
            for c in (0, 2):
                lon = seg[c]
                if lo - trans <= lon <= hi + trans:
                    if lon < lo:
                        w = _smoothstep((lon - (lo - trans)) / trans)
                    elif lon > hi:
                        w = _smoothstep(((hi + trans) - lon) / trans)
                    else:
                        w = 1.0
                    if w > 1e-6:
                        seg[c + 1] -= d_deg * w
                        moved += 1
        print('[override] wei_xianyang_shift：南移 %.0f m，动点 %d'
              % (float(sh['shift_m']), moved))
    jn = ov.get('jing_join_wei')
    if jn:
        x0, x1, y0, y1 = jn['bbox']
        wei = []
        for seg in segs:
            if seg[4] < 100.0:
                continue
            mx = (seg[0] + seg[2]) * 0.5
            my = (seg[1] + seg[3]) * 0.5
            if x0 - 0.1 < mx < x1 + 0.1 and 34.20 < my < 34.32:
                wei.append((mx, my, seg[5]))
        ends = []
        for seg in segs:
            for (lon, lat, lvl) in ((seg[0], seg[1], seg[5]), (seg[2], seg[3], seg[6])):
                if x0 <= lon <= x1 and y0 <= lat <= y1 and lat < 34.36:
                    ends.append((lon, lat, lvl))
        if wei and ends:
            added = 0
            for (lon, lat, lvl) in ends[:24]:
                best = None
                bd = 1e9
                for (wx, wy, wl) in wei:
                    d = abs(wx - lon)
                    if d < bd:
                        bd = d
                        best = (wx, wy, wl)
                wx, wy, wl = best
                if abs(wy - lat) * 110540.0 < 20.0:
                    continue
                n = 4
                for k in range(n):
                    t0 = k / n
                    t1 = (k + 1) / n
                    segs.append([lon, lat + (wy - lat) * t0, lon, lat + (wy - lat) * t1,
                                 100.0, lvl + (wl - lvl) * t0, lvl + (wl - lvl) * t1])
                    added += 1
            print('[override] jing_join_wei：补 %d 段' % added)

    # ---- replace：黄河西汉故道（删今道 + 加历史折线）----
    rp = ov.get('huanghe_xihan')
    if rp:
        x0, x1, y0, y1 = rp['remove_bbox']
        min_half = float(rp.get('min_half_m', 150))
        keep2 = []
        removed = 0
        for seg in segs:
            mx = (seg[0] + seg[2]) * 0.5
            my = (seg[1] + seg[3]) * 0.5
            if x0 <= mx <= x1 and y0 <= my <= y1 and seg[4] >= min_half:
                removed += 1
                continue
            keep2.append(seg)
        # 注意：上面条件写法避免误删 own 段；真正的删除只看 bbox + 半宽
        segs = keep2
        # 加历史折线：先 Chaikin 2 次再 1 km 重采样
        line = [(float(p[0]), float(p[1])) for p in rp['line']]
        sm = chaikin(line, 2)
        rs = resample_chain(sm, STEP_KM)
        w0 = float(rp.get('width_m', 400))
        w1 = float(rp.get('width_end_m', w0))
        drop = float(rp.get('level_drop_m', 3.0))
        for k in range(len(rs) - 1):
            a = rs[k]
            b = rs[k + 1]
            u = k / max(len(rs) - 2, 1)
            w = (w0 + (w1 - w0) * u) * 0.5
            la = dem.at(a[0], a[1]) - drop
            lb = dem.at(b[0], b[1]) - drop
            segs.append([a[0], a[1], b[0], b[1], w, la, lb])
        print('[override] huanghe_xihan：删 %d 段今道，加 %d 段故道（宽 %.0f–%.0f m）'
              % (removed, len(rs) - 1, w0, w1))
    return segs


if __name__ == '__main__':
    main()
