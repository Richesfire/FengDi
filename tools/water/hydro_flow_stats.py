"""按 DIS_AV_CMS 三档统计段数（流式，一次读完）。

用法：python tools/water/hydro_flow_stats.py
"""
if __package__:
    from .hydro_inspect import read_dbf_records, read_dbf_header
else:
    from hydro_inspect import read_dbf_records, read_dbf_header

THRESHOLDS = [30.0, 50.0, 100.0]


def main():
    nrec, _, _, fields = read_dbf_header()
    names = [f[0] for f in fields]
    i_dis = names.index('DIS_AV_CMS')
    i_len = names.index('LENGTH_KM')
    i_stra = names.index('ORD_STRA')

    counts = {t: 0 for t in THRESHOLDS}
    km = {t: 0.0 for t in THRESHOLDS}
    stra5 = {t: 0 for t in THRESHOLDS}     # 同时 ORD_STRA>=5 的交集
    total = 0
    for fs, vals in read_dbf_records(None):
        total += 1
        q = vals[i_dis]
        if not isinstance(q, (int, float)) or q != q:   # NaN
            continue
        ln = vals[i_len] if isinstance(vals[i_len], (int, float)) else 0.0
        st = vals[i_stra]
        for t in THRESHOLDS:
            if q >= t:
                counts[t] += 1
                km[t] += ln
                if isinstance(st, (int, float)) and st >= 5:
                    stra5[t] += 1

    print('总记录: %d' % total)
    print('%8s %12s %10s %14s %18s' % ('阈值', '段数', '总长 km', '估点 10–20/段', '∩ ORD_STRA>=5'))
    for t in THRESHOLDS:
        c = counts[t]
        print('%8.0f %12d %10.0f %14s %18d' % (
            t, c, km[t], '%d–%d' % (c * 10, c * 20), stra5[t]))


if __name__ == '__main__':
    main()
