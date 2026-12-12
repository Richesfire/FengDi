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

    # —— 每条记录自己成线（不拼接支流，避免跨流域长跳）——
    # 顺序：按 DIS_AV_CMS 从大到小（大河先写，便于后续按需截取）
    keep_sorted = sorted(keep, key=lambda kv: -float(q[kv[0]]))
    print('[P0] 逐条重采样 %d 条 …' % len(keep_sorted))
    segs = []
    n_pts = 0
    t2 = time.time()
    for i, src in keep_sorted:
        rs = resample_chain(geom[i], STEP_KM)
        if len(rs) < 2:
            continue
        n_pts += len(rs)
        # 水位：逐点 DEM − 3，本段内 running-min，再 3 点平滑（保持 ≤ DEM−1）
        lv = []
        run = 1e18
        for p in rs:
            v = dem.at(p[0], p[1]) - LVL_DROP
            run = min(run, v)
            lv.append(run)
        for k in range(1, len(lv) - 1):
            sm = (lv[k - 1] + lv[k] * 2 + lv[k + 1]) / 4.0
            lv[k] = min(sm, lv[k - 1])
        # 写前硬校验：level 必须 ≤ 端点地形 − 1（标准里的 100% 通过）
        for k in range(len(lv)):
            cap = dem.at(rs[k][0], rs[k][1]) - 1.0
            if lv[k] > cap:
                lv[k] = cap
        w = min(max(18.0 * math.sqrt(max(float(q[i]), 1.0)), 60.0), 4000.0)
        half = w * 0.5
        for k in range(len(rs) - 1):
            a2 = rs[k]
            b2 = rs[k + 1]
            segs.append((a2[0], a2[1], b2[0], b2[1], half, lv[k], lv[k + 1]))
    if len(segs) > 5000000:
        raise SystemExit('段数异常 %d，停止' % len(segs))
    print('[P0] 重采样完成：%d 段 / %d 点，用时 %.1f s'
          % (len(segs), n_pts, time.time() - t2))

    # —— 写 bin ——
    with open(OUT, 'wb') as f:
        f.write(b'WRN1')
        f.write(struct.pack('<IIII', 1, len(segs), n_pts, len(keep_sorted)))
        buf = np.zeros((len(segs), 7), dtype='<f4')
        for i, s in enumerate(segs):
            buf[i] = s
        f.write(buf.tobytes())
    size = os.path.getsize(OUT)
    print('[P0] 写入 %s：%d 段 / %d 点 / %.2f MB' % (OUT, len(segs), n_pts, size / 1048576.0))
    print('[P0] 总用时 %.1f s' % (time.time() - t0))


if __name__ == '__main__':
    main()
