"""HydroRIVERS v1.0 解析（纯 Python，流式）

阶段 1：只打印 DBF 字段清单 + 前 3 条记录，确认字段名（不筛、不建 bin）。

用法：
  python tools/hydro_inspect.py            # 字段 + 前 3 条
  python tools/hydro_inspect.py --count    # 顺带统计 ORD_STRA 分布（流式）
"""
import os
import struct
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHP_DIR = os.path.join(REPO, 'game', 'data', 'raw', 'HydroRIVERS_v10_shp', 'HydroRIVERS_v10_shp')
DBF = os.path.join(SHP_DIR, 'HydroRIVERS_v10.dbf')
SHP = os.path.join(SHP_DIR, 'HydroRIVERS_v10.shp')


def read_dbf_header():
    with open(DBF, 'rb') as f:
        head = f.read(32)
        nrec, hlen, rlen = struct.unpack('<IHH', head[4:12])
        fields = []
        while True:
            fd = f.read(32)
            if not fd or fd[0:1] == b'\r':
                break
            name = fd[:11].split(b'\x00')[0].decode('ascii', 'replace')
            typ = fd[11:12].decode('ascii', 'replace')
            flen = fd[16]
            fdec = fd[17]
            fields.append((name, typ, flen, fdec))
        return nrec, hlen, rlen, fields


def read_dbf_records(limit=None):
    nrec, hlen, rlen, fields = read_dbf_header()
    with open(DBF, 'rb') as f:
        f.seek(hlen)
        out = 0
        while True:
            rec = f.read(rlen)
            if len(rec) < rlen:
                break
            if rec[0:1] == b'*':        # 已删除
                continue
            vals = []
            pos = 1
            for name, typ, flen, fdec in fields:
                raw = rec[pos:pos + flen].decode('ascii', 'replace').strip()
                pos += flen
                if typ in ('N', 'F'):
                    try:
                        vals.append(float(raw) if fdec else int(raw or 0))
                    except ValueError:
                        vals.append(float('nan'))
                else:
                    vals.append(raw)
            yield fields, vals
            out += 1
            if limit is not None and out >= limit:
                return


def main():
    if not os.path.exists(DBF):
        print('没找到 DBF：%s' % DBF)
        return
    nrec, hlen, rlen, fields = read_dbf_header()
    print('DBF 记录数: %d  头长 %d  记录长 %d' % (nrec, hlen, rlen))
    print('DBF 字段清单（%d 个）:' % len(fields))
    for name, typ, flen, fdec in fields:
        print('  %-12s %s  len=%d dec=%d' % (name, typ, flen, fdec))

    print('\n前 3 条记录:')
    for i, (fs, vals) in enumerate(read_dbf_records(limit=3)):
        print('  记录 %d:' % (i + 1))
        for (name, typ, flen, fdec), v in zip(fs, vals):
            print('    %-12s = %r' % (name, v))

    if '--count' in sys.argv:
        print('\n统计 ORD_STRA 分布（流式，可能 1–3 分钟）…')
        hist = {}
        total = 0
        for fs, vals in read_dbf_records(None):
            idx = [n for n, _, _, _ in fs].index('ORD_STRA')
            v = vals[idx]
            hist[v] = hist.get(v, 0) + 1
            total += 1
        print('总记录: %d' % total)
        for k in sorted(hist, reverse=True):
            print('  ORD_STRA=%s : %d' % (k, hist[k]))
        keep = sum(c for k, c in hist.items() if isinstance(k, (int, float)) and k >= 4)
        print('ORD_STRA>=4（宽 ≥60 m 标准）: %d 条' % keep)


if __name__ == '__main__':
    main()
